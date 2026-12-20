// ai-proxy (code name aiProxy) — SDS 6.2 / 6.4 / Figure 6.1.
// Flow: verify user -> validate 4 fields -> cache (7 days) -> daily limit (10/MYT day) -> OpenCode Go (6 s)
//       -> validate reply -> cache -> 200. Failures after counting are refunded.
// Secrets (never in Git): OPENCODE_API_KEY. SUPABASE_URL / SUPABASE_ANON_KEY / SUPABASE_SERVICE_ROLE_KEY are
// provided by Supabase automatically. Deploy: supabase functions deploy ai-proxy --no-verify-jwt
import { createClient } from 'npm:@supabase/supabase-js@2';
import { buildMessages, cacheKey, parsePlaces, sessionId, USER_AGENT, validateRequest } from './logic.ts';

const OPENCODE_URL = 'https://opencode.ai/inference/go/openai/v1/chat/completions';
const MODEL = Deno.env.get('AI_MODEL') ?? 'deepseek-v4.1-flash';
const PROVIDER_TIMEOUT_MS = 6000;
const CACHE_DAYS = 7;
// Set AI_STRICT_PARAMS=false if the gateway rejects response_format / thinking (week-1 check, SDS 6.2).
const STRICT_PARAMS = (Deno.env.get('AI_STRICT_PARAMS') ?? 'true') !== 'false';

// The phone app does not need CORS; these headers only let the Flutter web build call the proxy.
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });

// Server key. Supabase retires the legacy service_role key in early 2027, so prefer a new secret key:
// VANQ_SECRET_KEY (a function secret you can set to an sb_secret_... key), then the platform's SUPABASE_SECRET_KEYS,
// then the legacy SUPABASE_SERVICE_ROLE_KEY. Never sent to the app.
function serverKey(): string {
  const own = Deno.env.get('VANQ_SECRET_KEY');
  if (own) return own;
  try {
    const keys = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') ?? '{}');
    if (typeof keys?.default === 'string' && keys.default) return keys.default;
  } catch {
    // not provided on this project
  }
  return Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
}

const admin = createClient(Deno.env.get('SUPABASE_URL')!, serverKey(), {
  auth: { persistSession: false, autoRefreshToken: false },
});

// Areas and their known places, from the destinations table (refreshed every 10 minutes).
let areaCache: { places: Map<string, string[]>; at: number } | null = null;
async function destinationsByArea(): Promise<Map<string, string[]>> {
  if (areaCache && Date.now() - areaCache.at < 10 * 60_000) return areaCache.places;
  const { data, error } = await admin.from('destinations').select('area, name');
  if (error) throw error;
  const places = new Map<string, string[]>();
  for (const r of (data ?? []) as { area: string; name: string }[]) {
    places.set(r.area, [...(places.get(r.area) ?? []), r.name]);
  }
  areaCache = { places, at: Date.now() };
  return places;
}

// Verifies the user's token. getClaims checks it locally with the project's signing keys when it can
// (no network call); otherwise it asks the Auth server, like getUser.
async function signedInUser(jwt: string): Promise<string | null> {
  try {
    // deno-lint-ignore no-explicit-any
    const auth = admin.auth as any;
    if (typeof auth.getClaims === 'function') {
      const { data, error } = await auth.getClaims(jwt);
      const sub = data?.claims?.sub;
      if (!error && typeof sub === 'string' && data?.claims?.role === 'authenticated') return sub;
      if (!error) return null;
    }
    const { data, error } = await admin.auth.getUser(jwt);
    return error || !data?.user ? null : data.user.id;
  } catch {
    return null;
  }
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json(405, { error: 'POST only' });

  // 1. Who is calling? Only a signed-in user (the anon key alone is not enough).
  // 2. Read the body and the area list at the same time (speed fix after TC-AI-03 run 1).
  const jwt = req.headers.get('Authorization')?.replace(/^Bearer\s+/i, '');
  if (!jwt) return json(401, { error: 'not_signed_in' });
  const [userId, body, byArea] = await Promise.all([
    signedInUser(jwt),
    req.json().catch(() => undefined) as Promise<unknown>,
    destinationsByArea(),
  ]);
  if (!userId) return json(401, { error: 'not_signed_in' });
  if (body === undefined) return json(400, { error: 'invalid_json' });

  // Validate the four fields (400, no AI call, no count).
  const v = validateRequest(body, [...byArea.keys()]);
  if (!v.ok) return json(400, { error: 'invalid_input', detail: v.error });
  const key = cacheKey(v.request);

  // 3. Cache first: a cached answer is free and does not count towards the limit.
  const since = new Date(Date.now() - CACHE_DAYS * 86_400_000).toISOString();
  const { data: cached } = await admin.from('ai_cache').select('response_json')
    .eq('cache_key', key).gte('created_at', since).maybeSingle();
  if (cached?.response_json) return json(200, { ...cached.response_json, cached: true });

  // 4. Daily limit (atomic). No row back = limit reached.
  const { data: count, error: quotaError } = await admin.rpc('consume_ai_quota', { p_user: userId });
  if (quotaError) {
    console.error('consume_ai_quota failed', quotaError.message);
    return json(502, { error: 'unavailable' });
  }
  if (count === null) return json(429, { error: 'daily_limit' });

  const refund = async () => {
    const { error } = await admin.rpc('refund_ai_quota', { p_user: userId });
    if (error) console.error('refund_ai_quota failed', error.message);
  };

  // 5. Call OpenCode Go with a 6-second limit.
  const apiKey = Deno.env.get('OPENCODE_API_KEY');
  if (!apiKey) {
    console.error('OPENCODE_API_KEY is not set');
    await refund();
    return json(502, { error: 'unavailable' });
  }
  const payload: Record<string, unknown> = {
    model: MODEL,
    messages: buildMessages(v.request, byArea.get(v.request.area) ?? []),
    max_tokens: 500,
    stream: false,
  };
  if (STRICT_PARAMS) {
    payload.response_format = { type: 'json_object' };
    payload.thinking = { type: 'disabled' };
  }
  let content: unknown;
  try {
    const res = await fetch(OPENCODE_URL, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
        'User-Agent': USER_AGENT,
        'x-opencode-session': await sessionId(userId, new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Kuching' })),
      },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(PROVIDER_TIMEOUT_MS),
    });
    if (!res.ok) {
      console.error('provider error', res.status, (await res.text()).slice(0, 300));
      await refund();
      return json(502, { error: 'unavailable' });
    }
    const data = await res.json();
    content = data?.choices?.[0]?.message?.content;
  } catch (e) {
    await refund();
    const timedOut = e instanceof DOMException && (e.name === 'TimeoutError' || e.name === 'AbortError');
    console.error(timedOut ? 'provider timeout' : 'provider fetch failed', String(e));
    return json(timedOut ? 504 : 502, { error: timedOut ? 'timeout' : 'unavailable' });
  }

  // 6. Validate the reply; unusable or off-topic -> 422 (app shows the fallback), counter refunded.
  const places = parsePlaces(content);
  if (!places) {
    await refund();
    return json(422, { error: 'bad_ai_reply' });
  }
  const result = { places };
  // Answer first; the cache write finishes in the background.
  const write = admin.from('ai_cache')
    .upsert({ cache_key: key, response_json: result, created_at: new Date().toISOString() })
    .then(({ error }) => { if (error) console.error('cache write failed', error.message); });
  // deno-lint-ignore no-explicit-any
  const runtime = (globalThis as any).EdgeRuntime;
  if (runtime?.waitUntil) runtime.waitUntil(write); else await write;
  return json(200, result);
});
