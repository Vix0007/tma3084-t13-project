-- Run ONCE per environment in the Supabase SQL editor, AFTER creating the three staff accounts in
-- Dashboard -> Authentication -> Users -> Add user (tick "Auto Confirm User"). Replace the emails.
-- New accounts always start as CUSTOMER (handle_new_user); only this script/the dashboard can make staff.
update public.profiles set role = 'ADMIN'  where email = 'admin@example.com';
update public.profiles set role = 'DRIVER', full_name = 'Ahmad'  where email = 'driver.ahmad@example.com';
update public.profiles set role = 'DRIVER', full_name = 'Rahman' where email = 'driver.rahman@example.com';
insert into public.drivers (user_id, pay_rate_per_trip)
select user_id, 150.00 from public.profiles where role = 'DRIVER'
on conflict (user_id) do nothing;
select email, role from public.profiles where role <> 'CUSTOMER';
