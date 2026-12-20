-- Row-Level Security (SDS 4.3, Table 4.2). Deny by default: nothing is visible unless a policy allows it.

alter table public.profiles          enable row level security;
alter table public.drivers           enable row level security;
alter table public.vans              enable row level security;
alter table public.destinations      enable row level security;
alter table public.pricing_rules     enable row level security;
alter table public.bookings          enable row level security;
alter table public.booking_documents enable row level security;
alter table public.deposits          enable row level security;
alter table public.trip_income       enable row level security;
alter table public.salary_records    enable row level security;
alter table public.notifications     enable row level security;
alter table public.ai_usage          enable row level security;
alter table public.ai_cache          enable row level security;

-- ---------------------------------------------------------------- column grants
-- Supabase grants ALL on new tables to anon and authenticated, so narrow the writes here.
revoke update on public.profiles from anon, authenticated;
grant update (full_name, phone, fcm_token) on public.profiles to authenticated;

revoke update on public.notifications from anon, authenticated;
grant update (is_read) on public.notifications to authenticated;

-- Money, salaries and AI tables are written only through SQL functions / the service role.
revoke insert, update, delete on public.deposits, public.trip_income, public.salary_records,
  public.ai_usage, public.ai_cache from anon, authenticated;
revoke all on public.ai_cache from anon, authenticated;

-- ---------------------------------------------------------------- profiles
create policy profiles_own_read on public.profiles for select to authenticated
  using (user_id = (select auth.uid()));
create policy profiles_admin_read on public.profiles for select to authenticated
  using ((select public.app_role()) = 'ADMIN');
create policy profiles_own_update on public.profiles for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- ---------------------------------------------------------------- drivers
create policy drivers_own_read on public.drivers for select to authenticated
  using (user_id = (select auth.uid()));
create policy drivers_admin_all on public.drivers for all to authenticated
  using ((select public.app_role()) = 'ADMIN') with check ((select public.app_role()) = 'ADMIN');

-- ---------------------------------------------------------------- catalogue (BR-14: only Admin writes)
create policy vans_read on public.vans for select to authenticated
  using (status = 'ACTIVE' or (select public.app_role()) in ('ADMIN', 'DRIVER'));
create policy vans_admin_write on public.vans for all to authenticated
  using ((select public.app_role()) = 'ADMIN') with check ((select public.app_role()) = 'ADMIN');

create policy destinations_read on public.destinations for select to authenticated using (true);
create policy destinations_admin_write on public.destinations for all to authenticated
  using ((select public.app_role()) = 'ADMIN') with check ((select public.app_role()) = 'ADMIN');

create policy pricing_read on public.pricing_rules for select to authenticated using (true);
create policy pricing_admin_write on public.pricing_rules for all to authenticated
  using ((select public.app_role()) = 'ADMIN') with check ((select public.app_role()) = 'ADMIN');

-- ---------------------------------------------------------------- bookings
-- Customers create bookings through submit_booking (FR-01) and cancel through cancel_my_booking.
create policy bookings_customer_read on public.bookings for select to authenticated
  using (customer_id = (select auth.uid()));
create policy bookings_driver_read on public.bookings for select to authenticated
  using (driver_id is not null and driver_id = (select public.current_driver_id()));
create policy bookings_admin_all on public.bookings for all to authenticated
  using ((select public.app_role()) = 'ADMIN') with check ((select public.app_role()) = 'ADMIN');

-- ---------------------------------------------------------------- documents (BR-10: drivers never see them)
create policy docs_customer_read on public.booking_documents for select to authenticated
  using (exists (select 1 from public.bookings b
                 where b.booking_id = booking_documents.booking_id and b.customer_id = (select auth.uid())));
create policy docs_customer_insert on public.booking_documents for insert to authenticated
  with check (review_status = 'PENDING'
    and split_part(storage_path, '/', 1) = (select auth.uid())::text   -- only files in the tourist's own folder
    and exists (
    select 1 from public.bookings b
    where b.booking_id = booking_documents.booking_id and b.customer_id = (select auth.uid())));
create policy docs_admin_read on public.booking_documents for select to authenticated
  using ((select public.app_role()) = 'ADMIN');
create policy docs_admin_update on public.booking_documents for update to authenticated
  using ((select public.app_role()) = 'ADMIN') with check ((select public.app_role()) = 'ADMIN');

-- ---------------------------------------------------------------- money (FR-30 AC2)
create policy deposits_admin_read on public.deposits for select to authenticated
  using ((select public.app_role()) = 'ADMIN');
create policy trip_income_admin_read on public.trip_income for select to authenticated
  using ((select public.app_role()) = 'ADMIN');
create policy salary_driver_read on public.salary_records for select to authenticated
  using (driver_id = (select public.current_driver_id()));
create policy salary_admin_read on public.salary_records for select to authenticated
  using ((select public.app_role()) = 'ADMIN');

-- ---------------------------------------------------------------- notifications
create policy notifications_own_read on public.notifications for select to authenticated
  using (user_id = (select auth.uid()));
create policy notifications_own_update on public.notifications for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- ---------------------------------------------------------------- AI (writes only by ai-proxy with the service role)
create policy ai_usage_own_read on public.ai_usage for select to authenticated
  using (user_id = (select auth.uid()));
create policy ai_usage_admin_read on public.ai_usage for select to authenticated
  using ((select public.app_role()) = 'ADMIN');
-- ai_cache: RLS on and no policy = no client access at all.
