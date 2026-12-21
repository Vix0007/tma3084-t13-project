-- Business functions (SDS 3.3: FR-20, FR-30, AI limit; SDS 4.3: get_my_trips).
-- Every write that protects money or prevents clashes runs here, next to the data, in one transaction.
-- Custom SQLSTATEs: VQ001 = with-driver booking has no available driver; VQ002 = booking cannot be assigned.

-- ---------------------------------------------------------------- shared
create or replace function public.require_admin() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if public.app_role() is distinct from 'ADMIN' then
    raise exception 'Only the Admin can do this (BR-14)' using errcode = '42501';
  end if;
end $$;

-- BR-06: a booking becomes CONFIRMED once van (and driver), both documents and the deposit are done.
create or replace function public.confirm_if_ready(p_booking_id uuid) returns public.booking_status
language plpgsql security definer set search_path = '' as $$
declare
  b public.bookings;
begin
  perform public.require_admin();
  select * into b from public.bookings where booking_id = p_booking_id for update;
  if not found then return null; end if;
  if b.status = 'PENDING'
     and (b.rental_mode = 'SELF_DRIVE' or b.driver_id is not null)
     and (select count(distinct doc_type) from public.booking_documents
          where booking_id = p_booking_id and review_status = 'VERIFIED') = 2
     and exists (select 1 from public.deposits where booking_id = p_booking_id and status = 'RECEIVED')
  then
    update public.bookings set status = 'CONFIRMED' where booking_id = p_booking_id;
    if b.customer_id is not null then
      insert into public.notifications (user_id, booking_id, type, title)
      values (b.customer_id, p_booking_id, 'CONFIRMED', 'Booking confirmed: ' || b.booking_ref);
    end if;
    return 'CONFIRMED';
  end if;
  return b.status;
end $$;

-- ---------------------------------------------------------------- FR-20 assignment
create or replace function public.get_assignment_options(p_booking_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  b public.bookings;
  v_period tstzrange;
  v_result jsonb;
begin
  perform public.require_admin();
  select * into b from public.bookings where booking_id = p_booking_id;
  if not found then
    raise exception 'Booking not found' using errcode = 'VQ002';
  end if;
  v_period := tstzrange(b.start_at, b.end_at, '[)');

  select jsonb_build_object(
    'booking', jsonb_build_object(
      'booking_id', b.booking_id, 'booking_ref', b.booking_ref, 'rental_mode', b.rental_mode,
      'status', b.status, 'start_at', b.start_at, 'end_at', b.end_at, 'group_size', b.group_size,
      'van_id', b.van_id, 'driver_id', b.driver_id,
      'customer_name', (select full_name from public.profiles where user_id = b.customer_id)),
    'vans', coalesce((
      select jsonb_agg(jsonb_build_object(
        'van_id', v.van_id, 'plate_no', v.plate_no, 'model', v.model, 'seats', v.seats,
        'is_free', c.booking_ref is null and v.seats >= b.group_size,
        'too_small', v.seats < b.group_size,
        'clash_ref', c.booking_ref, 'clash_start', c.start_at, 'clash_end', c.end_at)
        order by v.plate_no)
      from public.vans v
      left join lateral (
        select o.booking_ref, o.start_at, o.end_at from public.bookings o
        where o.van_id = v.van_id and o.booking_id <> b.booking_id
          and o.status in ('PENDING', 'CONFIRMED', 'ONGOING')
          and tstzrange(o.start_at, o.end_at, '[)') && v_period
        order by o.start_at limit 1) c on true
      where v.status = 'ACTIVE'), '[]'::jsonb),
    'drivers', coalesce((
      select jsonb_agg(jsonb_build_object(
        'driver_id', d.driver_id, 'full_name', p.full_name,
        'is_free', c.booking_ref is null,
        'clash_ref', c.booking_ref, 'clash_start', c.start_at, 'clash_end', c.end_at)
        order by p.full_name)
      from public.drivers d
      join public.profiles p on p.user_id = d.user_id
      left join lateral (
        select o.booking_ref, o.start_at, o.end_at from public.bookings o
        where o.driver_id = d.driver_id and o.booking_id <> b.booking_id
          and o.status in ('PENDING', 'CONFIRMED', 'ONGOING')
          and tstzrange(o.start_at, o.end_at, '[)') && v_period
        order by o.start_at limit 1) c on true
      where d.status = 'ACTIVE'), '[]'::jsonb)
  ) into v_result;
  return v_result;
end $$;

create or replace function public.assign_booking(p_booking_id uuid, p_van_id uuid, p_driver_id uuid default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  b public.bookings;
  v_driver uuid := p_driver_id;
  v_driver_user uuid;
  v_status public.booking_status;
begin
  perform public.require_admin();

  select * into b from public.bookings where booking_id = p_booking_id for update;
  if not found then
    raise exception 'Booking not found' using errcode = 'VQ002';
  end if;
  if b.status not in ('PENDING', 'CONFIRMED') then
    raise exception 'Booking % is % and cannot be assigned', b.booking_ref, b.status using errcode = 'VQ002';
  end if;
  if not exists (select 1 from public.vans where van_id = p_van_id and status = 'ACTIVE') then
    raise exception 'Van is not available (maintenance or unknown)' using errcode = 'VQ002';
  end if;

  if b.rental_mode = 'SELF_DRIVE' then
    v_driver := null;
  else
    if v_driver is null then
      raise exception 'A With-driver booking needs a driver (BR-03)' using errcode = 'VQ001';
    end if;
    select user_id into v_driver_user from public.drivers where driver_id = v_driver and status = 'ACTIVE';
    if v_driver_user is null then
      raise exception 'Driver is not active' using errcode = 'VQ001';
    end if;
  end if;

  -- The exclusion constraints are checked here and raise 23P01 on any overlap (NFR-04).
  update public.bookings set van_id = p_van_id, driver_id = v_driver where booking_id = p_booking_id;

  if v_driver_user is not null then
    insert into public.notifications (user_id, booking_id, type, title)
    values (v_driver_user, p_booking_id, 'ASSIGNED', 'New trip: ' || b.booking_ref);
  end if;
  if b.customer_id is not null then
    insert into public.notifications (user_id, booking_id, type, title)
    values (b.customer_id, p_booking_id, 'ASSIGNED', 'Van assigned: ' || b.booking_ref);
  end if;

  v_status := public.confirm_if_ready(p_booking_id);

  return jsonb_build_object(
    'booking_id', b.booking_id, 'booking_ref', b.booking_ref, 'status', v_status,
    'van_plate', (select plate_no from public.vans where van_id = p_van_id),
    'driver_name', (select p.full_name from public.drivers d join public.profiles p on p.user_id = d.user_id
                    where d.driver_id = v_driver));
end $$;

-- ---------------------------------------------------------------- FR-30 money
create or replace function public.record_deposit(p_booking_id uuid, p_amount numeric, p_method public.deposit_method)
returns public.deposits
language plpgsql security definer set search_path = '' as $$
declare r public.deposits;
begin
  perform public.require_admin();
  insert into public.deposits (booking_id, amount, method, status, received_at, recorded_by)
  values (p_booking_id, p_amount, p_method, 'RECEIVED', now(), auth.uid())
  on conflict (booking_id) do update
    set amount = excluded.amount, method = excluded.method, status = 'RECEIVED',
        received_at = coalesce(public.deposits.received_at, excluded.received_at),
        recorded_by = excluded.recorded_by
  returning * into r;
  perform public.confirm_if_ready(p_booking_id);
  return r;
end $$;

create or replace function public.record_trip_income(p_booking_id uuid, p_amount numeric)
returns public.trip_income
language plpgsql security definer set search_path = '' as $$
declare r public.trip_income;
begin
  perform public.require_admin();
  insert into public.trip_income (booking_id, amount, recorded_by)
  values (p_booking_id, p_amount, auth.uid())
  on conflict (booking_id) do update
    set amount = excluded.amount, recorded_at = now(), recorded_by = excluded.recorded_by
  returning * into r;
  return r;
end $$;

-- Salary for one calendar month in MYT (BR-13): Completed With-driver trips with a RECEIVED deposit.
create or replace function public.calculate_salaries(p_month date)
returns table (driver_id uuid, full_name text, trip_count integer, rate_used numeric, amount numeric)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_admin();
  p_month := date_trunc('month', p_month)::date;
  return query
  select d.driver_id, p.full_name,
         count(b.booking_id)::integer,
         d.pay_rate_per_trip,
         (count(b.booking_id) * d.pay_rate_per_trip)::numeric(10,2)
  from public.drivers d
  join public.profiles p on p.user_id = d.user_id
  left join public.bookings b
    on b.driver_id = d.driver_id
   and b.rental_mode = 'WITH_DRIVER'
   and b.status = 'COMPLETED'
   and exists (select 1 from public.deposits dp where dp.booking_id = b.booking_id and dp.status = 'RECEIVED')
   and (b.end_at at time zone 'Asia/Kuching') >= p_month
   and (b.end_at at time zone 'Asia/Kuching') <  p_month + interval '1 month'
  group by d.driver_id, p.full_name, d.pay_rate_per_trip, d.status
  -- Active drivers always get a line; an inactive driver still gets paid for trips done that month.
  having d.status = 'ACTIVE' or count(b.booking_id) > 0
  order by p.full_name;
end $$;

create or replace function public.save_salary_records(p_month date) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_start date := date_trunc('month', p_month)::date;
  v_end date := (date_trunc('month', p_month) + interval '1 month - 1 day')::date;
  v_rows integer;
begin
  perform public.require_admin();
  insert into public.salary_records (driver_id, period_start, period_end, trip_count, rate_used, amount)
  select s.driver_id, v_start, v_end, s.trip_count, s.rate_used, s.amount
  from public.calculate_salaries(v_start) s
  on conflict (driver_id, period_start, period_end) do update
    set trip_count = excluded.trip_count, rate_used = excluded.rate_used,
        amount = excluded.amount, calculated_at = now();
  get diagnostics v_rows = row_count;
  return v_rows;
end $$;

-- Monthly summary for UI-10. security_invoker: the caller's RLS applies; Admin only, grouped by month.
create or replace view public.v_income_summary with (security_invoker = true) as
with inc as (
  select date_trunc('month', b.end_at at time zone 'Asia/Kuching')::date as month, sum(ti.amount) as trip_income
  from public.trip_income ti join public.bookings b on b.booking_id = ti.booking_id
  group by 1),
dep as (
  select date_trunc('month', d.received_at at time zone 'Asia/Kuching')::date as month, sum(d.amount) as deposits_received
  from public.deposits d where d.status = 'RECEIVED'
  group by 1),
sal as (
  select period_start as month, sum(amount) as driver_salaries
  from public.salary_records group by 1),
months as (select month from inc union select month from dep union select month from sal)
select m.month,
       coalesce(inc.trip_income, 0)::numeric(10,2)        as trip_income,
       coalesce(dep.deposits_received, 0)::numeric(10,2)  as deposits_received,
       coalesce(sal.driver_salaries, 0)::numeric(10,2)    as driver_salaries,
       (coalesce(inc.trip_income, 0) - coalesce(sal.driver_salaries, 0))::numeric(10,2) as net_revenue
from months m
left join inc on inc.month = m.month
left join dep on dep.month = m.month
left join sal on sal.month = m.month
where (select public.app_role()) = 'ADMIN';

-- Income ledger rows for UI-10 (Admin): one line per recorded trip income in the month.
create or replace function public.get_income_ledger(p_month date)
returns table (booking_id uuid, booking_ref text, van text, rental_mode public.rental_mode,
               end_at timestamptz, amount numeric)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_admin();
  p_month := date_trunc('month', p_month)::date;
  return query
  select b.booking_id, b.booking_ref, v.model || ' · ' || v.plate_no, b.rental_mode, b.end_at, ti.amount
  from public.trip_income ti
  join public.bookings b on b.booking_id = ti.booking_id
  join public.vans v on v.van_id = b.van_id
  where (b.end_at at time zone 'Asia/Kuching') >= p_month
    and (b.end_at at time zone 'Asia/Kuching') <  p_month + interval '1 month'
  order by b.end_at desc;
end $$;

-- Driver's own earnings (UI-07 Earnings tab): same rule as calculate_salaries, own rows only.
create or replace function public.get_my_earnings(p_month date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_driver uuid := public.current_driver_id();
  v_rate numeric;
  v_trips jsonb;
begin
  if v_driver is null then
    raise exception 'Only drivers have earnings' using errcode = '42501';
  end if;
  p_month := date_trunc('month', p_month)::date;
  select pay_rate_per_trip into v_rate from public.drivers where driver_id = v_driver;
  select coalesce(jsonb_agg(jsonb_build_object(
           'booking_ref', b.booking_ref, 'destination', ds.name, 'van', v.model,
           'end_at', b.end_at) order by b.end_at desc), '[]'::jsonb)
    into v_trips
  from public.bookings b
  join public.destinations ds on ds.destination_id = b.destination_id
  join public.vans v on v.van_id = b.van_id
  where b.driver_id = v_driver and b.rental_mode = 'WITH_DRIVER' and b.status = 'COMPLETED'
    and exists (select 1 from public.deposits dp where dp.booking_id = b.booking_id and dp.status = 'RECEIVED')
    and (b.end_at at time zone 'Asia/Kuching') >= p_month
    and (b.end_at at time zone 'Asia/Kuching') <  p_month + interval '1 month';
  return jsonb_build_object(
    'driver_name', (select p.full_name from public.drivers d join public.profiles p on p.user_id = d.user_id
                    where d.driver_id = v_driver),
    'rate', v_rate, 'trips', v_trips, 'trip_count', jsonb_array_length(v_trips),
    'amount', (jsonb_array_length(v_trips) * v_rate)::numeric(10,2));
end $$;

-- ---------------------------------------------------------------- FR-21 support (customer contact without reading profiles)
create or replace function public.get_my_trips()
returns table (booking_id uuid, booking_ref text, status public.booking_status, start_at timestamptz,
               end_at timestamptz, group_size smallint, pickup_location text, destination text,
               van_model text, van_plate text, customer_name text, customer_phone text)
language sql stable security definer set search_path = '' as $$
  select b.booking_id, b.booking_ref, b.status, b.start_at, b.end_at, b.group_size, b.pickup_location,
         ds.name, v.model, v.plate_no, p.full_name, p.phone
  from public.bookings b
  join public.destinations ds on ds.destination_id = b.destination_id
  join public.vans v on v.van_id = b.van_id
  left join public.profiles p on p.user_id = b.customer_id
  where b.driver_id is not null and b.driver_id = public.current_driver_id()
    and b.status in ('CONFIRMED', 'ONGOING', 'COMPLETED')
  order by b.start_at
$$;

-- ---------------------------------------------------------------- AI daily limit (NFR-AI-03), service role only
create or replace function public.consume_ai_quota(p_user uuid) returns integer
language sql security definer set search_path = '' as $$
  insert into public.ai_usage (user_id, usage_date, request_count)
  values (p_user, (now() at time zone 'Asia/Kuching')::date, 1)
  on conflict (user_id, usage_date) do update
    set request_count = public.ai_usage.request_count + 1
    where public.ai_usage.request_count < 10
  returning request_count
$$;

create or replace function public.refund_ai_quota(p_user uuid) returns void
language sql security definer set search_path = '' as $$
  update public.ai_usage set request_count = greatest(request_count - 1, 0)
  where user_id = p_user and usage_date = (now() at time zone 'Asia/Kuching')::date
$$;

-- ---------------------------------------------------------------- execute grants
revoke execute on function public.consume_ai_quota(uuid), public.refund_ai_quota(uuid)
  from public, anon, authenticated;
grant execute on function public.consume_ai_quota(uuid), public.refund_ai_quota(uuid) to service_role;

revoke execute on function public.confirm_if_ready(uuid), public.require_admin() from public, anon;
revoke execute on function public.get_assignment_options(uuid), public.assign_booking(uuid, uuid, uuid),
  public.record_deposit(uuid, numeric, public.deposit_method), public.record_trip_income(uuid, numeric),
  public.calculate_salaries(date), public.save_salary_records(date), public.get_income_ledger(date),
  public.get_my_earnings(date), public.get_my_trips() from public, anon;
grant execute on function public.get_assignment_options(uuid), public.assign_booking(uuid, uuid, uuid),
  public.record_deposit(uuid, numeric, public.deposit_method), public.record_trip_income(uuid, numeric),
  public.calculate_salaries(date), public.save_salary_records(date), public.get_income_ledger(date),
  public.get_my_earnings(date), public.get_my_trips(), public.confirm_if_ready(uuid) to authenticated;
grant select on public.v_income_summary to authenticated;
