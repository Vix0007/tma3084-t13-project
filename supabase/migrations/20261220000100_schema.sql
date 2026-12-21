-- VanQ schema (SDS 4.1 / 4.2). Owner: Vickson (Support Manager, Backend & AI).
-- 13 tables of SRS Table 3.10. All times are timestamptz (UTC, shown in MYT); money is numeric(10,2) in RM.

create extension if not exists btree_gist with schema extensions;

-- ---------------------------------------------------------------- enums
create type public.user_role         as enum ('CUSTOMER', 'DRIVER', 'ADMIN');
create type public.driver_status     as enum ('ACTIVE', 'INACTIVE');
create type public.van_status        as enum ('ACTIVE', 'MAINTENANCE');
create type public.pricing_type      as enum ('PER_TRIP', 'PER_KM');
create type public.rental_mode       as enum ('SELF_DRIVE', 'WITH_DRIVER');
create type public.booking_status    as enum ('PENDING', 'CONFIRMED', 'ONGOING', 'COMPLETED', 'CANCELLED');
create type public.doc_type          as enum ('IC_PASSPORT', 'RENTAL_FORM');
create type public.review_status     as enum ('PENDING', 'VERIFIED', 'REJECTED');
create type public.deposit_method    as enum ('CASH', 'BANK_TRANSFER');
create type public.deposit_status    as enum ('UNPAID', 'RECEIVED', 'REFUNDED');
create type public.notification_type as enum ('NEW_REQUEST', 'ASSIGNED', 'CONFIRMED', 'STATUS_CHANGED', 'CANCELLED', 'DOC_REJECTED');

-- ---------------------------------------------------------------- people
create table public.profiles (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  full_name  text not null check (char_length(full_name) between 2 and 100),
  email      text not null unique,
  phone      text check (phone is null or phone ~ '^\+?60\d{8,10}$'),
  role       public.user_role not null default 'CUSTOMER',
  fcm_token  text,
  created_at timestamptz not null default now()
);

create table public.drivers (
  driver_id         uuid primary key default gen_random_uuid(),
  user_id           uuid not null unique references public.profiles (user_id) on delete restrict,
  pay_rate_per_trip numeric(8,2) not null default 150.00 check (pay_rate_per_trip > 0),
  status            public.driver_status not null default 'ACTIVE'
);

-- ---------------------------------------------------------------- fleet and catalogue
create table public.vans (
  van_id    uuid primary key default gen_random_uuid(),
  plate_no  text not null unique check (plate_no = upper(plate_no)),
  model     text not null check (char_length(model) between 1 and 60),
  seats     smallint not null check (seats between 1 and 18),
  status    public.van_status not null default 'ACTIVE',
  photo_url text
);

create table public.destinations (
  destination_id uuid primary key default gen_random_uuid(),
  name           text not null,
  area           text not null,
  category       text not null check (category in ('nature', 'culture', 'food', 'beach', 'family', 'other')),
  description    text check (description is null or char_length(description) <= 500),
  is_featured    boolean not null default false,
  is_popular     boolean not null default false,
  unique (area, name)
);

create table public.pricing_rules (
  rule_id          uuid primary key default gen_random_uuid(),
  pricing_type     public.pricing_type not null,
  rate             numeric(8,2) not null check (rate > 0),
  driver_addon_fee numeric(8,2) not null default 0 check (driver_addon_fee >= 0),
  effective_from   timestamptz not null default now()
);

-- ---------------------------------------------------------------- bookings
create sequence public.booking_ref_seq;

create table public.bookings (
  booking_id        uuid primary key default gen_random_uuid(),
  booking_ref       text not null unique check (booking_ref ~ '^VQ-\d{4}-\d{4,}$'),
  customer_id       uuid references public.profiles (user_id) on delete set null,
  van_id            uuid not null references public.vans (van_id),
  driver_id         uuid references public.drivers (driver_id),
  destination_id    uuid not null references public.destinations (destination_id),
  rule_id           uuid not null references public.pricing_rules (rule_id),
  rental_mode       public.rental_mode not null,
  start_at          timestamptz not null,
  end_at            timestamptz not null,
  group_size        smallint not null check (group_size between 1 and 18),
  pickup_location   text not null check (char_length(pickup_location) between 5 and 200),
  quoted_price      numeric(10,2) not null check (quoted_price > 0),
  status            public.booking_status not null default 'PENDING',
  client_request_id uuid not null unique default gen_random_uuid(),
  created_at        timestamptz not null default now(),
  constraint bookings_period_valid check (end_at > start_at and end_at - start_at <= interval '14 days'),
  -- BR-03 (with driver needs a driver before CONFIRMED) and self-drive has no driver.
  constraint bookings_driver_matches_mode check (
    (rental_mode = 'SELF_DRIVE' and driver_id is null)
    or (rental_mode = 'WITH_DRIVER' and (driver_id is not null or status in ('PENDING', 'CANCELLED')))
  ),
  -- BR-01 / BR-02 / NFR-04: no overlapping active trips for a van or a driver. Half-open periods.
  constraint bookings_no_van_overlap exclude using gist
    (van_id with =, tstzrange(start_at, end_at, '[)') with &&)
    where (status in ('PENDING', 'CONFIRMED', 'ONGOING')),
  constraint bookings_no_driver_overlap exclude using gist
    (driver_id with =, tstzrange(start_at, end_at, '[)') with &&)
    where (driver_id is not null and status in ('PENDING', 'CONFIRMED', 'ONGOING'))
);
create index bookings_customer_idx on public.bookings (customer_id);
create index bookings_driver_idx on public.bookings (driver_id);

create table public.booking_documents (
  document_id   uuid primary key default gen_random_uuid(),
  booking_id    uuid not null references public.bookings (booking_id) on delete cascade,
  doc_type      public.doc_type not null,
  storage_path  text not null,
  review_status public.review_status not null default 'PENDING',
  reviewed_by   uuid references public.profiles (user_id),
  reject_reason text,
  unique (booking_id, doc_type),
  check (review_status <> 'REJECTED' or reject_reason is not null)
);

-- ---------------------------------------------------------------- money (FR-30)
create table public.deposits (
  deposit_id  uuid primary key default gen_random_uuid(),
  booking_id  uuid not null unique references public.bookings (booking_id),
  amount      numeric(10,2) not null check (amount > 0),
  method      public.deposit_method not null,
  status      public.deposit_status not null default 'UNPAID',
  received_at timestamptz,
  recorded_by uuid not null references public.profiles (user_id),
  check (status <> 'RECEIVED' or received_at is not null)
);

create table public.trip_income (
  income_id   uuid primary key default gen_random_uuid(),
  booking_id  uuid not null unique references public.bookings (booking_id),
  amount      numeric(10,2) not null check (amount >= 0),
  recorded_at timestamptz not null default now(),
  recorded_by uuid not null references public.profiles (user_id)
);

create table public.salary_records (
  salary_id     uuid primary key default gen_random_uuid(),
  driver_id     uuid not null references public.drivers (driver_id),
  period_start  date not null,
  period_end    date not null,
  trip_count    integer not null check (trip_count >= 0),
  rate_used     numeric(8,2) not null check (rate_used > 0),
  amount        numeric(10,2) not null,
  calculated_at timestamptz not null default now(),
  unique (driver_id, period_start, period_end),
  check (period_end >= period_start),
  check (amount = trip_count * rate_used)
);

-- ---------------------------------------------------------------- notifications and AI
create table public.notifications (
  notification_id uuid primary key default gen_random_uuid(),
  user_id         uuid not null references public.profiles (user_id) on delete cascade,
  booking_id      uuid references public.bookings (booking_id) on delete set null,
  type            public.notification_type not null,
  title           text not null check (char_length(title) <= 80),
  sent_at         timestamptz not null default now(),
  is_read         boolean not null default false
);
create index notifications_user_idx on public.notifications (user_id, sent_at desc);

create table public.ai_usage (
  usage_id      uuid primary key default gen_random_uuid(),
  user_id       uuid not null references public.profiles (user_id) on delete cascade,
  usage_date    date not null,
  request_count smallint not null default 0 check (request_count between 0 and 10),
  unique (user_id, usage_date)
);

-- No user column on purpose (NFR-AI-04): a cached answer can never be linked to a person.
create table public.ai_cache (
  cache_key     text primary key,
  response_json jsonb not null,
  created_at    timestamptz not null default now()
);

-- ---------------------------------------------------------------- triggers
-- Booking reference VQ-YYYY-NNNN (year in MYT).
create or replace function public.set_booking_ref() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.booking_ref is null then
    new.booking_ref := 'VQ-' || to_char(now() at time zone 'Asia/Kuching', 'YYYY') || '-'
                       || lpad(nextval('public.booking_ref_seq')::text, 4, '0');
  end if;
  return new;
end $$;
create trigger bookings_set_ref before insert on public.bookings
  for each row execute function public.set_booking_ref();

-- BR-05: group size must fit the van.
create or replace function public.check_group_fits_van() returns trigger
language plpgsql set search_path = '' as $$
declare v_seats smallint;
begin
  select seats into v_seats from public.vans where van_id = new.van_id;
  if new.group_size > v_seats then
    raise exception 'Group of % does not fit van with % seats (BR-05)', new.group_size, v_seats
      using errcode = 'check_violation';
  end if;
  return new;
end $$;
create trigger bookings_group_fits_van before insert or update of van_id, group_size on public.bookings
  for each row execute function public.check_group_fits_van();

-- BR-13: trip income only for a COMPLETED booking.
create or replace function public.check_income_booking_completed() returns trigger
language plpgsql set search_path = '' as $$
begin
  if not exists (select 1 from public.bookings
                 where booking_id = new.booking_id and status = 'COMPLETED') then
    raise exception 'Trip income can only be recorded for a COMPLETED booking (BR-13)';
  end if;
  return new;
end $$;
create trigger trip_income_booking_completed before insert or update on public.trip_income
  for each row execute function public.check_income_booking_completed();

-- New Auth user -> profiles row with role CUSTOMER. The role is never taken from the app.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_name text := nullif(trim(new.raw_user_meta_data ->> 'full_name'), '');
  v_local text := split_part(new.email, '@', 1);
begin
  if v_name is null then
    v_name := left(rpad(v_local, greatest(char_length(v_local), 2), '_'), 100);
  end if;
  insert into public.profiles (user_id, full_name, email, phone, role)
  values (new.id, left(v_name, 100), new.email,
          nullif(trim(new.raw_user_meta_data ->> 'phone'), ''), 'CUSTOMER');
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------- helpers used by RLS
create or replace function public.app_role() returns text
language sql stable security definer set search_path = '' as $$
  select role::text from public.profiles where user_id = auth.uid()
$$;

create or replace function public.current_driver_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select d.driver_id from public.drivers d where d.user_id = auth.uid()
$$;

grant execute on function public.app_role(), public.current_driver_id() to authenticated;
