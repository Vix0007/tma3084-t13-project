-- Supporting database tests for TC-AUTH-01 (profiles and roles, NFR-03) and TC-AI-06 (daily limit, NFR-AI-03).
begin;
select plan(12);
select tests.seed_base();

-- handle_new_user: every new account is a CUSTOMER; a missing name falls back to the email (min 2 chars).
insert into auth.users (id, email) values (tests.id('c9'), 'a@vanq.test');
select is((select role::text from public.profiles where user_id = tests.id('c9')), 'CUSTOMER',
  'new account gets role CUSTOMER');
select is((select full_name from public.profiles where user_id = tests.id('c9')), 'a_',
  'one-letter email name padded to 2 characters, sign-up does not fail');
insert into auth.users (id, email, raw_user_meta_data) values
  (tests.id('c8'), 'sneaky@vanq.test', '{"full_name":"Sneaky","role":"ADMIN"}');
select is((select role::text from public.profiles where user_id = tests.id('c8')), 'CUSTOMER',
  'role in sign-up metadata is ignored');

set local role authenticated;
select tests.claims(tests.id('c1'));
select is((select count(*) from public.profiles), 1::bigint, 'a customer reads only their own profile');
select throws_ok($$update public.profiles set role = 'ADMIN'$$, '42501', null,
  'a customer cannot change their role (column grants)');
select lives_ok($$update public.profiles set phone = '+60111111111' where user_id = auth.uid()$$,
  'a customer can update their phone');
select is((select count(*) from public.drivers), 0::bigint, 'a customer sees no drivers rows');

-- AI limit: consume_ai_quota is callable only by the service role (ai-proxy).
select throws_ok(format('select public.consume_ai_quota(%L)', tests.id('c1')), '42501', null,
  'an app user cannot call consume_ai_quota');
select throws_ok($$select * from public.ai_cache$$, '42501', null, 'an app user cannot read ai_cache');

reset role;
set local role service_role;
select public.consume_ai_quota(tests.id('c1')) from generate_series(1, 10);
select is(public.consume_ai_quota(tests.id('c1')), null::integer, 'TC-AI-06: request 11 is refused (no row returned)');
select is((select request_count from public.ai_usage where user_id = tests.id('c1')), 10::smallint,
  'TC-AI-06: request_count stops at 10');
select public.refund_ai_quota(tests.id('c1'));
select is((select request_count from public.ai_usage where user_id = tests.id('c1')), 9::smallint,
  'TC-AI-06: a failed call is refunded');

select * from finish();
rollback;
