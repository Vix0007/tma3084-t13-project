// cleanup — removes identity files that must not be kept (SDS 4.3 Retention, PDPA). Called daily by pg_cron
// (migration 20261220000500) with the service role key. Files cannot be removed by deleting storage.objects
// rows, so this function uses the Storage API, then deletes the matching booking_documents rows.
import { createClient } from 'npm:@supabase/supabase-js@2';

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

const serviceKey = serverKey();
const admin = createClient(Deno.env.get('SUPABASE_URL')!, serviceKey, { auth: { persistSession: false } });
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

Deno.serve(async (req) => {
  // The nightly job sends the value stored in Vault as service_role_key: either CLEANUP_SECRET or the server key.
  const auth = req.headers.get('Authorization') ?? '';
  const allowed = [Deno.env.get('CLEANUP_SECRET'), serviceKey, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')]
    .filter((k): k is string => !!k).map((k) => `Bearer ${k}`);
  if (!allowed.includes(auth)) return json(401, { error: 'unauthorised' });

  // list_retention_files(): IC/passport files 30 days after Completed/Cancelled + draft uploads older than 24 h.
  const { data, error } = await admin.rpc('list_retention_files');
  if (error) {
    console.error('list_retention_files failed', error.message);
    return json(500, { error: 'list_failed' });
  }
  const paths = (data ?? []).map((r: { storage_path: string }) => r.storage_path);
  let removed = 0;
  for (let i = 0; i < paths.length; i += 100) {
    const batch = paths.slice(i, i + 100);
    const { error: rmError } = await admin.storage.from('booking-docs').remove(batch);
    if (rmError) {
      console.error('remove failed', rmError.message);
      continue;
    }
    await admin.from('booking_documents').delete().in('storage_path', batch).eq('doc_type', 'IC_PASSPORT');
    removed += batch.length;
  }
  return json(200, { removed });
});
