-- Test helpers used by the other pgTAP files (runs first: files run in name order).
-- Fixed UUIDs so every test can refer to the same people, vans and bookings.
--   Admin a1 | Driver A user e1 -> driver d1 (Ahmad) | Driver B user e2 -> driver d2 (Rahman)
--   Customers c1 (Lee Wei Ming), c2 (Aisyah) | Vans f1..f4 (f4 in maintenance) | Destinations de51, de52 | Rule aa
-- pgTAP is installed on the Supabase test database; the local PGlite runner uses a small shim instead.
do $$ begin
  if exists (select 1 from pg_available_extensions where name = 'pgtap') then
    create extension if not exists pgtap with schema extensions;
  end if;
end $$;
begin;
select plan(1);

create schema if not exists tests;
grant usage on schema tests to anon, authenticated, service_role;

create or replace function tests.id(suffix text) returns uuid language sql immutable as $$
  select ('00000000-0000-0000-0000-' || lpad(suffix, 12, '0'))::uuid
$$;

-- Sets the JWT claims for the current transaction; call `set local role authenticated` around it.
create or replace function tests.claims(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
$$;

-- Returns 'SQLSTATE message' of an error raised by the statement, or 'no error'.
create or replace function tests.error_of(p_sql text) returns text language plpgsql as $$
declare st text; msg text;
begin
  execute p_sql;
  return 'no error';
exception when others then
  get stacked diagnostics st = returned_sqlstate, msg = message_text;
  return st || ' ' || msg;
end $$;

create or replace function tests.seed_base() returns void language plpgsql as $$
begin
  -- supabase db reset / test db loads seed.sql first; start from a known state (each test file rolls back).
  delete from public.pricing_rules;
  delete from public.destinations;
  delete from public.vans;
  insert into auth.users (id, email, raw_user_meta_data) values
    (tests.id('a1'), 'admin@vanq.test',   '{"full_name":"Van Sewa Admin"}'),
    (tests.id('e1'), 'ahmad@vanq.test',   '{"full_name":"Ahmad"}'),
    (tests.id('e2'), 'rahman@vanq.test',  '{"full_name":"Rahman"}'),
    (tests.id('c1'), 'leewm@vanq.test',   '{"full_name":"Lee Wei Ming","phone":"+60168890021"}'),
    (tests.id('c2'), 'aisyah@vanq.test',  '{"full_name":"Aisyah Rahman","phone":"+60123456789"}');
  update public.profiles set role = 'ADMIN'  where user_id = tests.id('a1');
  update public.profiles set role = 'DRIVER' where user_id in (tests.id('e1'), tests.id('e2'));
  insert into public.drivers (driver_id, user_id) values
    (tests.id('d1'), tests.id('e1')), (tests.id('d2'), tests.id('e2'));
  insert into public.vans (van_id, plate_no, model, seats, status) values
    (tests.id('f1'), 'QSA 1234 B', 'Toyota Hiace 2023', 12, 'ACTIVE'),
    (tests.id('f2'), 'QSB 5678 B', 'Foton View CS2 2024', 18, 'ACTIVE'),
    (tests.id('f3'), 'QSC 2468 B', 'Toyota Hiace 2024', 12, 'ACTIVE'),
    (tests.id('f4'), 'QSD 1357 B', 'Foton View CS2 2025', 18, 'MAINTENANCE');
  insert into public.destinations (destination_id, name, area, category, is_popular) values
    (tests.id('de51'), 'Bako National Park', 'Kuching', 'nature', true),
    (tests.id('de52'), 'Semenggoh Nature Reserve', 'Kuching', 'nature', true);
  insert into public.pricing_rules (rule_id, pricing_type, rate, driver_addon_fee)
    values (tests.id('aa'), 'PER_TRIP', 350.00, 150.00);
end $$;

create or replace function tests.booking(
  p_id text, p_ref text, p_van text, p_driver text, p_mode public.rental_mode,
  p_start timestamptz, p_end timestamptz, p_status public.booking_status, p_customer text default 'c1')
returns uuid language plpgsql as $$
begin
  insert into public.bookings (booking_id, booking_ref, customer_id, van_id, driver_id, destination_id, rule_id,
    rental_mode, start_at, end_at, group_size, pickup_location, quoted_price, status)
  values (tests.id(p_id), p_ref, tests.id(p_customer), tests.id(p_van),
    case when p_driver is null then null else tests.id(p_driver) end,
    tests.id('de51'), tests.id('aa'), p_mode, p_start, p_end, 4, 'Kuching Waterfront Hotel', 500.00, p_status);
  return tests.id(p_id);
end $$;

create or replace function tests.deposit(p_booking text, p_status public.deposit_status) returns void
language sql as $$
  insert into public.deposits (booking_id, amount, method, status, received_at, recorded_by)
  values (tests.id(p_booking), 100.00, 'BANK_TRANSFER', p_status,
          case when p_status = 'RECEIVED' then now() end, tests.id('a1'));
$$;

create or replace function tests.verified_docs(p_booking text) returns void language sql as $$
  insert into public.booking_documents (booking_id, doc_type, storage_path, review_status, reviewed_by) values
    (tests.id(p_booking), 'IC_PASSPORT', 'c1/x/ic.jpg', 'VERIFIED', tests.id('a1')),
    (tests.id(p_booking), 'RENTAL_FORM', 'c1/x/form.pdf', 'VERIFIED', tests.id('a1'));
$$;

-- FR-30 data for November 2026 (STD Table 2.1, TC-30-01 Dataset 1 + Dataset 2). All times in MYT (+08).
create or replace function tests.seed_fr30_november(p_dataset2 boolean default true) returns void
language plpgsql as $$
begin
  perform tests.seed_base();
  -- Dataset 1: Driver A, 3 COMPLETED With-driver trips, each with a RECEIVED deposit.
  perform tests.booking('b301', 'VQ-2026-0301', 'f1', 'd1', 'WITH_DRIVER', '2026-11-05 08:00+08', '2026-11-05 18:00+08', 'COMPLETED');
  perform tests.booking('b302', 'VQ-2026-0302', 'f1', 'd1', 'WITH_DRIVER', '2026-11-10 08:00+08', '2026-11-10 18:00+08', 'COMPLETED');
  perform tests.booking('b303', 'VQ-2026-0303', 'f1', 'd1', 'WITH_DRIVER', '2026-11-15 08:00+08', '2026-11-15 18:00+08', 'COMPLETED');
  perform tests.deposit('b301', 'RECEIVED'); perform tests.deposit('b302', 'RECEIVED'); perform tests.deposit('b303', 'RECEIVED');
  if p_dataset2 then perform tests.seed_fr30_dataset2(); end if;
end $$;

create or replace function tests.seed_fr30_dataset2() returns void language plpgsql as $$
begin
  -- Dataset 2 additions.
  perform tests.booking('b304', 'VQ-2026-0304', 'f2', 'd1', 'WITH_DRIVER', '2026-11-18 08:00+08', '2026-11-18 18:00+08', 'CANCELLED');
  perform tests.deposit('b304', 'RECEIVED');
  perform tests.booking('b305', 'VQ-2026-0305', 'f2', null, 'SELF_DRIVE', '2026-11-19 08:00+08', '2026-11-19 18:00+08', 'COMPLETED');
  perform tests.deposit('b305', 'RECEIVED');
  perform tests.booking('b306', 'VQ-2026-0306', 'f1', 'd1', 'WITH_DRIVER', '2026-11-20 08:00+08', '2026-11-20 18:00+08', 'COMPLETED');
  perform tests.deposit('b306', 'UNPAID');
  -- Ends 30 Nov 23:30 MYT (= 15:30 UTC): inside November.
  perform tests.booking('b307', 'VQ-2026-0307', 'f1', 'd1', 'WITH_DRIVER', '2026-11-30 20:00+08', '2026-11-30 23:30+08', 'COMPLETED');
  perform tests.deposit('b307', 'RECEIVED');
  -- Ends 1 Dec 00:30 MYT (= 30 Nov 16:30 UTC): outside November in MYT, inside it in UTC.
  perform tests.booking('b308', 'VQ-2026-0308', 'f2', 'd1', 'WITH_DRIVER', '2026-11-30 23:30+08', '2026-12-01 00:30+08', 'COMPLETED');
  perform tests.deposit('b308', 'RECEIVED');
  -- A cancelled booking used by TC-30-03.
  perform tests.booking('b309', 'VQ-2026-0309', 'f3', null, 'SELF_DRIVE', '2026-11-21 08:00+08', '2026-11-21 18:00+08', 'CANCELLED');
  -- Recorded trip income so the Admin summary has a November row.
  insert into public.trip_income (booking_id, amount, recorded_by) values
    (tests.id('b301'), 470.00, tests.id('a1')), (tests.id('b302'), 650.00, tests.id('a1'));
end $$;

grant execute on all functions in schema tests to authenticated, service_role;

select ok(true, 'test helpers created');
select * from finish();
commit;
