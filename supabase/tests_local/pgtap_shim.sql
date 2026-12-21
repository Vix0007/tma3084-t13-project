-- LOCAL ONLY: the handful of pgTAP functions our tests use (plan, ok, is, isnt, throws_ok, lives_ok, finish),
-- with the same names and output format, for PGlite. Real runs use the pgTAP extension (supabase test db).
create or replace function public._tap_next() returns int language plpgsql as $$
declare n int := coalesce(nullif(current_setting('tap.n', true), ''), '0')::int + 1;
begin perform set_config('tap.n', n::text, true); return n; end $$;

create or replace function public._tap_fail() returns void language plpgsql as $$
begin perform set_config('tap.failed', (coalesce(nullif(current_setting('tap.failed', true), ''), '0')::int + 1)::text, true); end $$;

create or replace function public.plan(n int) returns text language plpgsql as $$
begin
  perform set_config('tap.n', '0', true);
  perform set_config('tap.failed', '0', true);
  perform set_config('tap.plan', n::text, true);
  return '1..' || n;
end $$;

create or replace function public.ok(cond boolean, descr text default '') returns text language plpgsql as $$
declare n int := public._tap_next();
begin
  if cond is true then return 'ok ' || n || ' - ' || coalesce(descr, ''); end if;
  perform public._tap_fail();
  return 'not ok ' || n || ' - ' || coalesce(descr, '');
end $$;

create or replace function public.is(have anyelement, want anyelement, descr text default '') returns text
language plpgsql as $$
declare r text := public.ok(have is not distinct from want, descr);
begin
  if r like 'not ok%' then r := r || E'\n#   have: ' || coalesce(have::text, 'NULL') || E'\n#   want: ' || coalesce(want::text, 'NULL'); end if;
  return r;
end $$;

create or replace function public.isnt(have anyelement, want anyelement, descr text default '') returns text
language plpgsql as $$ begin return public.ok(have is distinct from want, descr); end $$;

create or replace function public.throws_ok(sql text, errcode text, errmsg text, descr text) returns text
language plpgsql as $$
declare st text; msg text; r text;
begin
  begin
    execute sql;
  exception when others then
    get stacked diagnostics st = returned_sqlstate, msg = message_text;
    r := public.ok(st = errcode and (errmsg is null or msg = errmsg), descr);
    if r like 'not ok%' then r := r || E'\n#   caught: ' || st || ' ' || msg || E'\n#   wanted: ' || errcode; end if;
    return r;
  end;
  return public.ok(false, descr) || E'\n#   no exception raised; wanted ' || errcode;
end $$;

create or replace function public.throws_ok(sql text, errcode text) returns text
language plpgsql as $$ begin return public.throws_ok(sql, errcode, null, ''); end $$;

create or replace function public.lives_ok(sql text, descr text default '') returns text
language plpgsql as $$
declare msg text; st text;
begin
  begin
    execute sql;
  exception when others then
    get stacked diagnostics st = returned_sqlstate, msg = message_text;
    return public.ok(false, descr) || E'\n#   died: ' || st || ' ' || msg;
  end;
  return public.ok(true, descr);
end $$;

create or replace function public.finish() returns setof text language plpgsql as $$
declare planned int := nullif(current_setting('tap.plan', true), '')::int;
        ran int := coalesce(nullif(current_setting('tap.n', true), ''), '0')::int;
        failed int := coalesce(nullif(current_setting('tap.failed', true), ''), '0')::int;
begin
  if planned is not null and planned <> ran then
    return next '# Looks like you planned ' || planned || ' tests but ran ' || ran;
  end if;
  if failed > 0 then return next '# Looks like you failed ' || failed || ' test(s) of ' || ran; end if;
end $$;

grant execute on function public._tap_next(), public._tap_fail(), public.plan(int), public.ok(boolean, text),
  public.is(anyelement, anyelement, text), public.isnt(anyelement, anyelement, text),
  public.throws_ok(text, text, text, text), public.throws_ok(text, text), public.lives_ok(text, text),
  public.finish() to anon, authenticated, service_role;
