-- Retention (SDS 4.3, PDPA): one daily job at 03:00 MYT = 19:00 UTC (pg_cron uses UTC).
-- Rows are deleted in SQL; files are removed by the cleanup Edge Function, called through pg_net.
-- The job is created only where pg_cron and pg_net exist (hosted Supabase), so local test stacks skip it.

create or replace function public.run_retention() returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.notifications where sent_at < now() - interval '90 days';
  delete from public.ai_usage where usage_date < ((now() at time zone 'Asia/Kuching')::date - 30);
  delete from public.ai_cache where created_at < now() - interval '7 days';
  -- 7-year financial records: delete trips that ended before 1 January seven years ago (MYT).
  delete from public.trip_income ti using public.bookings b
    where b.booking_id = ti.booking_id
      and b.end_at < make_timestamptz(extract(year from now() at time zone 'Asia/Kuching')::int - 7, 1, 1, 0, 0, 0, 'Asia/Kuching');
  delete from public.deposits dp using public.bookings b
    where b.booking_id = dp.booking_id
      and b.end_at < make_timestamptz(extract(year from now() at time zone 'Asia/Kuching')::int - 7, 1, 1, 0, 0, 0, 'Asia/Kuching');
  delete from public.salary_records
    where period_end < make_date(extract(year from now() at time zone 'Asia/Kuching')::int - 7, 1, 1);
end $$;
revoke execute on function public.run_retention() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron')
     and exists (select 1 from pg_available_extensions where name = 'pg_net') then
    create extension if not exists pg_cron;
    create extension if not exists pg_net with schema extensions;
    perform cron.schedule('vanq-retention-sql', '0 19 * * *', 'select public.run_retention()');
    -- File clean-up: project URL and service key come from Vault (set once per environment, never in Git):
    --   select vault.create_secret('https://<project>.supabase.co', 'project_url');
    --   select vault.create_secret('<service_role key>', 'service_role_key');
    perform cron.schedule('vanq-retention-files', '5 19 * * *', $job$
      -- Skipped until both Vault secrets exist (local stacks, CI, a project not set up yet).
      select net.http_post(
        url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url') || '/functions/v1/cleanup',
        headers := jsonb_build_object('Authorization', 'Bearer ' ||
          (select decrypted_secret from vault.decrypted_secrets where name = 'service_role_key'),
          'Content-Type', 'application/json'),
        body := '{}'::jsonb)
      where exists (select 1 from vault.decrypted_secrets where name = 'project_url')
        and exists (select 1 from vault.decrypted_secrets where name = 'service_role_key')
    $job$);
  end if;
end $$;

-- Files for the cleanup Edge Function (service role only).
create or replace function public.list_retention_files() returns table (storage_path text)
language sql stable security definer set search_path = '' as $$
  -- IC/passport copies 30 days after the trip ended for Completed or Cancelled bookings.
  select d.storage_path from public.booking_documents d
  join public.bookings b on b.booking_id = d.booking_id
  where d.doc_type = 'IC_PASSPORT' and b.status in ('COMPLETED', 'CANCELLED')
    and b.end_at < now() - interval '30 days'
  union
  -- Draft uploads never attached to a booking, older than 24 hours.
  select o.name from storage.objects o
  where o.bucket_id = 'booking-docs' and o.created_at < now() - interval '24 hours'
    and not exists (select 1 from public.booking_documents d where d.storage_path = o.name)
$$;
revoke execute on function public.list_retention_files() from public, anon, authenticated;
grant execute on function public.list_retention_files() to service_role;
