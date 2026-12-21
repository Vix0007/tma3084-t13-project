-- FR-30 AC2 / NFR-03: TC-30-02. Customers and other drivers get no company revenue rows.
begin;
select plan(13);
select tests.seed_fr30_november(true);

set local role authenticated;

-- (a) a customer
select tests.claims(tests.id('c1'));
select is((select count(*) from public.deposits), 0::bigint, 'TC-30-02 (a): customer sees 0 deposits');
select is((select count(*) from public.trip_income), 0::bigint, 'TC-30-02 (a): customer sees 0 trip_income');
select is((select count(*) from public.v_income_summary), 0::bigint, 'TC-30-02 (a): customer sees 0 v_income_summary rows');
select is((select count(*) from public.salary_records), 0::bigint, 'TC-30-02 (a): customer sees 0 salary_records');
select throws_ok($$select * from public.calculate_salaries('2026-11-01')$$, '42501', null,
  'TC-30-02 (a): customer cannot run calculate_salaries');

-- (b) Driver B
select tests.claims(tests.id('e2'));
select is((select count(*) from public.deposits), 0::bigint, 'TC-30-02 (b): Driver B sees 0 deposits');
select is((select count(*) from public.trip_income), 0::bigint, 'TC-30-02 (b): Driver B sees 0 trip_income');
select is((select count(*) from public.v_income_summary), 0::bigint, 'TC-30-02 (b): Driver B sees 0 v_income_summary rows');
select throws_ok($$select * from public.calculate_salaries('2026-11-01')$$, '42501', null,
  'TC-30-02 (b): Driver B cannot run calculate_salaries');

-- Seed one salary row for each driver (as Admin), then (c) Driver A sees only their own.
select tests.claims(tests.id('a1'));
select is(public.save_salary_records('2026-11-01'), 2, 'Admin saved salary rows for both drivers');
select ok((select count(*) >= 1 from public.v_income_summary where month = '2026-11-01'),
  'Admin sees the November summary row');
select tests.claims(tests.id('e1'));
select is((select count(*) from public.salary_records), 1::bigint, 'TC-30-02 (c): Driver A sees exactly 1 salary row');
select is((select count(*) from public.salary_records where driver_id <> tests.id('d1')), 0::bigint,
  'TC-30-02 (c): none of the rows belong to another driver');

select * from finish();
rollback;
