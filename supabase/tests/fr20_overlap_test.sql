-- FR-20 Van & Driver Assignment: TC-20-01 (van clash), TC-20-02 (both drivers busy), TC-20-03 (success).
-- STD Table 2.1, part B of each test. Dates are December 2026 in MYT (+08).
begin;
select plan(16);
select tests.seed_base();

-- TC-20-01 data: #101 holds van f1 (V-01) 20-22 Dec; #102 wants it 21-23 Dec; #103 starts when #101 ends.
select tests.booking('b101', 'VQ-2026-0101', 'f1', null, 'SELF_DRIVE', '2026-12-20 08:00+08', '2026-12-22 18:00+08', 'CONFIRMED');
select tests.booking('b102', 'VQ-2026-0102', 'f2', null, 'SELF_DRIVE', '2026-12-21 08:00+08', '2026-12-23 18:00+08', 'PENDING', 'c2');
select tests.booking('b103', 'VQ-2026-0103', 'f3', null, 'SELF_DRIVE', '2026-12-22 18:00+08', '2026-12-23 12:00+08', 'PENDING', 'c2');
-- TC-20-02 data: drivers A and B both on With-driver trips covering 25 Dec; #104 needs a driver that day.
select tests.booking('b110', 'VQ-2026-0020', 'f2', 'd1', 'WITH_DRIVER', '2026-12-25 08:00+08', '2026-12-25 18:00+08', 'CONFIRMED');
select tests.booking('b111', 'VQ-2026-0021', 'f3', 'd2', 'WITH_DRIVER', '2026-12-25 09:00+08', '2026-12-25 17:00+08', 'CONFIRMED');
select tests.booking('b104', 'VQ-2026-0104', 'f1', null, 'WITH_DRIVER', '2026-12-25 07:00+08', '2026-12-25 19:00+08', 'PENDING');
-- TC-20-03 data: #105 ready (documents verified, deposit received); #106 deposit unpaid; #107 cancelled.
select tests.booking('b105', 'VQ-2026-0012', 'f1', null, 'WITH_DRIVER', '2026-12-27 08:00+08', '2026-12-27 18:00+08', 'PENDING');
select tests.verified_docs('b105'); select tests.deposit('b105', 'RECEIVED');
select tests.booking('b106', 'VQ-2026-0106', 'f3', null, 'WITH_DRIVER', '2026-12-29 08:00+08', '2026-12-29 18:00+08', 'PENDING');
select tests.verified_docs('b106'); select tests.deposit('b106', 'UNPAID');
select tests.booking('b107', 'VQ-2026-0107', 'f3', null, 'SELF_DRIVE', '2026-12-30 08:00+08', '2026-12-30 18:00+08', 'CANCELLED');

set local role authenticated;
select tests.claims(tests.id('a1'));   -- act as the Admin

-- ---------------------------------------------------------------- TC-20-01
select throws_ok(
  format('select public.assign_booking(%L, %L, null)', tests.id('b102'), tests.id('f1')),
  '23P01', null, 'TC-20-01: van clash rejected with SQLSTATE 23P01');
select ok(tests.error_of(format('select public.assign_booking(%L, %L, null)', tests.id('b102'), tests.id('f1')))
          like '%bookings_no_van_overlap%', 'TC-20-01: error names bookings_no_van_overlap (app reads the kind from it)');
select is((select van_id from public.bookings where booking_id = tests.id('b102')), tests.id('f2'),
  'TC-20-01: #102 unchanged after the clash');
select lives_ok(format('select public.assign_booking(%L, %L, null)', tests.id('b103'), tests.id('f1')),
  'TC-20-01: touching period (starts exactly when #101 ends) is accepted');

-- ---------------------------------------------------------------- TC-20-02
select is((select count(*) from jsonb_array_elements(public.get_assignment_options(tests.id('b104')) -> 'drivers') d
           where (d ->> 'is_free')::boolean), 0::bigint,
  'TC-20-02: options show no free driver on 25 Dec');
select is((select string_agg(d ->> 'clash_ref', ',' order by d ->> 'clash_ref')
           from jsonb_array_elements(public.get_assignment_options(tests.id('b104')) -> 'drivers') d),
  'VQ-2026-0020,VQ-2026-0021', 'TC-20-02: busy drivers carry their clashing booking refs');
select ok(tests.error_of(format('select public.assign_booking(%L, %L, %L)', tests.id('b104'), tests.id('f1'), tests.id('d1')))
          like '23P01%bookings_no_driver_overlap%', 'TC-20-02: busy driver rejected (23P01, bookings_no_driver_overlap)');
select throws_ok(format('select public.assign_booking(%L, %L, null)', tests.id('b104'), tests.id('f1')),
  'VQ001', null, 'TC-20-02: With-driver booking without a driver raises VQ001 (BR-03)');
select is((select driver_id from public.bookings where booking_id = tests.id('b104')), null::uuid,
  'TC-20-02: #104 unchanged');
select is((select count(*) from public.bookings a join public.bookings b
             on a.driver_id = b.driver_id and a.booking_id < b.booking_id
            and a.status in ('PENDING','CONFIRMED','ONGOING') and b.status in ('PENDING','CONFIRMED','ONGOING')
            and tstzrange(a.start_at, a.end_at, '[)') && tstzrange(b.start_at, b.end_at, '[)')),
  0::bigint, 'TC-20-02: 0 overlapping driver periods in bookings');

-- ---------------------------------------------------------------- TC-20-03
select is(public.assign_booking(tests.id('b105'), tests.id('f2'), tests.id('d2')) ->> 'status', 'CONFIRMED',
  'TC-20-03: ready booking becomes CONFIRMED on assignment (BR-06)');
select ok((select van_id = tests.id('f2') and driver_id = tests.id('d2') from public.bookings where booking_id = tests.id('b105')),
  'TC-20-03: van and driver saved');
reset role;   -- RLS shows each user only their own notifications, so count as the database owner
select is((select count(*) from public.notifications where booking_id = tests.id('b105') and type = 'ASSIGNED'
             and user_id in (tests.id('e2'), tests.id('c1'))), 2::bigint,
  'TC-20-03: ASSIGNED notifications for the driver and the customer');
set local role authenticated;
select is(public.assign_booking(tests.id('b106'), tests.id('f2'), tests.id('d1')) ->> 'status', 'PENDING',
  'TC-20-03: unpaid deposit -> van and driver held, status stays PENDING');
select throws_ok(format('select public.assign_booking(%L, %L, null)', tests.id('b107'), tests.id('f2')),
  'VQ002', null, 'TC-20-03: CANCELLED booking cannot be assigned (VQ002)');

select tests.claims(tests.id('c1'));   -- now a customer
select throws_ok(format('select public.assign_booking(%L, %L, %L)', tests.id('b106'), tests.id('f1'), tests.id('d2')),
  '42501', null, 'TC-20-03: a customer cannot assign (42501, BR-14)');

select * from finish();
rollback;
