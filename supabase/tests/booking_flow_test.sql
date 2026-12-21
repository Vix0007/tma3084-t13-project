-- Booking life cycle (SDS Table 4.2) and the code-review fixes of 20/12/2026:
-- submit_booking, BR-06 on document review, document re-upload, own-folder check, update_trip_status,
-- salary for a driver set to inactive mid-month.
begin;
select plan(20);
select tests.seed_base();

-- ---------------------------------------------------------------- submit_booking (FR-01, BR-04, BR-12)
set local role authenticated;
select tests.claims(tests.id('c1'));
create temp table r1 on commit drop as
  select public.submit_booking(tests.id('ce01'), tests.id('f2'), tests.id('de51'), 'WITH_DRIVER',
    date_trunc('day', now()) + interval '3 days 08:00', date_trunc('day', now()) + interval '4 days 18:00',
    4, 'Kuching Waterfront Hotel') as j;
select is((select (j->>'quoted_price')::numeric from r1), 1000.00::numeric,
  'submit_booking: price set by the server, (350 + 150 driver) x 2 days = RM 1000.00');
select is((select j->>'status' from r1), 'PENDING', 'submit_booking: new booking is PENDING');
select ok((select j->>'booking_ref' from r1) ~ '^VQ-\d{4}-\d{4}$', 'submit_booking: booking_ref VQ-YYYY-NNNN');
select is((select (public.submit_booking(tests.id('ce01'), tests.id('f2'), tests.id('de51'), 'WITH_DRIVER',
    date_trunc('day', now()) + interval '3 days 08:00', date_trunc('day', now()) + interval '4 days 18:00',
    4, 'Kuching Waterfront Hotel'))->>'repeated'), 'true', 'submit_booking: same request id returns the same booking');
select is((select count(*) from public.bookings where client_request_id = tests.id('ce01')), 1::bigint,
  'submit_booking: a retry adds no second booking');
select throws_ok(format($q$select public.submit_booking(%L, %L, %L, 'SELF_DRIVE', now() + interval '2 hours',
  now() + interval '1 day', 2, 'Kuching Waterfront Hotel')$q$, tests.id('ce02'), tests.id('f1'), tests.id('de51')),
  'VQ003', null, 'submit_booking: a trip starting in under 24 hours is refused (BR-04)');
select throws_ok(format($q$select public.submit_booking(%L, %L, %L, 'SELF_DRIVE', now() + interval '3 days',
  now() + interval '4 days', 2, 'Kuching Waterfront Hotel')$q$, tests.id('ce03'), tests.id('f4'), tests.id('de51')),
  'VQ003', null, 'submit_booking: a van in maintenance cannot be booked');
select throws_ok(format($q$select public.submit_booking(%L, %L, %L, 'SELF_DRIVE',
  date_trunc('day', now()) + interval '4 days', date_trunc('day', now()) + interval '5 days', 2, 'Kuching Waterfront Hotel')$q$,
  tests.id('ce04'), tests.id('f2'), tests.id('de51')),
  '23P01', null, 'submit_booking: a van already held for those dates is refused (BR-01)');
select tests.claims(tests.id('a1'));
select throws_ok(format($q$select public.submit_booking(%L, %L, %L, 'SELF_DRIVE', now() + interval '3 days',
  now() + interval '4 days', 2, 'Kuching Waterfront Hotel')$q$, tests.id('ce05'), tests.id('f1'), tests.id('de51')),
  '42501', null, 'submit_booking: staff accounts cannot book');
select is((select count(*) from public.notifications where type = 'NEW_REQUEST'), 1::bigint,
  'submit_booking: the Admin gets one NEW_REQUEST notification');
reset role;

-- ---------------------------------------------------------------- BR-06 when the documents are verified last
select tests.booking('b501', 'VQ-2026-0501', 'f1', null, 'SELF_DRIVE', '2027-01-10 08:00+08', '2027-01-11 18:00+08', 'PENDING');
select tests.deposit('b501', 'RECEIVED');
insert into public.booking_documents (document_id, booking_id, doc_type, storage_path) values
  (tests.id('dc01'), tests.id('b501'), 'IC_PASSPORT', tests.id('c1')::text || '/r1/ic.jpg'),
  (tests.id('dc02'), tests.id('b501'), 'RENTAL_FORM', tests.id('c1')::text || '/r1/form.pdf');
set local role authenticated;
select tests.claims(tests.id('a1'));
update public.booking_documents set review_status = 'VERIFIED', reviewed_by = tests.id('a1') where document_id = tests.id('dc01');
select is((select status::text from public.bookings where booking_id = tests.id('b501')), 'PENDING',
  'BR-06: one verified document is not enough');
update public.booking_documents set review_status = 'VERIFIED', reviewed_by = tests.id('a1') where document_id = tests.id('dc02');
select is((select status::text from public.bookings where booking_id = tests.id('b501')), 'CONFIRMED',
  'BR-06: verifying the last document confirms the booking');

-- ---------------------------------------------------------------- rejected document, re-upload, own folder
select tests.booking('b502', 'VQ-2026-0502', 'f3', null, 'SELF_DRIVE', '2027-01-12 08:00+08', '2027-01-13 18:00+08', 'PENDING');
reset role;
insert into public.booking_documents (document_id, booking_id, doc_type, storage_path) values
  (tests.id('dc03'), tests.id('b502'), 'IC_PASSPORT', tests.id('c1')::text || '/r2/ic.jpg');
set local role authenticated;
select tests.claims(tests.id('a1'));
update public.booking_documents set review_status = 'REJECTED', reject_reason = 'Photo is blurred', reviewed_by = tests.id('a1')
  where document_id = tests.id('dc03');
select tests.claims(tests.id('c1'));
select is((select count(*) from public.notifications where type = 'DOC_REJECTED'), 1::bigint,
  'a rejected document sends DOC_REJECTED to the tourist');
select lives_ok(format('select public.resubmit_document(%L, %L)', tests.id('dc03'), tests.id('c1')::text || '/r2/ic2.jpg'),
  'the tourist can replace a rejected document');
select is((select review_status::text from public.booking_documents where document_id = tests.id('dc03')), 'PENDING',
  'the replaced document goes back to PENDING');
select throws_ok(format($q$insert into public.booking_documents (booking_id, doc_type, storage_path)
  values (%L, 'RENTAL_FORM', %L)$q$, tests.id('b502'), tests.id('c2')::text || '/x/form.pdf'),
  '42501', null, 'a tourist cannot attach a file from another user''s folder');
reset role;

-- ---------------------------------------------------------------- update_trip_status (FR-21)
select tests.booking('b503', 'VQ-2026-0503', 'f2', 'd1', 'WITH_DRIVER', '2027-01-15 08:00+08', '2027-01-15 18:00+08', 'CONFIRMED');
set local role authenticated;
select tests.claims(tests.id('e2'));
select throws_ok(format($q$select public.update_trip_status(%L, 'ONGOING')$q$, tests.id('b503')),
  '42501', null, 'another driver cannot change this trip');
select tests.claims(tests.id('e1'));
select is((select public.update_trip_status(tests.id('b503'), 'ONGOING')::text || ' then ' ||
                  public.update_trip_status(tests.id('b503'), 'COMPLETED')::text),
  'ONGOING then COMPLETED', 'the assigned driver moves the trip CONFIRMED -> ONGOING -> COMPLETED');
select throws_ok(format($q$select public.update_trip_status(%L, 'ONGOING')$q$, tests.id('b503')),
  'VQ003', null, 'a completed trip cannot go back');
reset role;

-- ---------------------------------------------------------------- salary for an inactive driver
select tests.booking('b504', 'VQ-2026-0504', 'f2', 'd2', 'WITH_DRIVER', '2026-11-08 08:00+08', '2026-11-08 18:00+08', 'COMPLETED');
select tests.deposit('b504', 'RECEIVED');
update public.drivers set status = 'INACTIVE' where driver_id = tests.id('d2');
set local role authenticated;
select tests.claims(tests.id('a1'));
select is((select amount from public.calculate_salaries('2026-11-01') where driver_id = tests.id('d2')), 150.00::numeric,
  'a driver set to inactive is still paid for trips done that month');

select * from finish();
rollback;
