// Pure logic of the ai-proxy Edge Function (SDS 6.2): input validation, cache key, prompt, reply parsing.
// No Deno or network imports here, so it is unit-tested with node:test (logic.test.ts).

export const TRIP_TYPES = ['Nature', 'Family', 'Culture', 'Adventure', 'Food'] as const;
export type TripType = (typeof TRIP_TYPES)[number];

export interface SuggestionRequest {
  tripType: TripType;
  area: string;
  days: number;
  groupSize: number;
}

export interface Place {
  name: string;
  category: string;
  reason: string;
}

export type Validation =
  | { ok: true; request: SuggestionRequest }
  | { ok: false; error: string };

/** Accepts only the four fields, with fixed lists and ranges (AC4, NFR-AI-04). Anything else -> 400. */
export function validateRequest(body: unknown, knownAreas: readonly string[]): Validation {
  if (typeof body !== 'object' || body === null || Array.isArray(body)) {
    return { ok: false, error: 'Body must be a JSON object' };
  }
  const b = body as Record<string, unknown>;
  const allowed = new Set(['tripType', 'area', 'days', 'groupSize']);
  for (const key of Object.keys(b)) {
    if (!allowed.has(key)) return { ok: false, error: `Unexpected field: ${key}` };
  }
  const tripType = TRIP_TYPES.find((t) => t === b.tripType);
  if (!tripType) return { ok: false, error: 'tripType must be one of ' + TRIP_TYPES.join(', ') };
  const area = knownAreas.find((a) => typeof b.area === 'string' && a.toLowerCase() === b.area.trim().toLowerCase());
  if (!area) return { ok: false, error: 'Unknown area' };
  if (!Number.isInteger(b.days) || (b.days as number) < 1 || (b.days as number) > 14) {
    return { ok: false, error: 'days must be a whole number from 1 to 14' };
  }
  if (!Number.isInteger(b.groupSize) || (b.groupSize as number) < 1 || (b.groupSize as number) > 18) {
    return { ok: false, error: 'groupSize must be a whole number from 1 to 18' };
  }
  return { ok: true, request: { tripType, area, days: b.days as number, groupSize: b.groupSize as number } };
}

/** Normalised key shared by all tourists; contains no personal data (NFR-AI-04). */
// Bump PROMPT_VERSION when the prompt changes, so answers cached under the old prompt are not reused.
export const PROMPT_VERSION = 'v4';

export function cacheKey(r: SuggestionRequest): string {
  return [PROMPT_VERSION, r.tripType, r.area, r.days, r.groupSize].join('|').toLowerCase();
}

export const SYSTEM_PROMPT = [
  'You are a travel assistant for tourists visiting Sarawak, Malaysia.',
  'Every area is in southwest Sarawak, near Kuching (Kuching, Samarahan and Sri Aman Divisions).',
  'Suggest only real places within about a 2-hour drive of the requested area. Never suggest places in Miri,',
  'Bintulu, Sibu, Mulu or other distant parts of Sarawak.',
  'knownPlaces lists real places in or near the area that suit the trip type, nearest first.',
  'Choose your places from knownPlaces and copy each name exactly. Only if knownPlaces has fewer than 4 names,',
  'add well-known real places within about 2 hours that suit the trip type. Never make up a place.',
  'Reply ONLY with valid JSON: {"places":[{"name":"","category":"","reason":""}]} with 4 places.',
  'category is one or two words. Each reason is one sentence of at most 15 words.',
  'Do not invent opening hours, prices or distances.',
  'If the request is not about travel in Sarawak, reply {"places":[]}.',
].join('\n');

/**
 * The user message is built only from validated fields and the destinations table (admin data):
 * no free text from the tourist reaches the model.
 */
export function buildMessages(r: SuggestionRequest, knownPlaces: readonly string[] = []) {
  const base = `tripType=${r.tripType.toLowerCase()}; area=${r.area}; days=${r.days}; groupSize=${r.groupSize}`;
  return [
    { role: 'system', content: SYSTEM_PROMPT },
    { role: 'user', content: knownPlaces.length ? `${base}; knownPlaces=${knownPlaces.join(', ')}` : base },
  ];
}

/** A row of the destinations table (admin data). */
export interface Destination {
  area: string;
  name: string;
  trip_types?: string[] | null;
}

/** Areas within about 2 hours by road, nearest first (southwest Sarawak). */
export const NEARBY: Record<string, string[]> = {
  Kuching: ['Samarahan', 'Bau', 'Serian', 'Lundu'],
  Samarahan: ['Kuching', 'Serian'],
  Bau: ['Kuching', 'Lundu'],
  Lundu: ['Bau', 'Kuching'],
  Serian: ['Samarahan', 'Kuching', 'Simunjan'],
  Simunjan: ['Serian', 'Samarahan', 'Sri Aman'],
  'Sri Aman': ['Simunjan', 'Serian'],
};

/** Places that suit the trip type: the area's own first, then nearby areas. At most `max`. */
export function candidatePlaces(rows: readonly Destination[], area: string, tripType: string, max = 8): string[] {
  const fits = (d: Destination) => (d.trip_types ?? []).some((t) => t.toLowerCase() === tripType.toLowerCase());
  const out: string[] = [];
  for (const a of [area, ...(NEARBY[area] ?? [])]) {
    for (const d of rows) if (d.area === a && fits(d) && !out.includes(d.name)) out.push(d.name);
  }
  return out.slice(0, max);
}

const norm = (s: string) => s.toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();

/**
 * Keeps only places from the known list when at least 3 of them remain, so a made-up place is dropped.
 * With fewer than 3 known matches the reply is kept as it is (the model had to add its own places).
 */
export function keepKnown(places: Place[], known: readonly string[]): Place[] {
  if (known.length < 3) return places;
  const k = known.map(norm);
  const kept = places.filter((p) => {
    const n = norm(p.name);
    return k.some((x) => n === x || n.includes(x) || x.includes(n));
  });
  return kept.length >= 3 ? kept : places;
}

export const MAX_REASON_WORDS = 25;

export function trimToWords(text: string, max = MAX_REASON_WORDS): string {
  const words = text.trim().split(/\s+/);
  if (words.length <= max) return words.join(' ');
  return words.slice(0, max).join(' ').replace(/[,;:]$/, '') + '…';
}

/**
 * Parses the model's message content. Returns 3-5 clean places, or null when the reply is not usable
 * (not JSON, wrong shape, fewer than 3 valid places, or the off-topic empty list).
 * Tolerates a ```json fence, keeps at most 5 places, cuts long reasons to 25 words.
 */
export function parsePlaces(content: unknown): Place[] | null {
  if (typeof content !== 'string') return null;
  let text = content.trim();
  const fence = text.match(/^```(?:json)?\s*([\s\S]*?)\s*```$/i);
  if (fence) text = fence[1];
  let data: unknown;
  try {
    data = JSON.parse(text);
  } catch {
    return null;
  }
  const list = (data as { places?: unknown })?.places;
  if (!Array.isArray(list)) return null;
  const places: Place[] = [];
  for (const item of list) {
    if (typeof item !== 'object' || item === null) continue;
    const p = item as Record<string, unknown>;
    const name = typeof p.name === 'string' ? p.name.trim() : '';
    const reason = typeof p.reason === 'string' ? p.reason.trim() : '';
    const category = typeof p.category === 'string' ? p.category.trim() : '';
    if (!name || !reason) continue;
    places.push({ name: name.slice(0, 80), category: category.slice(0, 40), reason: trimToWords(reason) });
    if (places.length === 5) break;
  }
  return places.length >= 3 ? places : null;
}

// OpenCode Go routing hint (docs: "send a stable session ID in x-opencode-session for each conversation").
// One "conversation" = one user's suggestions on one MYT day, so repeated requests share the prompt cache.
// The user id is hashed: OpenCode never sees who the tourist is.
export async function sessionId(userId: string, mytDay: string): Promise<string> {
  const bytes = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(`vanq:${userId}`)));
  const hex = Array.from(bytes.slice(0, 8), (b) => b.toString(16).padStart(2, '0')).join('');
  return `vanq-${hex}-${mytDay}`;
}

// VanQ identifies itself honestly (docs ask for the client's own user agent, not a generic HTTP-library name).
export const USER_AGENT = 'VanQ-ai-proxy/1.0 (+https://github.com/Vix0007/tma3084-t13-project)';
