// cleanup — removes identity files that must not be kept (SDS 4.3 Retention, PDPA). Called daily by pg_cron
// (migration 20261220000500) with the service role key. Files cannot be removed by deleting storage.objects
// rows, so this function uses the Storage API, then deletes the matching booking_documents rows.
import { createClient } from 'npm:@supabase/supabase-js@2';

const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const admin = createClient(Deno.env.get('SUPABASE_URL')!, serviceKey, { auth: { persistSession: false } });
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

Deno.serve(async (req) => {
  if (req.headers.get('Authorization') !== `Bearer ${serviceKey}`) return json(401, { error: 'unauthorised' });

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
