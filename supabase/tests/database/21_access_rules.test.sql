-- Who can read and change what, straight against the tables (M1, Codex
-- checkpoint #2; docs/architecture.md section 6).
-- Signed-in users may read their own profile, their own timetable and the
-- settings; nothing else, and they write nothing directly (every change will go
-- through a server function). Signed-out visitors get nothing. The counselor
-- reads through her own functions only (42_counselor).
-- Fake data only (rule 6).
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(29);

-- --- Fake data, written as the owner ----------------------------------------------

-- (Written past sign-in, whose triggers are switched off for this statement
-- only: 50_sign_in tests them.)
set local session_replication_role = replica;
insert into auth.users (id, email) values
  ('00000000-0000-4000-8000-00000000000a', 'eleve.test1@example.test'),
  ('00000000-0000-4000-8000-00000000000b', 'eleve.test2@example.test'),
  ('00000000-0000-4000-8000-00000000000c', 'sans.profil@example.test');
set local session_replication_role = origin;

insert into public.profiles (id, email, full_name, class_name, level, class_year) values
  ('00000000-0000-4000-8000-00000000000a', 'eleve.test1@example.test', 'Élève Test 1', 'Terminale B', 'terminale', '2026-2027'),
  ('00000000-0000-4000-8000-00000000000b', 'eleve.test2@example.test', 'Élève Test 2', 'Terminale C', 'terminale', '2026-2027');

insert into public.slots (id, date, start_time, end_time, kind) values
  ('a0000000-0000-4000-8000-000000000001', '2027-01-11', '08:40', '09:05', 'open'),
  ('a0000000-0000-4000-8000-000000000002', '2027-01-11', '09:05', '09:30', 'open'),
  ('a0000000-0000-4000-8000-000000000003', '2027-01-11', '10:05', '10:30', 'open'),
  ('a0000000-0000-4000-8000-000000000004', '2027-01-11', '10:30', '10:55', 'protected');

insert into public.bookings (id, source, student_id, slot_id, date, start_time, end_time, topic, status, in_person_name, request_id) values
  ('b0000000-0000-4000-8000-00000000000a', 'online', '00000000-0000-4000-8000-00000000000a',
   'a0000000-0000-4000-8000-000000000001', '2027-01-11', '08:40', '09:05', 'parcoursup', 'confirmed', null, gen_random_uuid()),
  ('b0000000-0000-4000-8000-00000000000b', 'online', '00000000-0000-4000-8000-00000000000b',
   'a0000000-0000-4000-8000-000000000002', '2027-01-11', '09:05', '09:30', 'ucas', 'pending', null, gen_random_uuid()),
  ('b0000000-0000-4000-8000-0000000000ff', 'in_person', null,
   'a0000000-0000-4000-8000-000000000003', '2027-01-11', '10:05', '10:30', null, 'confirmed', 'Élève Test 9', gen_random_uuid());
insert into public.slot_holds (slot_id, booking_id, position) values
  ('a0000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-00000000000a', 1),
  ('a0000000-0000-4000-8000-000000000002', 'b0000000-0000-4000-8000-00000000000b', 1),
  ('a0000000-0000-4000-8000-000000000003', 'b0000000-0000-4000-8000-0000000000ff', 1);

-- Each a full grid in the stored shape (private.is_timetable_grid).
insert into public.timetables (student_id, school_year, weeks)
select s.id, '2026-2027', jsonb_build_object('Q1', w, 'Q2', w)
  from (values ('00000000-0000-4000-8000-00000000000a'::uuid), ('00000000-0000-4000-8000-00000000000b'::uuid)) s (id),
       (select jsonb_object_agg(wd::text, p) w
          from generate_series(1, 5) wd,
               (select jsonb_object_agg(t, false) p
                  from unnest(array['07:45', '08:40', '10:05', '11:00', '11:55', '12:50', '13:35', '14:30']) t) x) y;

insert into private.counselors (email) values ('conseillere.test@example.test');

-- Run the commit-time hold check now, so the fixture above is proven valid.
set constraints all immediate;

-- --- The full list of browser rights in public ---------------------------------------
-- Any right not in this list (a forgotten revoke, a grant by mistake, a column
-- right) fails here. service_role is included: server work uses a direct
-- database connection (architecture 6), so the API's service key reads nothing.

select results_eq(
  $$ select c.relname::text collate "default", r.rolname::text collate "default", p.priv::text collate "default"
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      cross join (values ('anon'), ('authenticated'), ('service_role')) r (rolname)
      cross join (values ('SELECT'), ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE'), ('REFERENCES'), ('TRIGGER'),
                      ('MAINTAIN')) p (priv)  -- MAINTAIN: new in Postgres 17 (VACUUM, ANALYZE, REFRESH...)
      where n.nspname = 'public'
        and c.relkind in ('r', 'p', 'v', 'm', 'f')
        and (has_table_privilege(r.rolname, c.oid, p.priv)
             or (p.priv in ('SELECT', 'INSERT', 'UPDATE', 'REFERENCES')
                 and has_any_column_privilege(r.rolname, c.oid, p.priv)))
      order by 1, 2, 3 $$,
  $$ values ('profiles', 'authenticated', 'SELECT'),
            ('settings', 'authenticated', 'SELECT'),
            ('timetables', 'authenticated', 'SELECT') $$,
  'browser rights in public: signed-in users read profiles, settings and timetables (rows filtered below), nothing else'
);

select results_eq(
  $$ select tablename::text collate "default", policyname::text collate "default", cmd::text collate "default", roles::text collate "default"
       from pg_policies
      where schemaname in ('public', 'private')
      order by 1, 2 $$,
  $$ values ('bookings', 'bookings_select_own', 'SELECT', '{authenticated}'),
            ('profiles', 'profiles_select_own', 'SELECT', '{authenticated}'),
            ('settings', 'settings_select_with_profile', 'SELECT', '{authenticated}'),
            ('timetables', 'timetables_select_own', 'SELECT', '{authenticated}') $$,
  'row-level security policies: only these four, all read-only, all for signed-in users'
);

select results_eq(
  $$ select p.oid::regprocedure::text collate "default",
            has_function_privilege('anon', p.oid, 'execute'),
            has_function_privilege('authenticated', p.oid, 'execute'),
            has_function_privilege('service_role', p.oid, 'execute')
       from pg_proc p
       join pg_namespace n on n.oid = p.pronamespace
      where n.nspname in ('public', 'private')
        and (has_function_privilege('anon', p.oid, 'execute')
             or has_function_privilege('authenticated', p.oid, 'execute')
             or has_function_privilege('service_role', p.oid, 'execute'))
        and not exists (select 1 from pg_depend d
                         where d.classid = 'pg_proc'::regclass and d.objid = p.oid and d.deptype = 'e')
      order by 1 $$,
  $$ values ('add_in_person_booking(date,time without time zone,text,text,uuid)', false, true, false),
            ('answer_request(uuid,text)', false, true, false),
            ('book_slot(uuid,text,text,text,text,uuid)', false, true, false),
            ('cancel_booking(uuid,boolean)', false, true, false),
            ('cancel_day(date,uuid)', false, true, false),
            ('cancel_my_booking(uuid,text)', false, true, false),
            ('choose_my_class(text)', false, true, false),
            ('close_day(date,uuid)', false, true, false),
            ('copy_previous_week(date,uuid)', false, true, false),
            ('counselor_bookings(date)', false, true, false),
            ('counselor_slots(date)', false, true, false),
            ('delete_my_timetable(uuid)', false, true, false),
            ('list_bookable_slots()', false, true, false),
            ('list_classes()', false, true, false),
            ('list_days_off(date,date)', false, true, false),
            ('my_bookings()', false, true, false),
            ('my_role()', false, true, false),
            ('open_day(date,uuid)', false, true, false),
            ('save_my_timetable(jsonb,uuid)', false, true, false),
            ('set_cell(date,time without time zone,text,uuid)', false, true, false),
            ('undo_copy(uuid)', false, true, false),
            ('update_settings(uuid,integer,time without time zone,boolean)', false, true, false) $$,
  'only signed-in users can run a function, and only these (each checks the caller)'
);

select ok(
  (select bool_and(c.relrowsecurity)
     from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname in ('profiles', 'settings', 'slots', 'bookings', 'slot_holds', 'timetables')),
  'row-level security is on for every main table'
);

-- --- Student A, signed in ---------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "00000000-0000-4000-8000-00000000000a", "role": "authenticated"}', true);

select results_eq($$ select id from public.profiles $$,
  $$ values ('00000000-0000-4000-8000-00000000000a'::uuid) $$,
  'student A reads only their own profile');
select results_eq($$ select student_id from public.timetables $$,
  $$ values ('00000000-0000-4000-8000-00000000000a'::uuid) $$,
  'student A reads only their own timetable');
select results_eq($$ select count(*)::int from public.settings $$, $$ values (1) $$,
  'student A reads the settings');
select throws_ok($$ select * from public.bookings $$, '42501', null,
  'student A can''t read the bookings table directly (only through my_bookings())');
select throws_ok($$ select * from public.slots $$, '42501', null,
  'student A can''t read the slots table (only « Disponible » slots, through list_bookable_slots())');
select throws_ok($$ select * from public.slot_holds $$, '42501', null,
  'student A can''t read which slots are held');
select throws_ok($$
  insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, request_id)
  values ('00000000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-000000000004',
          '2027-01-11', '10:30', '10:55', 'parcoursup', 'confirmed', gen_random_uuid()) $$,
  '42501', null, 'student A can''t write a booking directly');
select throws_ok($$ update public.profiles set level = 'terminale' $$, '42501', null,
  'student A can''t change their own class or level');
select throws_ok($$ delete from public.profiles $$, '42501', null,
  'student A can''t delete profiles');
select throws_ok($$ update public.settings set approval_mode = false $$, '42501', null,
  'student A can''t change her settings');
select throws_ok($$
  insert into public.timetables (student_id, school_year, weeks)
  values ('00000000-0000-4000-8000-00000000000b', '2026-2027', '{}') $$,
  '42501', null, 'student A can''t write a timetable directly');
select throws_ok($$ update public.slots set kind = 'open' $$, '42501', null,
  'student A can''t open or close slots');
select throws_ok($$ select * from private.counselors $$, '42501', null,
  'student A can''t read the counselor accounts');
select throws_ok($$ select private.is_school_day('2027-01-11') $$, '42501', null,
  'student A can''t run private functions');

reset role;

-- --- Second lock on bookings: the policy alone --------------------------------------
-- If a read right on bookings were ever granted by mistake, the policy still
-- shows a student only their own rows (never B's, never an in-person meeting).

grant select on public.bookings to authenticated;
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "00000000-0000-4000-8000-00000000000a", "role": "authenticated"}', true);
select results_eq($$ select id from public.bookings order by id $$,
  $$ values ('b0000000-0000-4000-8000-00000000000a'::uuid) $$,
  'with a read right granted by mistake, student A still sees only their own booking');
select set_config('request.jwt.claims',
  '{"sub": "00000000-0000-4000-8000-00000000000b", "role": "authenticated"}', true);
select results_eq($$ select id from public.bookings order by id $$,
  $$ values ('b0000000-0000-4000-8000-00000000000b'::uuid) $$,
  'with a read right granted by mistake, student B still sees only their own booking');
reset role;
revoke select on public.bookings from authenticated;

-- --- Student B, signed in -----------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "00000000-0000-4000-8000-00000000000b", "role": "authenticated"}', true);
select results_eq($$ select id from public.profiles $$,
  $$ values ('00000000-0000-4000-8000-00000000000b'::uuid) $$,
  'student B reads only their own profile');
select results_eq($$ select student_id from public.timetables $$,
  $$ values ('00000000-0000-4000-8000-00000000000b'::uuid) $$,
  'student B reads only their own timetable');

-- --- Signed in, but no profile (lock 3 of architecture 4.1) ------------------------

select set_config('request.jwt.claims',
  '{"sub": "00000000-0000-4000-8000-00000000000c", "role": "authenticated"}', true);
select is_empty($$ select 1 from public.profiles $$,
  'an account with no profile reads no profile');
select is_empty($$ select 1 from public.settings $$,
  'an account with no profile reads no settings');
select is_empty($$ select 1 from public.timetables $$,
  'an account with no profile reads no timetable');

-- --- Signed in with no user id at all (a broken or forged token) -------------------

select set_config('request.jwt.claims', '{"role": "authenticated"}', true);
select is_empty($$ select 1 from public.profiles union all select 1 from public.settings
                   union all select 1 from public.timetables $$,
  'a token with no user id reads nothing');
reset role;

-- --- Signed out ---------------------------------------------------------------------

set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);
select throws_ok($$ select * from public.profiles $$, '42501', null,
  'signed out: no profiles');
select throws_ok($$ select * from public.settings $$, '42501', null,
  'signed out: no settings');
select throws_ok($$ select * from public.timetables $$, '42501', null,
  'signed out: no timetables');
reset role;

select * from finish();
rollback;
