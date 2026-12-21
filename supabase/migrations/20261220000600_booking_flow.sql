-- Booking life cycle functions named in SDS Table 4.2, plus the BR-06 trigger on document review.
-- Screens: FR-01 booking form calls submit_booking; FR-21 trip schedule calls update_trip_status;
-- the document review screen just updates review_status (the trigger below does the rest).
-- VQ003 = request not allowed (wrong role, van not bookable, too late, bad status change).

-- ---------------------------------------------------------------- FR-01 submit_booking
-- Price is worked out here, never sent by the app (BR-12). Same client_request_id = same booking (retry-safe).
-- PER_TRIP rule: rate per started 24 h, plus the driver add-on per started 24 h for With-driver trips.
-- (FR-10 owner: change only this formula if the client's price list differs.)
create or replace function public.submit_booking(
  p_client_request_id uuid, p_van_id uuid, p_destination_id uuid, p_rental_mode public.rental_mode,
  p_start_at timestamptz, p_end_at timestamptz, p_group_size integer, p_pickup_location text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  b public.bookings;
  r public.pricing_rules;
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

  insert into public.notifications (user_id, booking_id, type, title)
  select p.user_id, b.booking_id, 'NEW_REQUEST', 'New booking request: ' || b.booking_ref
  from public.profiles p where p.role = 'ADMIN';

  return jsonb_build_object('booking_id', b.booking_id, 'booking_ref', b.booking_ref,
                            'quoted_price', b.quoted_price, 'status', b.status, 'repeated', false);
end $$;

-- ---------------------------------------------------------------- FR-21 update_trip_status
-- The assigned driver (or the Admin) moves a trip forward only: CONFIRMED -> ONGOING -> COMPLETED.
create or replace function public.update_trip_status(p_booking_id uuid, p_status public.booking_status)
returns public.booking_status language plpgsql security definer set search_path = '' as $$
declare b public.bookings;
begin
  select * into b from public.bookings where booking_id = p_booking_id for update;
  if not found
     or (public.app_role() is distinct from 'ADMIN'
         and (b.driver_id is null or b.driver_id is distinct from public.current_driver_id())) then
    raise exception 'Trip not found' using errcode = '42501';
  end if;
  if not ((b.status = 'CONFIRMED' and p_status = 'ONGOING') or (b.status = 'ONGOING' and p_status = 'COMPLETED')) then
    raise exception 'Cannot change a % trip to %', b.status, p_status using errcode = 'VQ003';
  end if;
  update public.bookings set status = p_status where booking_id = p_booking_id;
  if b.customer_id is not null then
    insert into public.notifications (user_id, booking_id, type, title)
    values (b.customer_id, p_booking_id, 'STATUS_CHANGED',
            'Trip ' || b.booking_ref || case when p_status = 'ONGOING' then ' has started' else ' is completed' end);
  end if;
  return p_status;
end $$;

-- ---------------------------------------------------------------- documents
-- BR-06: verifying the last document confirms the booking (same rule as deposit and assignment).
-- A rejection tells the tourist why (DOC_REJECTED).
create or replace function public.on_document_reviewed() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_customer uuid; v_ref text;
begin
  if new.review_status = 'VERIFIED' then
    perform public.confirm_if_ready(new.booking_id);
  elsif new.review_status = 'REJECTED' then
    select customer_id, booking_ref into v_customer, v_ref from public.bookings where booking_id = new.booking_id;
    if v_customer is not null then
      insert into public.notifications (user_id, booking_id, type, title)
      values (v_customer, new.booking_id, 'DOC_REJECTED', left('Please upload your document again: ' || v_ref, 80));
    end if;
  end if;
  return null;
end $$;
create trigger booking_documents_reviewed
  after update of review_status on public.booking_documents
  for each row when (new.review_status is distinct from old.review_status)
  execute function public.on_document_reviewed();

-- A rejected document can be replaced by its owner; it goes back to PENDING for review.
create or replace function public.resubmit_document(p_document_id uuid, p_storage_path text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if split_part(p_storage_path, '/', 1) is distinct from auth.uid()::text then
    raise exception 'File must be in your own folder' using errcode = '42501';
  end if;
  update public.booking_documents d
     set storage_path = p_storage_path, review_status = 'PENDING', reviewed_by = null, reject_reason = null
   where d.document_id = p_document_id and d.review_status = 'REJECTED'
     and exists (select 1 from public.bookings b where b.booking_id = d.booking_id and b.customer_id = auth.uid());
  if not found then
    raise exception 'Only your own rejected document can be replaced' using errcode = 'VQ003';
  end if;
end $$;

revoke execute on function public.submit_booking(uuid, uuid, uuid, public.rental_mode, timestamptz, timestamptz, integer, text),
  public.update_trip_status(uuid, public.booking_status), public.resubmit_document(uuid, text),
  public.on_document_reviewed() from public, anon;
grant execute on function public.submit_booking(uuid, uuid, uuid, public.rental_mode, timestamptz, timestamptz, integer, text),
  public.update_trip_status(uuid, public.booking_status), public.resubmit_document(uuid, text) to authenticated;
