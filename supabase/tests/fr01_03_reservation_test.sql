-- FR-01 to FR-03 van reservation (owner: Izzat). STD Table 2.1, TC-01-01 .. TC-03-01.
-- Every date is relative to now() so BR-04 (start at least 24 h ahead) always holds.
-- Day blocks keep the test cases apart: TC-01 days 5-6, TC-01-02 days 7, TC-02 days 9-12.
begin;
select plan(40);
select tests.seed_base();

-- Helpers for this file: run a statement as the current role and return its value, or 'ERROR <sqlstate>'.
create or replace function tests.val(p_sql text) returns text language plpgsql as $$
declare v text;
begin
  execute p_sql into v;
  return coalesce(v, 'NULL');
exception when others then
  return 'ERROR ' || sqlstate;
end $$;
create or replace function tests.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'no error';
exception when others then
  return sqlstate;
end $$;
create or replace function tests.d(p_day int, p_hour int) returns timestamptz language sql stable as $$
  select date_trunc('day', now()) + make_interval(days => p_day, hours => p_hour)
$$;
create or replace function tests.book(p_req text, p_van text, p_mode text, p_start timestamptz, p_end timestamptz,
  p_group int default 4, p_pickup text default 'Kuching Waterfront Hotel') returns text language sql as $$
  select format('select public.submit_booking(%L, %L, %L, %L, %L, %L, %s, %L)::text',
    tests.id(p_req), tests.id(p_van), tests.id('de51'), p_mode, p_start, p_end, p_group, p_pickup)
$$;
grant execute on all functions in schema tests to authenticated;

set local role authenticated;

-- ---------------------------------------------------------------- TC-01-01 availability (FR-01 AC1, step 4; NFR-03)
-- Lee (c1) books van f2 for days 5-6. Aisyah (c2) then checks the same dates.
select tests.claims(tests.id('c1'));
select lives_ok(tests.book('cc101', 'f2', 'SELF_DRIVE', tests.d(5, 8), tests.d(6, 18), 6),
  'TC-01-01 setup: Lee books van f2 for days 5-6');
select tests.claims(tests.id('c2'));
select is(tests.val(format('select is_free::text from public.available_vans(%L, %L, 4) where van_id = %L',
  tests.d(5, 9), tests.d(5, 17), tests.id('f2'))), 'false',
  'TC-01-01: van f2 shows as booked to another customer for overlapping dates');
select is(tests.val(format('select is_free::text from public.available_vans(%L, %L, 4) where van_id = %L',
  tests.d(5, 9), tests.d(5, 17), tests.id('f1'))), 'true',
  'TC-01-01: van f1 shows as free for the same dates');
select is(tests.val(format('select count(*)::text from public.available_vans(%L, %L, 4)',
  tests.d(5, 9), tests.d(5, 17))), '3',
  'TC-01-01: only the 3 ACTIVE vans are listed (f4 in maintenance is hidden)');
select is(tests.val(format('select string_agg(van_id::text, '','') from public.available_vans(%L, %L, 14)',
  tests.d(8, 9), tests.d(8, 17))), tests.id('f2')::text,
  'TC-01-01: a group of 14 sees only the 18-seat van (BR-05)');

-- ---------------------------------------------------------------- TC-01-02 no double booking (FR-01 AC2, BR-01, NFR-04)
select is(tests.err(tests.book('cc102', 'f2', 'SELF_DRIVE', tests.d(6, 8), tests.d(6, 20))), '23P01',
  'TC-01-02: an overlapping booking of the same van is refused (23P01)');
select is(tests.err(tests.book('cc103', 'f2', 'SELF_DRIVE', tests.d(6, 18), tests.d(7, 18))), 'no error',
  'TC-01-02: a booking that starts exactly when the last one ends is accepted (half-open periods)');
select tests.claims(tests.id('c1'));
select is(tests.val(format('select public.cancel_my_booking((select booking_id from public.bookings where client_request_id = %L))::text',
  tests.id('cc101'))), 'CANCELLED', 'TC-01-02 setup: Lee cancels his Pending booking');
select tests.claims(tests.id('c2'));
select is(tests.err(tests.book('cc104', 'f2', 'SELF_DRIVE', tests.d(5, 9), tests.d(5, 17))), 'no error',
  'TC-01-02: once cancelled, the van can be booked for those dates again');

-- ---------------------------------------------------------------- TC-01-03 input validation (BR-04, BR-05, FR-01 AC4)
select is(tests.err(tests.book('cc105', 'f1', 'SELF_DRIVE', tests.d(8, 18), tests.d(8, 8))), '23514',
  'TC-01-03: return before pickup is refused');
select is(tests.err(tests.book('cc106', 'f1', 'SELF_DRIVE', tests.d(20, 8), tests.d(35, 8))), '23514',
  'TC-01-03: a 15-day trip is refused (maximum 14 days, BR-04)');
select is(tests.err(tests.book('cc107', 'f1', 'SELF_DRIVE', tests.d(20, 8), tests.d(34, 8))), 'no error',
  'TC-01-03: a 14-day trip (boundary) is accepted');
select is(tests.err(tests.book('cc108', 'f3', 'SELF_DRIVE', tests.d(20, 8), tests.d(21, 8), 13)), '23514',
  'TC-01-03: a group of 13 in a 12-seat van is refused (BR-05)');
select is(tests.err(tests.book('cc109', 'f3', 'SELF_DRIVE', tests.d(20, 8), tests.d(21, 8), 0)), '23514',
  'TC-01-03: a group of 0 is refused');
select is(tests.err(tests.book('cc110', 'f3', 'SELF_DRIVE', tests.d(20, 8), tests.d(21, 8), 4, 'Hot')), '23514',
  'TC-01-03: a pickup point under 5 characters is refused');

-- ---------------------------------------------------------------- TC-01-04 privacy and cancellation (NFR-03, BR-08)
select tests.claims(tests.id('c1'));
select lives_ok(tests.book('cc111', 'f3', 'SELF_DRIVE', tests.d(25, 8), tests.d(26, 8)),
  'TC-01-04 setup: Lee books van f3 for days 25-26');
select tests.claims(tests.id('c2'));
select is(tests.val(format('select count(*)::text from public.bookings where customer_id = %L', tests.id('c1'))), '0',
  'TC-01-04: Aisyah cannot read any of Lee''s bookings (RLS)');
select is(tests.err(format('select public.cancel_my_booking((select booking_id from public.bookings where client_request_id = %L))',
  tests.id('cc111'))), '42501', 'TC-01-04: Aisyah cannot cancel Lee''s booking');
reset role;
update public.bookings set status = 'CONFIRMED', driver_id = null where client_request_id = tests.id('cc111');
set local role authenticated;
select tests.claims(tests.id('c1'));
select is(tests.err(format('select public.cancel_my_booking((select booking_id from public.bookings where client_request_id = %L))',
  tests.id('cc111'))), 'P0001', 'TC-01-04: a Confirmed booking cannot be cancelled in the app (BR-08)');

-- ---------------------------------------------------------------- TC-01-05 Pending expiry after 48 h (BR-07)
reset role;
select tests.booking('b151', 'VQ-2026-0151', 'f1', null, 'SELF_DRIVE', tests.d(40, 8), tests.d(41, 8), 'PENDING');
select tests.booking('b152', 'VQ-2026-0152', 'f3', null, 'SELF_DRIVE', tests.d(40, 8), tests.d(41, 8), 'PENDING');
update public.bookings set created_at = now() - interval '49 hours' where booking_id = tests.id('b151');
update public.bookings set created_at = now() - interval '2 hours'  where booking_id = tests.id('b152');
select is(tests.val('select public.expire_pending_bookings()::text'), '1',
  'TC-01-05: the expiry job cancels exactly one booking');
select is((select status::text from public.bookings where booking_id = tests.id('b151')), 'CANCELLED',
  'TC-01-05: a booking Pending for 49 hours is cancelled (BR-07)');
select is((select status::text from public.bookings where booking_id = tests.id('b152')), 'PENDING',
  'TC-01-05: a booking Pending for 2 hours is kept');

-- ---------------------------------------------------------------- TC-02-01 driver capacity (FR-02 AC1, AC4; BR-03; R4)
set local role authenticated;
select tests.claims(tests.id('c1'));
select is(tests.val(format('select peak_with_driver::text || ''/'' || active_drivers from public.driver_capacity(%L, %L)',
  tests.d(9, 8), tests.d(9, 18))), '0/2', 'TC-02-01: no With-driver trips yet: 0 of 2 drivers busy');
select lives_ok(tests.book('cc201', 'f1', 'WITH_DRIVER', tests.d(9, 8), tests.d(9, 12)),
  'TC-02-01 setup: With-driver trip 08:00-12:00 on van f1');
select tests.claims(tests.id('c2'));
select lives_ok(tests.book('cc202', 'f3', 'WITH_DRIVER', tests.d(9, 14), tests.d(9, 18)),
  'TC-02-01 setup: With-driver trip 14:00-18:00 on van f3');
select is(tests.val(format('select peak_with_driver::text from public.driver_capacity(%L, %L)', tests.d(9, 8), tests.d(9, 18))),
  '1', 'TC-02-01: two trips that do not overlap each other need only 1 driver at a time');
select lives_ok(tests.book('cc203', 'f2', 'WITH_DRIVER', tests.d(9, 10), tests.d(9, 16)),
  'TC-02-01: a third With-driver trip 10:00-16:00 fits (at most 2 trips at once)');
select tests.claims(tests.id('c1'));
select is(tests.err(tests.book('cc204', 'f2', 'WITH_DRIVER', tests.d(10, 8), tests.d(10, 18))), 'no error',
  'TC-02-01 setup: With-driver trip on van f2, day 10');
select tests.claims(tests.id('c2'));
select is(tests.err(tests.book('cc205', 'f1', 'WITH_DRIVER', tests.d(10, 9), tests.d(10, 17))), 'no error',
  'TC-02-01 setup: second With-driver trip on van f1, day 10 (both drivers now busy)');
select is(tests.err(tests.book('cc206', 'f3', 'WITH_DRIVER', tests.d(10, 10), tests.d(10, 15))), 'VQ001',
  'TC-02-01: both drivers busy, so a third With-driver booking is refused (BR-03)');
select is(tests.err(tests.book('cc207', 'f3', 'SELF_DRIVE', tests.d(10, 10), tests.d(10, 15))), 'no error',
  'TC-02-01: Self-drive on the same dates is still accepted (FR-02 AC4)');

-- ---------------------------------------------------------------- TC-03-01 documents (FR-03 AC3, BR-10, NFR-03)
-- Files live in booking-docs/{customer_id}/{request_id}/; only the owner (and the Admin) can write or read them.
select tests.claims(tests.id('c1'));
select is(tests.err(format('insert into storage.objects (bucket_id, name) values (%L, %L)',
  'booking-docs', tests.id('c1')::text || '/' || tests.id('cc301')::text || '/ic_passport.jpg')), 'no error',
  'TC-03-01: Lee uploads his IC into his own folder');
select tests.claims(tests.id('c2'));
select is(tests.err(format('insert into storage.objects (bucket_id, name) values (%L, %L)',
  'booking-docs', tests.id('c1')::text || '/' || tests.id('cc302')::text || '/ic_passport.jpg')), '42501',
  'TC-03-01: Aisyah cannot upload into Lee''s folder');
select is(tests.val(format('select count(*)::text from storage.objects where name like %L', tests.id('c1')::text || '/%')), '0',
  'TC-03-01: Aisyah cannot see Lee''s files');
select is(tests.err(format('insert into public.booking_documents (booking_id, doc_type, storage_path) values ((select booking_id from public.bookings where client_request_id = %L), %L, %L)',
  tests.id('cc111'), 'RENTAL_FORM', tests.id('c2')::text || '/x/form.pdf')), '42501',
  'TC-03-01: Aisyah cannot attach a document to Lee''s booking');

-- Documents are linked in the same transaction as the booking (FR-01 step 5, FR-03 step 4).
select tests.claims(tests.id('c1'));
select is(tests.val(format($q$select (public.submit_booking(%L, %L, %L, 'SELF_DRIVE', %L, %L, 4, 'Kuching Waterfront Hotel',
    jsonb_build_array(jsonb_build_object('doc_type', 'IC_PASSPORT', 'storage_path', %L),
                      jsonb_build_object('doc_type', 'RENTAL_FORM', 'storage_path', %L))))->>'status'$q$,
    tests.id('cc303'), tests.id('f1'), tests.id('de51'), tests.d(45, 8), tests.d(46, 8),
    tests.id('c1')::text || '/cc303/ic_passport.jpg', tests.id('c1')::text || '/cc303/rental_form.pdf')), 'PENDING',
  'TC-03-01: submitting with both documents creates a Pending booking');
select is(tests.val(format('select count(*)::text from public.booking_documents d join public.bookings b using (booking_id) where b.client_request_id = %L and d.review_status = %L',
  tests.id('cc303'), 'PENDING')), '2', 'TC-03-01: both documents are stored with the booking, Pending review');
select is(tests.err(format($q$select public.submit_booking(%L, %L, %L, 'SELF_DRIVE', %L, %L, 4, 'Kuching Waterfront Hotel',
    jsonb_build_array(jsonb_build_object('doc_type', 'IC_PASSPORT', 'storage_path', %L),
                      jsonb_build_object('doc_type', 'RENTAL_FORM', 'storage_path', %L)))$q$,
    tests.id('cc304'), tests.id('f3'), tests.id('de51'), tests.d(45, 8), tests.d(46, 8),
    tests.id('c2')::text || '/x/ic_passport.jpg', tests.id('c1')::text || '/cc304/rental_form.pdf')), '42501',
  'TC-03-01: a document from another customer''s folder is refused');
select is(tests.val(format('select count(*)::text from public.bookings where client_request_id = %L', tests.id('cc304'))), '0',
  'TC-03-01: ... and no booking is created (all or nothing)');
select is(tests.err(format($q$select public.submit_booking(%L, %L, %L, 'SELF_DRIVE', %L, %L, 4, 'Kuching Waterfront Hotel',
    jsonb_build_array(jsonb_build_object('doc_type', 'IC_PASSPORT', 'storage_path', %L)))$q$,
    tests.id('cc305'), tests.id('f3'), tests.id('de51'), tests.d(45, 8), tests.d(46, 8),
    tests.id('c1')::text || '/cc305/ic_passport.jpg')), 'VQ003',
  'TC-03-01: only one of the two documents is refused (BR-09)');

select * from finish();
rollback;
