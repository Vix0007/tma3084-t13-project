-- Storage bucket for identity documents and rental forms (SDS 4.3), Realtime, and customer cancellation.

-- Private bucket; files live under {customer_id}/{client_request_id}/{file}.
insert into storage.buckets (id, name, public)
values ('booking-docs', 'booking-docs', false)
on conflict (id) do nothing;

create policy docs_owner_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'booking-docs' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy docs_owner_read on storage.objects for select to authenticated
  using (bucket_id = 'booking-docs' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy docs_admin_read on storage.objects for select to authenticated
  using (bucket_id = 'booking-docs' and (select public.app_role()) = 'ADMIN');

-- Live updates for UI-06 / UI-07 / UI-08 (RLS limits each user's events to rows they can read).
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.bookings, public.notifications;
  end if;
end $$;

-- BR-08: a customer may cancel only their own PENDING booking.
create or replace function public.cancel_my_booking(p_booking_id uuid) returns public.booking_status
language plpgsql security definer set search_path = '' as $$
declare b public.bookings;
begin
  select * into b from public.bookings
  where booking_id = p_booking_id and customer_id = auth.uid() for update;
  if not found then
    raise exception 'Booking not found' using errcode = '42501';
  end if;
  if b.status <> 'PENDING' then
    raise exception 'Only a pending booking can be cancelled in the app (BR-08)';
  end if;
  update public.bookings set status = 'CANCELLED' where booking_id = p_booking_id;
  return 'CANCELLED';
end $$;
revoke execute on function public.cancel_my_booking(uuid) from public, anon;
grant execute on function public.cancel_my_booking(uuid) to authenticated;
