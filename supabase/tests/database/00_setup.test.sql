-- Setup checks for the local and CI database (M1, first step).
-- Checks 1-2 describe the database itself. Checks 3-8 are guards on `public`
-- (the schema the browser can reach): they fail as soon as a migration adds a
-- table, view or function there without the locks of docs/architecture.md
-- section 6. The `private` schema has its own checks in 11_reference_data.
-- Supabase gives browser roles access to every new object in `public` by
-- default, so each migration must revoke it explicitly; these guards catch
-- one that forgets.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(8);

-- 1. Same Postgres major version as the one set in supabase/config.jsonc
--    (db.major_version). A different version can hide behaviour changes.
select is(
  current_setting('server_version_num')::int / 10000,
  17,
  'the database runs Postgres 17, as set in config.jsonc'
);

-- 2. Every booking rule is computed in Beirut time
--    (clock_timestamp() at time zone 'Asia/Beirut', architecture 7.1).
select ok(
  exists (select 1 from pg_timezone_names where name = 'Asia/Beirut'),
  'the database knows the Asia/Beirut time zone'
);

-- 3. Every table in public has row-level security switched on.
select is_empty(
  $$ select c.relname
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public'
        and c.relkind in ('r', 'p')
        and not c.relrowsecurity $$,
  'every table in public has row-level security enabled'
);

-- 4. A view runs with its owner's rights unless security_invoker is set, and
--    then skips row-level security: one student could read others' rows.
select is_empty(
  $$ select c.relname
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public'
        and c.relkind = 'v'
        and not coalesce('security_invoker=true' = any (c.reloptions)
                         or 'security_invoker=on' = any (c.reloptions), false) $$,
  'every view in public runs with the caller''s rights (security_invoker)'
);

-- 5. Materialized views and foreign tables can't carry row-level security:
--    none in public.
select is_empty(
  $$ select c.relname
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public'
        and c.relkind in ('m', 'f') $$,
  'no materialized view or foreign table in public'
);

-- 6. Signed-out visitors (role anon) get nothing: no right of any kind on any
--    table or view in public, including a right on a single column.
select is_empty(
  $$ select c.relname
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public'
        and c.relkind in ('r', 'p', 'v', 'm', 'f')
        and (has_table_privilege('anon', c.oid,
               'select, insert, update, delete, truncate, references, trigger')
             or has_any_column_privilege('anon', c.oid,
               'select, insert, update, references')) $$,
  'the anon role has no right on any table or view in public'
);

-- 7. Signed-in users never write a table directly: every change goes through
--    a function that checks the rules (architecture section 6, "Writes").
select is_empty(
  $$ select c.relname
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public'
        and c.relkind in ('r', 'p', 'v', 'm', 'f')
        and (has_table_privilege('authenticated', c.oid,
               'insert, update, delete, truncate')
             or has_any_column_privilege('authenticated', c.oid,
               'insert, update')) $$,
  'the authenticated role cannot write any table or view in public directly'
);

-- 8. Signed-out visitors can't run any function in public (functions are
--    revoked from public and anon). Functions installed by an extension are
--    left out: they aren't ours.
select is_empty(
  $$ select p.oid::regprocedure::text
       from pg_proc p
       join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public'
        and has_function_privilege('anon', p.oid, 'execute')
        and not exists (select 1 from pg_depend d
                         where d.classid = 'pg_proc'::regclass
                           and d.objid = p.oid
                           and d.deptype = 'e') $$,
  'the anon role cannot run any function in public'
);

select * from finish();
rollback;
