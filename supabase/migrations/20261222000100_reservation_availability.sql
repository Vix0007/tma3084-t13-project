-- FR-01 to FR-03 fixes found by STD TC-01-01, TC-01-05 and TC-02-01 (defects D-05, D-06, D-07).
-- SDS 3.3.1 Algorithms A1 (availability), A2 (driver capacity) and the BR-07 expiry job.

-- ---------------------------------------------------------------- A1 available_vans (FR-01, D-05)
-- RLS hides other customers' bookings, so this runs as definer and returns van columns and a flag only:
-- no customer data leaves the database (NFR-03). Periods are half-open, like the exclusion constraints.
create or replace function public.available_vans(p_start timestamptz, p_end timestamptz, p_group_size integer)
returns table (van_id uuid, plate_no text, model text, seats smallint, photo_url text, is_free boolean)
language sql stable security definer set search_path = '' as $$
  select v.van_id, v.plate_no, v.model, v.seats, v.photo_url,
         not exists (select 1 from public.bookings b
                     where b.van_id = v.van_id
                       and b.status in ('PENDING', 'CONFIRMED', 'ONGOING')
                       and tstzrange(b.start_at, b.end_at, '[)') && tstzrange(p_start, p_end, '[)')) as is_free
  from public.vans v
  where v.status = 'ACTIVE' and v.seats >= p_group_size and p_end > p_start
  order by 6 desc, v.model;
$$;

-- ---------------------------------------------------------------- A2 driver_capacity (FR-02, BR-03, D-06)
-- With-driver trips running at once can only rise when a trip starts, so the peak inside the period is
-- reached at p_start or at the start of a booking inside it. Pending With-driver bookings have no driver
-- yet but still need one, so they are counted by rental_mode, not by driver_id.
create or replace function public.driver_capacity(p_start timestamptz, p_end timestamptz)
returns table (active_drivers integer, peak_with_driver integer)
language sql stable security definer set search_path = '' as $$
  with w as (
    select b.start_at, b.end_at from public.bookings b
    where b.rental_mode = 'WITH_DRIVER' and b.status in ('PENDING', 'CONFIRMED', 'ONGOING')
      and tstzrange(b.start_at, b.end_at, '[)') && tstzrange(p_start, p_end, '[)')),
  t as (
    select p_start as at
    union select w.start_at from w where w.start_at > p_start and w.start_at < p_end)
  select (select count(*) from public.drivers d where d.status = 'ACTIVE')::integer,
         coalesce((select max((select count(*) from w where w.start_at <= t.at and t.at < w.end_at)) from t), 0)::integer;
$$;

-- ---------------------------------------------------------------- submit_booking: BR-03 check + documents
-- Same as 20261220000600 plus two steps:
--  * driver capacity (D-06). The advisory lock lets only one With-driver submission check and insert at a time,
--    so two customers cannot both take the last free driver.
--  * p_documents (SRS FR-01 step 5, FR-03 step 4): the IC/passport and rental form are linked in the SAME
--    transaction as the booking, so a booking never exists without its documents. Optional (default empty) so the
--    older 8-argument calls still work; when given, it must hold exactly one IC_PASSPORT and one RENTAL_FORM
--    in the caller's own folder (RLS does not apply inside a definer function, so the folder is checked here).
drop function if exists public.submit_booking(uuid, uuid, uuid, public.rental_mode, timestamptz, timestamptz, integer, text);
create or replace function public.submit_booking(
  p_client_request_id uuid, p_van_id uuid, p_destination_id uuid, p_rental_mode public.rental_mode,
  p_start_at timestamptz, p_end_at timestamptz, p_group_size integer, p_pickup_location text,
  p_documents jsonb default '[]'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  b public.bookings;
  r public.pricing_rules;
  c record;
  v_days integer;
begin
  if public.app_role() is distinct from 'CUSTOMER' then
    raise exception 'Only a tourist account can book' using errcode = '42501';
  end if;
  select * into b from public.bookings where client_request_id = p_client_request_id;
  if found then
    if b.customer_id is distinct from v_uid then
      raise exception 'Request id already used' using errcode = 'VQ003';
    end if;
    return jsonb_build_object('booking_id', b.booking_id, 'booking_ref', b.booking_ref,
                              'quoted_price', b.quoted_price, 'status', b.status, 'repeated', true);
  end if;
  if p_start_at < now() + interval '24 hours' then
    raise exception 'Trips must start at least 24 hours from now (BR-04)' using errcode = 'VQ003';
  end if;
  if not exists (select 1 from public.vans where van_id = p_van_id and status = 'ACTIVE') then
    raise exception 'This van cannot be booked' using errcode = 'VQ003';
  end if;
  if jsonb_array_length(coalesce(p_documents, '[]'::jsonb)) > 0 and (
       jsonb_array_length(p_documents) <> 2
       or (select count(distinct d->>'doc_type') from jsonb_array_elements(p_documents) d
           where d->>'doc_type' in ('IC_PASSPORT', 'RENTAL_FORM')) <> 2) then
    raise exception 'Upload your IC or passport and the signed rental form (BR-09)' using errcode = 'VQ003';
  end if;
  if exists (select 1 from jsonb_array_elements(coalesce(p_documents, '[]'::jsonb)) d
             where split_part(d->>'storage_path', '/', 1) is distinct from v_uid::text) then
    raise exception 'File must be in your own folder' using errcode = '42501';
  end if;
  if p_rental_mode = 'WITH_DRIVER' then
    perform pg_advisory_xact_lock(hashtext('vanq_driver_capacity'));
    select * into c from public.driver_capacity(p_start_at, p_end_at);
    if c.peak_with_driver >= c.active_drivers then
      raise exception 'No driver is free for these dates. Self-drive is still available. (BR-03)'
        using errcode = 'VQ001';
    end if;
  end if;
  select * into r from public.pricing_rules
  where pricing_type = 'PER_TRIP' and effective_from <= now()
  order by effective_from desc limit 1;
  if not found then
    raise exception 'No price set yet. Please contact Van Sewa Samariang.' using errcode = 'VQ003';
  end if;
  v_days := greatest(1, ceil(extract(epoch from (p_end_at - p_start_at)) / 86400.0)::integer);

  insert into public.bookings (customer_id, van_id, destination_id, rule_id, rental_mode, start_at, end_at,
    group_size, pickup_location, quoted_price, client_request_id)
  values (v_uid, p_van_id, p_destination_id, r.rule_id, p_rental_mode, p_start_at, p_end_at,
    p_group_size, trim(p_pickup_location),
    (r.rate + case when p_rental_mode = 'WITH_DRIVER' then r.driver_addon_fee else 0 end) * v_days,
    p_client_request_id)
  returning * into b;

  insert into public.booking_documents (booking_id, doc_type, storage_path)
  select b.booking_id, (d->>'doc_type')::public.doc_type, d->>'storage_path'
  from jsonb_array_elements(coalesce(p_documents, '[]'::jsonb)) d;

  insert into public.notifications (user_id, booking_id, type, title)
  select p.user_id, b.booking_id, 'NEW_REQUEST', 'New booking request: ' || b.booking_ref
  from public.profiles p where p.role = 'ADMIN';

  return jsonb_build_object('booking_id', b.booking_id, 'booking_ref', b.booking_ref,
                            'quoted_price', b.quoted_price, 'status', b.status, 'repeated', false);
end $$;

-- ---------------------------------------------------------------- BR-07 expiry (D-07)
-- A Pending booking is cancelled 48 h after it was made, or when its start time passes, which frees the van.
create or replace function public.expire_pending_bookings() returns integer
language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  with x as (
    update public.bookings set status = 'CANCELLED'
    where status = 'PENDING' and (created_at < now() - interval '48 hours' or start_at <= now())
    returning booking_id, customer_id, booking_ref),
  note as (
    insert into public.notifications (user_id, booking_id, type, title)
    select x.customer_id, x.booking_id, 'CANCELLED', 'Booking ' || x.booking_ref || ' expired (not confirmed in 48 h)'
    from x where x.customer_id is not null)
  select count(*) into n from x;
  return n;
end $$;

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('vanq-expire-pending', '*/15 * * * *', 'select public.expire_pending_bookings()');
  end if;
end $$;

revoke execute on function public.available_vans(timestamptz, timestamptz, integer),
  public.driver_capacity(timestamptz, timestamptz),
  public.submit_booking(uuid, uuid, uuid, public.rental_mode, timestamptz, timestamptz, integer, text, jsonb),
  public.expire_pending_bookings() from public, anon;
grant execute on function public.available_vans(timestamptz, timestamptz, integer),
  public.driver_capacity(timestamptz, timestamptz),
  public.submit_booking(uuid, uuid, uuid, public.rental_mode, timestamptz, timestamptz, integer, text, jsonb) to authenticated;
revoke execute on function public.expire_pending_bookings() from authenticated;
