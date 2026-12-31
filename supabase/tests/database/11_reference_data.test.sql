-- Hand-written checks of the private reference tables (M1, reference data).
-- 10_reference_data_sync.test.sql (generated) checks the tables hold what the
-- JS files say. These checks are written by hand from docs/rules.md and the
-- official calendar, so a mistake shared by the JS and the generator still
-- shows up here (docs/architecture.md section 14).
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(35);

-- --- The private schema is closed to the browser -----------------------------

select ok(
  not has_schema_privilege('anon', 'private', 'usage')
  and not has_schema_privilege('authenticated', 'private', 'usage'),
  'signed-out and signed-in browser roles cannot use the private schema'
);

select is_empty(
  $$ select c.relname
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'private'
        and c.relkind in ('r', 'p', 'v', 'm', 'f')
        and (has_table_privilege('anon', c.oid, 'select, insert, update, delete, truncate, references, trigger')
             or has_table_privilege('authenticated', c.oid, 'select, insert, update, delete, truncate, references, trigger')
             or has_any_column_privilege('anon', c.oid, 'select, insert, update, references')
             or has_any_column_privilege('authenticated', c.oid, 'select, insert, update, references')) $$,
  'browser roles have no right on any table in private'
);

select ok(
  not has_schema_privilege('service_role', 'private', 'usage')
  and not has_schema_privilege('authenticator', 'private', 'usage'),
  'the API''s own roles (service_role, authenticator) cannot use the private schema either'
);

select is_empty(
  $$ select p.oid::regprocedure::text
       from pg_proc p
       join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'private'
        and (has_function_privilege('anon', p.oid, 'execute')
             or has_function_privilege('authenticated', p.oid, 'execute')) $$,
  'browser roles cannot run any function in private (each function migration must revoke it)'
);

-- Supabase's sign-in service enters private for one thing: the hook.
select results_eq(
  $$ select p.proname::text collate "default"
       from pg_proc p
       join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'private' and has_function_privilege('supabase_auth_admin', p.oid, 'execute') $$,
  $$ values ('before_user_created') $$,
  'Supabase''s sign-in service can run the hook in private, and nothing else'
);
select is_empty(
  $$ select c.relname
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname in ('private', 'public')
        and c.relkind in ('r', 'p', 'v', 'm', 'f')
        and (has_table_privilege('supabase_auth_admin', c.oid, 'select, insert, update, delete, truncate, references, trigger')
             or has_any_column_privilege('supabase_auth_admin', c.oid, 'select, insert, update, references')) $$,
  'and it has no right on any of the app''s tables'
);

select is_empty(
  $$ select c.relname
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'private'
        and c.relkind = 'S'
        and (has_sequence_privilege('anon', c.oid, 'usage, select, update')
             or has_sequence_privilege('authenticated', c.oid, 'usage, select, update')) $$,
  'browser roles cannot use any sequence in private'
);

-- No default privilege hands new objects in private to the browser roles.
select is_empty(
  $$ select d.defaclobjtype, a.grantee, a.privilege_type
       from pg_default_acl d
       join pg_namespace n on n.oid = d.defaclnamespace
       cross join lateral aclexplode(d.defaclacl) a
      where n.nspname = 'private'
        and (a.grantee = 0
             or a.grantee in (select oid from pg_roles where rolname in ('anon', 'authenticated', 'service_role', 'authenticator'))) $$,
  'default privileges in private give nothing to public or the API roles'
);

select is_empty(
  $$ select c.relname
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'private'
        and c.relkind in ('r', 'p')
        and not c.relrowsecurity $$,
  'every table in private has row-level security enabled (a second lock)'
);

-- --- Bell grid (rule 4): 7:45-15:00, lunch 11:55-12:25 never bookable --------

-- The bells, written out by hand from the official timetable (Pronote).
create temporary table bells (at time) on commit drop;
insert into bells values
  ('07:45'), ('08:40'), ('09:35'), ('10:05'), ('11:00'), ('11:55'),
  ('12:25'), ('12:50'), ('13:35'), ('14:30'), ('15:00');

select is(
  (select array_agg(distinct slot_minutes order by slot_minutes) from private.slot_starts),
  array[15, 20, 25, 30, 45]::smallint[],
  'every slot length she can pick has start times'
);

select is_empty(
  $$ select slot_minutes, start_time from private.slot_starts
      where start_time = '11:55' $$,
  'no slot starts at 11:55, for any length'
);

select is_empty(
  $$ select slot_minutes, start_time from private.slot_starts
      where start_time < '12:25'
        and start_time + slot_minutes * interval '1 minute' > '11:55' $$,
  'no slot overlaps lunch (11:55-12:25), for any length'
);

select is_empty(
  $$ select s.slot_minutes, s.start_time, b.at
       from private.slot_starts s
       join bells b on b.at > s.start_time
                   and b.at < s.start_time + s.slot_minutes * interval '1 minute' $$,
  'no slot crosses a bell, for any length'
);

select is_empty(
  $$ select slot_minutes, start_time from private.slot_starts
      where start_time < '07:45'
         or start_time + slot_minutes * interval '1 minute' > '15:00' $$,
  'every slot is between 7:45 and 15:00'
);

select is_empty(
  $$ select slot_minutes, start_time from private.slot_starts
      where period_start not in (select at from bells)
         or period_end not in (select at from bells) $$,
  'every bell period starts and ends on a bell'
);

-- The default length, worked out by hand: each period holds as many 25-min
-- slots as fit; leftover time before the next bell is not a slot.
select results_eq(
  $$ select start_time from private.slot_starts where slot_minutes = 25 order by start_time $$,
  $$ values (time '07:45'), ('08:10'), ('08:40'), ('09:05'), ('09:35'), ('10:05'), ('10:30'),
            ('11:00'), ('11:25'), ('12:25'), ('12:50'), ('13:35'), ('14:00'), ('14:30') $$,
  'the 25-minute grid is the 14 start times worked out by hand'
);

select is(
  (select period_start || '-' || period_end from private.slot_starts
    where slot_minutes = 25 and start_time = '08:10'),
  '07:45:00-08:40:00',
  '08:10 belongs to the 07:45-08:40 period (two slots in a row between the same bells)'
);

-- 45 minutes: one slot in each period of at least 45 minutes.
select results_eq(
  $$ select start_time from private.slot_starts where slot_minutes = 45 order by start_time $$,
  $$ values (time '07:45'), ('08:40'), ('10:05'), ('11:00'), ('12:50'), ('13:35') $$,
  'the 45-minute grid is the 6 start times worked out by hand'
);

-- --- Official calendar 2026-2027 (checked by hand against the school's) ------

select is(
  (select first_day || ' ' || last_day || ' ' || toussaint_end
     from private.school_years where name = '2026-2027'),
  '2026-09-14 2027-06-30 2026-11-01',
  '2026-2027: first day, last day and end of the Toussaint break'
);

select is(
  (select count(*)::int from private.days_off
    where source = 'calendar' and day between '2026-12-19' and '2027-01-03'
      and label = 'Vacances de Noël'),
  16,
  'the Christmas break is 16 days, 19 Dec to 3 Jan, one row per date'
);

select is(
  (select label from private.days_off where day = '2026-11-22'),
  'Fête de l’Indépendance',
  '22 Nov: Fête de l’Indépendance (accents and apostrophe kept)'
);

select ok(
  not exists (select 1 from private.days_off where day in ('2026-12-18', '2027-01-04', '2027-01-05')),
  'the last day before Christmas and the first two days back are school days'
);

select is(
  (select count(*)::int from private.days_off where source = 'calendar'),
  66,
  '66 calendar days off in 2026-2027'
);

-- --- The tables refuse bad rows -----------------------------------------------

select throws_ok(
  $$ insert into private.slot_starts values (25, '08:30', '07:45', '08:40') $$,
  '23514', null,
  'a slot that runs past its bell is refused'
);

select throws_ok(
  $$ insert into private.slot_starts values (15, '11:55', '11:55', '12:25') $$,
  '23514', null,
  'a slot at lunch is refused, even inside a made-up period'
);

select throws_ok(
  $$ insert into private.slot_starts values (10, '07:45', '07:45', '08:40') $$,
  '23514', null,
  'a slot length she cannot pick is refused'
);

select throws_ok(
  $$ insert into private.slot_starts values (15, '07:30', '07:30', '07:45') $$,
  '23514', null,
  'a period before 7:45 is refused'
);

select throws_ok(
  $$ insert into private.days_off (day, label, source) values ('2027-01-12', 'X', 'other') $$,
  '23514', null,
  'a day off must come from the calendar or a closure'
);

select throws_ok(
  $$ insert into private.days_off (day, label, source) values ('2027-01-12', 'X', 'calendar') $$,
  '23514', null,
  'a calendar day off must name its school year'
);

select throws_ok(
  $$ insert into private.days_off (day, label, source, school_year)
     values ('2027-01-12', 'Fermeture', 'closure', '2026-2027') $$,
  '23514', null,
  'a closure names no school year (so an old year can always be removed)'
);

select throws_ok(
  $$ insert into private.days_off (day, label, source) values ('2027-01-12', '  ', 'closure') $$,
  '23514', null,
  'a day off needs a label'
);

select throws_ok(
  $$ insert into private.days_off (day, label, source) values ('2026-11-22', 'Fermeture', 'closure') $$,
  '23505', null,
  'one row per date: a second row for a day already off is refused'
);

select throws_ok(
  $$ insert into private.topics values ('cm2', 1, 'autre', 'Autre') $$,
  '23514', null,
  'a level the app does not know is refused'
);

select throws_ok(
  $$ insert into private.school_years values ('2027-2028', '2027-09-13', '2028-06-30', '2027-09-01') $$,
  '23514', null,
  'a Toussaint break that ends before the year starts is refused'
);

select throws_ok(
  $$ delete from private.school_years where name = '2026-2027' $$,
  '23503', null,
  'a school year cannot be removed while its days off are loaded'
);

select * from finish();
rollback;
