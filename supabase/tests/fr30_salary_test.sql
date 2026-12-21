-- FR-30 Trip Income & Driver Salary: TC-30-01 (exact salary, BR-13 filters, MYT boundary) and
-- TC-30-03 (no duplicate financial entries). STD Table 2.1.
begin;
select plan(12);

-- ---------------------------------------------------------------- TC-30-01 Dataset 1
select tests.seed_fr30_november(false);
set local role authenticated;
select tests.claims(tests.id('a1'));
select is((select trip_count from public.calculate_salaries('2026-11-01') where driver_id = tests.id('d1')),
  3, 'TC-30-01 D1: Driver A has 3 counted trips');
select is((select amount from public.calculate_salaries('2026-11-01') where driver_id = tests.id('d1')),
  450.00::numeric, 'TC-30-01 D1: Driver A salary RM 450.00 (AC1)');
reset role;

-- ---------------------------------------------------------------- TC-30-01 Dataset 2 + TC-30-03
select tests.seed_fr30_dataset2();
set local role authenticated;
select tests.claims(tests.id('a1'));

select is((select trip_count from public.calculate_salaries('2026-11-01') where driver_id = tests.id('d1')),
  4, 'TC-30-01 D2: 4 counted (cancelled, self-drive, unpaid-deposit and 1 Dec MYT trips excluded)');
select is((select amount from public.calculate_salaries('2026-11-15') where driver_id = tests.id('d1')),
  600.00::numeric, 'TC-30-01 D2: RM 600.00 (any day of the month selects the whole MYT month)');
select is((select amount from public.calculate_salaries('2026-11-01') where driver_id = tests.id('d2')),
  0.00::numeric, 'TC-30-01 D2: Driver B with no trips gets RM 0.00');
reset role;
-- The STD's "Self-drive with driver_id set" case cannot exist: the bookings_driver_matches_mode check rejects it,
-- so a Self-drive trip can never be paid as a driver trip.
select throws_ok($q$select tests.booking('b399', 'VQ-2026-0399', 'f2', 'd1', 'SELF_DRIVE',
  '2026-11-27 08:00+08', '2026-11-27 18:00+08', 'COMPLETED')$q$,
  '23514', null, 'TC-30-01 D2: a COMPLETED Self-drive booking with driver_id set is rejected by the database');
set local role authenticated;
select tests.claims(tests.id('a1'));
select public.save_salary_records('2026-11-01');
select public.save_salary_records('2026-11-01');
select is((select count(*) from public.salary_records
           where driver_id = tests.id('d1') and period_start = '2026-11-01' and period_end = '2026-11-30'),
  1::bigint, 'TC-30-01: saving twice keeps exactly 1 salary row for Driver A / Nov');

-- TC-30-03
select public.record_deposit(tests.id('b306'), 100.00, 'CASH');
select public.record_deposit(tests.id('b306'), 100.00, 'CASH');
select is((select count(*) from public.deposits where booking_id = tests.id('b306')), 1::bigint,
  'TC-30-03: repeated record_deposit keeps 1 row');
select is((select status::text from public.deposits where booking_id = tests.id('b306')), 'RECEIVED',
  'TC-30-03: deposit is RECEIVED');
select public.record_trip_income(tests.id('b303'), 450.00);
select public.record_trip_income(tests.id('b303'), 480.00);
select is((select count(*)::text || ' @ ' || max(amount)::text from public.trip_income where booking_id = tests.id('b303')),
  '1 @ 480.00', 'TC-30-03: repeated record_trip_income keeps 1 row with the corrected amount');
select throws_ok(format('select public.record_trip_income(%L, 100)', tests.id('b309')),
  'P0001', null, 'TC-30-03: income for a CANCELLED booking is rejected');
select is((select count(*) from public.trip_income where booking_id = tests.id('b309')), 0::bigint,
  'TC-30-03: no row added for the cancelled booking');

select * from finish();
rollback;
