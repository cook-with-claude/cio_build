-- Setup checks for the local and CI database (M1, first step).
-- These run before any table exists. They stay useful afterwards:
-- check 3 becomes a guard on every table we add in `public`.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(4);

-- 1. Same Postgres major version as the one set in supabase/config.jsonc
--    (db.major_version). A different version can hide behaviour changes.
select is(
  current_setting('server_version_num')::int / 10000,
  17,
  'the database runs Postgres 17, as set in config.jsonc'
);

-- 2. Every booking rule is computed in Beirut time
--    (clock_timestamp() at time zone 'Asia/Beirut', architecture section 7).
select ok(
  exists (select 1 from pg_timezone_names where name = 'Asia/Beirut'),
  'the database knows the Asia/Beirut time zone'
);

-- 3. Guard: every table reachable through the API (schema public) has
--    row-level security switched on. None exist yet; this fails as soon as
--    a migration adds a table in public and forgets to enable it.
select is_empty(
  $$ select c.relname
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public'
        and c.relkind in ('r', 'p')
        and not c.relrowsecurity $$,
  'every table in public has row-level security enabled'
);

-- 4. Guard: nobody signed out (role anon) can read any table in public
--    directly. Reads go through functions and row-level security only.
select is_empty(
  $$ select c.relname
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public'
        and c.relkind in ('r', 'p', 'v', 'm')
        and has_table_privilege('anon', c.oid, 'select') $$,
  'the anon role cannot select from any table or view in public'
);

select * from finish();
rollback;
