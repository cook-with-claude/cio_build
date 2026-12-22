-- The main tables and what they refuse on their own (M1, Codex checkpoint #2;
-- docs/architecture.md sections 5 and 7.2).
-- Every row here goes straight into the tables as the owner, past any function:
-- this is what a buggy server function would hit. The browser can't write any
-- table at all (21_access_rules).
-- Fake data only (rule 6). Dates come from the official 2026-2027 calendar:
-- Mon 2027-01-11 and Mon 2027-01-18 are school days; Sat 2027-01-09 is a
-- weekend; Wed 2027-01-06 is a holiday (Noël arménien); Mon 2027-07-05 is
-- after the last school day.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(151);

-- The commit-time hold check runs at the end of each statement in this file,
-- so each test shows its own result (a booking and its hold go in together,
-- in one statement).
set constraints all immediate;

-- The same few fake students hold many bookings here, one shape at a time, so
-- the « one upcoming booking » trigger (book_slot step) is switched off for
-- this file only (rolled back with it); 40_book_slot tests that trigger.
alter table public.bookings disable trigger bookings_one_upcoming;

-- A full timetable grid in the stored shape (is_timetable_grid): both week
-- types, Monday to Friday, the 8 periods of PERIODS in src/lib/timetable.js.
create function pg_temp.grid() returns jsonb language sql as $f$
  select jsonb_build_object('Q1', w, 'Q2', w)
    from (select jsonb_object_agg(wd::text, p) w
            from generate_series(1, 5) wd,
                 (select jsonb_object_agg(t, false) p
                    from unnest(array['07:45', '08:40', '10:05', '11:00', '11:55', '12:50', '13:35', '14:30']) t) x) y
$f$;

-- Fake accounts.
-- (Written past sign-in, whose triggers are switched off for this statement
-- only: 50_sign_in tests them.)
set local session_replication_role = replica;
insert into auth.users (id, email) values
  ('00000000-0000-4000-8000-00000000000a', 'eleve.test1@example.test'),
  ('00000000-0000-4000-8000-00000000000b', 'eleve.test2@example.test'),
  ('00000000-0000-4000-8000-00000000000c', 'eleve.test3@example.test'),
  ('00000000-0000-4000-8000-00000000000d', 'conseillere.test@example.test'),
  ('00000000-0000-4000-8000-00000000000e', 'autre.test@example.test'),
  ('00000000-0000-4000-8000-00000000000f', 'conseillere.test@autre-ecole.test');
set local session_replication_role = origin;

-- --- Settings: exactly one row, only her allowed values ------------------------

select ok(
  (select count(*) = 1
          and bool_and(slot_minutes = 25 and cutoff_time = time '13:35'
                       and approval_mode and booking_horizon_weeks = 2)
     from public.settings),
  'settings: one row, with 25 min, 13:35 and approval mode on by default'
);
select throws_ok($$ insert into public.settings default values $$, '23505', null,
  'settings: a second row is refused');
select throws_ok($$ insert into public.settings (id) values (false) $$, '23514', null,
  'settings: a row with another id is refused');
select throws_ok($$ update public.settings set cutoff_time = '13:30' $$, '23514', null,
  'settings: a cutoff hour she can''t pick (13:30) is refused');
select lives_ok($$ update public.settings set cutoff_time = '15:00' $$,
  'settings: 15:00 is one of her cutoff hours');
select lives_ok($$ update public.settings set cutoff_time = '13:35' $$,
  'settings: 13:35 is one of her cutoff hours');
select throws_ok($$ update public.settings set booking_horizon_weeks = 3 $$, '23514', null,
  'settings: the horizon stays 2 weeks (a decided rule, not a setting)');
select throws_ok($$ update public.settings set slot_minutes = 35 $$, '23514', null,
  'settings: a slot length she can''t pick (35) is refused');

-- --- Profiles --------------------------------------------------------------------

select lives_ok($$
  insert into public.profiles (id, email, full_name, class_name, level, class_year) values
    ('00000000-0000-4000-8000-00000000000a', 'eleve.test1@example.test', 'Élève Test 1', 'Terminale B', 'terminale', '2026-2027'),
    ('00000000-0000-4000-8000-00000000000b', 'eleve.test2@example.test', 'Élève Test 2', 'Première A', 'premiere', '2026-2027'),
    ('00000000-0000-4000-8000-00000000000c', 'eleve.test3@example.test', 'Élève Test 3', null, null, null)
$$, 'profiles: students with a class, and one whose class is not known yet');
select ok(
  exists (select 1 from pg_locks l
           where l.pid = pg_backend_pid() and l.locktype = 'advisory' and l.objsubid = 2
             and l.classid = 2
             and l.objid::bigint = (hashtext('00000000-0000-4000-8000-00000000000a')::bigint + 4294967296) % 4294967296),
  'profiles: giving an account a class takes that account''s lock (so it can''t be linked as a counselor at the same time)');
select throws_ok($$
  insert into public.profiles (id, email, full_name)
  values ('00000000-0000-4000-8000-00000000000e', 'Autre.Test@example.test', 'Autre Test') $$,
  '23514', null, 'profiles: an address with capitals is refused (counselor matching is exact, lowercase)');
select throws_ok($$
  update public.profiles set class_name = 'Seconde C' where id = '00000000-0000-4000-8000-00000000000c' $$,
  '23514', null, 'profiles: a class without its level and school year is refused');
select throws_ok($$
  update public.profiles set full_name = E'Élève\nTest' where id = '00000000-0000-4000-8000-00000000000c' $$,
  '23514', null, 'profiles: a name with a line break is refused');
select throws_ok($$
  update public.profiles set full_name = repeat('a', 201) where id = '00000000-0000-4000-8000-00000000000c' $$,
  '23514', null, 'profiles: a name over 200 characters is refused');
select throws_ok($$
  update public.profiles set level = 'cinquieme', class_name = 'X', class_year = '2026-2027'
   where id = '00000000-0000-4000-8000-00000000000c' $$,
  '23514', null, 'profiles: an unknown level is refused');

-- --- Slots: bell grid, school days, one length per week, never two at once ---------

select lives_ok($$
  insert into public.slots (id, date, start_time, end_time, kind) values
    ('a0000000-0000-4000-8000-000000000001', '2027-01-11', '08:40', '09:05', 'open'),
    ('a0000000-0000-4000-8000-000000000002', '2027-01-11', '09:05', '09:30', 'open'),
    ('a0000000-0000-4000-8000-000000000003', '2027-01-11', '10:05', '10:30', 'open'),
    ('a0000000-0000-4000-8000-000000000004', '2027-01-11', '10:30', '10:55', 'protected'),
    ('a0000000-0000-4000-8000-000000000006', '2027-01-11', '13:35', '14:00', 'open'),
    ('a0000000-0000-4000-8000-000000000007', '2027-01-11', '14:00', '14:25', 'open'),
    ('a0000000-0000-4000-8000-000000000008', '2027-01-11', '12:25', '12:50', 'open'),
    ('a0000000-0000-4000-8000-000000000009', '2027-01-11', '12:50', '13:15', 'open')
$$, 'slots: 25-minute slots on the bell grid of a school day are accepted');
select ok(
  exists (select 1 from pg_locks l
           where l.pid = pg_backend_pid() and l.locktype = 'advisory' and l.objsubid = 2
             and l.classid = 1 and l.objid::bigint = date '2027-01-11' - date '2000-01-03'),
  'slots: creating a slot takes its week''s lock (so two transactions can''t pick two lengths)');
select throws_ok($$
  insert into public.slots (date, start_time, end_time, kind) values ('2027-01-11', '08:40', '09:05', 'open') $$,
  '23P01', null, 'slots: a second slot at the same time is refused (never two at once)');
select throws_ok($$
  insert into public.slots (date, start_time, end_time, kind) values ('2027-01-11', '11:55', '12:20', 'open') $$,
  'P0001', 'bad_slot_time', 'slots: 11:55 (lunch) is refused');
select throws_ok($$
  insert into public.slots (date, start_time, end_time, kind) values ('2027-01-11', '12:00', '12:25', 'open') $$,
  'P0001', 'bad_slot_time', 'slots: a slot inside lunch is refused');
select throws_ok($$
  insert into public.slots (date, start_time, end_time, kind) values ('2027-01-11', '09:20', '09:45', 'open') $$,
  'P0001', 'bad_slot_time', 'slots: a slot crossing the 9:35 bell is refused');
select throws_ok($$
  insert into public.slots (date, start_time, end_time, kind) values ('2027-01-11', '14:30', '15:00', 'open') $$,
  'P0001', 'bad_slot_time', 'slots: a 30-minute slot in a week of 25-minute slots is refused (a week keeps its length)');
select lives_ok($$
  insert into public.slots (date, start_time, end_time, kind) values ('2027-01-18', '14:30', '15:00', 'open') $$,
  'slots: a 30-minute slot in another week is accepted');
select throws_ok($$
  insert into public.slots (date, start_time, end_time, kind) values ('2027-01-18', '14:35', '15:05', 'open') $$,
  'P0001', 'bad_slot_time', 'slots: a slot ending after 15:00 is refused');
select throws_ok($$
  insert into public.slots (date, start_time, end_time, kind) values ('2027-01-09', '08:40', '09:05', 'open') $$,
  'P0001', 'not_school_day', 'slots: a Saturday is refused');
select throws_ok($$
  insert into public.slots (date, start_time, end_time, kind) values ('2027-01-06', '08:40', '09:05', 'open') $$,
  'P0001', 'not_school_day', 'slots: a holiday is refused');
select throws_ok($$
  insert into public.slots (date, start_time, end_time, kind) values ('2027-07-05', '08:40', '09:05', 'open') $$,
  'P0001', 'not_school_day', 'slots: a weekday after the last school day is refused');
select throws_ok($$
  update public.slots set start_time = '09:05', end_time = '09:30'
   where id = 'a0000000-0000-4000-8000-000000000003' $$,
  'P0001', 'bad_slot_time', 'slots: a slot''s day and time never change (she closes it and opens another)');
select throws_ok($$
  insert into public.slots (date, start_time, end_time, kind) values ('2027-01-12', '08:40', '09:05', 'free') $$,
  '23514', null, 'slots: a kind other than open or protected is refused');

-- --- Bookings: one appointment per slot (slot_holds) --------------------------------

select lives_ok($$
  with b as (
    insert into public.bookings (id, student_id, slot_id, date, start_time, end_time, topic, status, request_id)
    values ('b0000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-00000000000a',
            'a0000000-0000-4000-8000-000000000001', '2027-01-11', '08:40', '09:05', 'parcoursup', 'confirmed',
            'c0000000-0000-4000-8000-000000000001')
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$$, 'bookings: a confirmed booking holding its slot is accepted');
select throws_ok($$
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, request_id)
    values ('00000000-0000-4000-8000-00000000000b', 'a0000000-0000-4000-8000-000000000001',
            '2027-01-11', '08:40', '09:05', 'sat', 'pending', gen_random_uuid())
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$$, '23505', null, 'bookings: a second appointment on a held slot is refused');
select throws_ok($$
  insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, request_id)
  values ('00000000-0000-4000-8000-00000000000b', 'a0000000-0000-4000-8000-000000000003',
          '2027-01-11', '10:05', '10:30', 'sat', 'pending', gen_random_uuid())
$$, 'P0001', 'booking_holds_invalid', 'bookings: an active booking that holds no slot is refused');
select throws_ok($$
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, request_id)
    values ('00000000-0000-4000-8000-00000000000b', 'a0000000-0000-4000-8000-000000000003',
            '2027-01-11', '10:05', '10:55', 'sat', 'pending', gen_random_uuid())
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$$, 'P0001', 'booking_holds_invalid', 'bookings: a booking whose time differs from its slot''s is refused');
select throws_ok($$
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, request_id)
    values ('00000000-0000-4000-8000-00000000000b', 'a0000000-0000-4000-8000-000000000004',
            '2027-01-11', '10:30', '10:55', 'sat', 'pending', gen_random_uuid())
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$$, 'P0001', 'booking_holds_invalid', 'bookings: a booking on protected time is refused');
select throws_ok($$
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, request_id)
    values ('00000000-0000-4000-8000-00000000000b', 'a0000000-0000-4000-8000-000000000003',
            '2027-01-11', '10:05', '10:30', 'sat', 'pending', gen_random_uuid())
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select 'a0000000-0000-4000-8000-000000000002'::uuid, id, 1 from b
$$, 'P0001', 'booking_holds_invalid', 'bookings: a booking holding another slot than its own is refused');
select throws_ok($$
  insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, request_id)
  values ('00000000-0000-4000-8000-00000000000b', null, '2027-01-11', '10:05', '10:30', 'sat', 'pending', gen_random_uuid())
$$, '23514', null, 'bookings: an active booking without a slot is refused');

-- Longer appointments: two 25-minute slots in a row, between the same bells.
select lives_ok($$
  with b as (
    insert into public.bookings (id, student_id, slot_id, date, start_time, end_time, topic, status,
                                 long_status, long_reason, request_id)
    values ('b0000000-0000-4000-8000-000000000006', '00000000-0000-4000-8000-00000000000b',
            'a0000000-0000-4000-8000-000000000006', '2027-01-11', '13:35', '14:25', 'sat', 'confirmed',
            'granted', 'dossier', gen_random_uuid())
    returning id)
  insert into public.slot_holds (slot_id, booking_id, position)
  select 'a0000000-0000-4000-8000-000000000006'::uuid, id, 1 from b
  union all
  select 'a0000000-0000-4000-8000-000000000007'::uuid, id, 2 from b
$$, 'bookings: a granted 50-minute appointment holding both slots of one bell period is accepted');
select throws_ok($$
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status,
                                 long_status, long_reason, request_id)
    values ('00000000-0000-4000-8000-00000000000b', 'a0000000-0000-4000-8000-000000000008',
            '2027-01-11', '12:25', '13:15', 'sat', 'confirmed', 'granted', 'dossier', gen_random_uuid())
    returning id)
  insert into public.slot_holds (slot_id, booking_id, position)
  select 'a0000000-0000-4000-8000-000000000008'::uuid, id, 1 from b
  union all
  select 'a0000000-0000-4000-8000-000000000009'::uuid, id, 2 from b
$$, 'P0001', 'booking_holds_invalid', 'bookings: a 50-minute appointment across the 12:50 bell is refused');
select throws_ok($$
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, request_id)
    values ('00000000-0000-4000-8000-00000000000b', 'a0000000-0000-4000-8000-000000000002',
            '2027-01-11', '09:05', '09:30', 'sat', 'confirmed', gen_random_uuid())
    returning id)
  insert into public.slot_holds (slot_id, booking_id, position)
  select 'a0000000-0000-4000-8000-000000000002'::uuid, id, 1 from b
  union all
  select 'a0000000-0000-4000-8000-000000000003'::uuid, id, 2 from b
$$, 'P0001', 'booking_holds_invalid', 'bookings: a second slot held without a granted longer time is refused');
select throws_ok($$
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status,
                                 long_status, long_reason, request_id)
    values ('00000000-0000-4000-8000-00000000000b', 'a0000000-0000-4000-8000-000000000008',
            '2027-01-11', '12:25', '12:50', 'sat', 'confirmed', 'granted', 'dossier', gen_random_uuid())
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$$, 'P0001', 'booking_holds_invalid', 'bookings: a granted longer time that holds only one slot is refused');
select lives_ok($$
  with b as (
    insert into public.bookings (id, student_id, slot_id, date, start_time, end_time, topic, status,
                                 long_status, long_reason, long_reason_other, request_id)
    values ('b0000000-0000-4000-8000-000000000008', '00000000-0000-4000-8000-00000000000b',
            'a0000000-0000-4000-8000-000000000003', '2027-01-11', '10:05', '10:30', 'sat', 'pending',
            'requested', 'autre', 'Deux dossiers', gen_random_uuid())
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$$, 'bookings: a requested longer time holds only the first slot (the next one stays bookable)');
select throws_ok($$
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status,
                                 long_status, long_reason, request_id)
    values ('00000000-0000-4000-8000-00000000000b', 'a0000000-0000-4000-8000-000000000008',
            '2027-01-11', '12:25', '12:50', 'sat', 'pending', 'requested', 'dossier', gen_random_uuid())
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$$, 'P0001', 'booking_holds_invalid',
  'bookings: a longer time can''t be requested where it could never be granted (12:25, next slot across the 12:50 bell)');
select throws_ok($$
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status,
                                 long_status, long_reason, request_id)
    select '00000000-0000-4000-8000-00000000000b', s.id, s.date, s.start_time, s.end_time, 'sat', 'pending',
           'requested', 'dossier', gen_random_uuid()
      from public.slots s where s.date = '2027-01-18'
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$$, 'P0001', 'booking_holds_invalid',
  'bookings: a longer time can''t be requested in a week of 30-minute slots (only two 25-minute slots make one)');

-- Releasing, protecting, removing.
select lives_ok($$
  update public.bookings set status = 'cancelled', cancelled_by = 'student', late_reason = 'malade'
   where id = 'b0000000-0000-4000-8000-000000000001' $$,
  'bookings: a booking can be cancelled');
select is_empty($$ select 1 from public.slot_holds where booking_id = 'b0000000-0000-4000-8000-000000000001' $$,
  'bookings: a cancelled booking no longer holds its slot');
select lives_ok($$
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, request_id)
    values ('00000000-0000-4000-8000-00000000000b', 'a0000000-0000-4000-8000-000000000001',
            '2027-01-11', '08:40', '09:05', 'sat', 'confirmed', gen_random_uuid())
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$$, 'bookings: the freed slot can be booked again');
select throws_ok($$
  update public.slots set kind = 'protected' where id = 'a0000000-0000-4000-8000-000000000007' $$,
  'P0001', 'cell_has_booking', 'slots: the second slot of a 50-minute appointment can''t be protected while held');
select throws_ok($$
  delete from public.slots where id = 'a0000000-0000-4000-8000-000000000007' $$,
  '23503', null, 'slots: a held slot can''t be removed');
select throws_ok($$
  delete from public.slot_holds where slot_id = 'a0000000-0000-4000-8000-000000000007' $$,
  'P0001', 'booking_holds_invalid', 'holds: removing one hold of an active appointment is refused');
select throws_ok($$
  update public.slot_holds set slot_id = 'a0000000-0000-4000-8000-000000000002'
   where slot_id = 'a0000000-0000-4000-8000-000000000007' $$,
  'P0001', 'booking_holds_invalid', 'holds: moving a hold of an active appointment to another slot is refused');
select lives_ok($$
  update public.bookings set status = 'cancelled', cancelled_by = 'counselor'
   where id = 'b0000000-0000-4000-8000-000000000006' $$,
  'bookings: a granted 50-minute appointment can be cancelled');
select is_empty($$ select 1 from public.slot_holds where booking_id = 'b0000000-0000-4000-8000-000000000006' $$,
  'bookings: a cancelled 50-minute appointment frees both its slots');
select lives_ok($$
  with b as (
    insert into public.bookings (id, student_id, slot_id, date, start_time, end_time, topic, status, request_id)
    values ('b0000000-0000-4000-8000-000000000009', '00000000-0000-4000-8000-00000000000a',
            'a0000000-0000-4000-8000-000000000002', '2027-01-11', '09:05', '09:30', 'ucas', 'pending', gen_random_uuid())
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$$, 'bookings: a request (pending) holds its slot');
select lives_ok($$
  update public.bookings set status = 'refused' where id = 'b0000000-0000-4000-8000-000000000009' $$,
  'bookings: a request can be refused');
select is_empty($$ select 1 from public.slot_holds where booking_id = 'b0000000-0000-4000-8000-000000000009' $$,
  'bookings: a refused request frees its slot');
select lives_ok($$
  update public.slots set kind = 'open' where id = 'a0000000-0000-4000-8000-000000000004' $$,
  'slots: a free protected slot can be opened');

-- --- Bookings: the allowed shapes (rule 2: free text only where allowed) -------------
-- Cancelled rows hold no slot, so only the table's own checks answer here.

create temporary table shape (
  student_id uuid, source text, topic text, topic_other text, status text, cancelled_by text,
  late_reason text, long_status text, long_reason text, long_reason_other text,
  in_person_name text, auto_accepted boolean
) on commit drop;

create function pg_temp.try_shape(s shape) returns void language plpgsql as $f$
begin
  insert into public.bookings (source, student_id, slot_id, date, start_time, end_time, topic, topic_other,
                               status, cancelled_by, late_reason, long_status, long_reason, long_reason_other,
                               in_person_name, auto_accepted, request_id)
  values (coalesce(s.source, 'online'), s.student_id, null, '2027-01-11', '10:05', '10:30', s.topic, s.topic_other,
          coalesce(s.status, 'cancelled'), s.cancelled_by, s.late_reason, s.long_status, s.long_reason,
          s.long_reason_other, s.in_person_name, coalesce(s.auto_accepted, false), gen_random_uuid());
end
$f$;

-- (student_id, source, topic, topic_other, status, cancelled_by, late_reason,
--  long_status, long_reason, long_reason_other, in_person_name, auto_accepted)
select lives_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'autre', 'Bourses', null, 'student', null, null, null, null, null, null)::shape) $$,
  'shape: « Autre » with a few words is accepted');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'autre', null, null, 'student', null, null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: « Autre » without words is refused');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'parcoursup', 'Bourses', null, 'student', null, null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: words with a topic other than « Autre » are refused');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'autre', repeat('a', 26), null, 'student', null, null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: « Autre » over 25 characters is refused');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'autre', ' Bourses', null, 'student', null, null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: « Autre » with a leading space is refused (the server trims before saving)');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'autre', E'Bour\nses', null, 'student', null, null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: « Autre » with a line break is refused');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'autre', E'Bour\u200Bses', null, 'student', null, null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: « Autre » with an invisible character (zero-width space) is refused');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'parcoursup', null, null, 'student', null, null, 'dossier', null, null, null)::shape) $$,
  '23514', null, 'shape: a longer-time reason without a longer-time status is refused');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'parcoursup', null, null, 'student', null, 'requested', null, null, null, null)::shape) $$,
  '23514', null, 'shape: a longer-time status without a reason is refused');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'parcoursup', null, null, 'student', null, 'requested', 'dossier', 'Deux dossiers', null, null)::shape) $$,
  '23514', null, 'shape: words with a fixed longer-time reason are refused');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'parcoursup', null, null, 'student', null, 'requested', 'autre', null, null, null)::shape) $$,
  '23514', null, 'shape: longer-time « Autre » without words is refused');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'parcoursup', null, null, 'student', null, 'requested', 'autre', repeat('a', 31), null, null)::shape) $$,
  '23514', null, 'shape: longer-time « Autre » over 30 characters is refused');
select throws_ok($$ select pg_temp.try_shape(row(null, 'in_person', null, null, null, 'counselor', null, 'requested', 'dossier', null, null, null)::shape) $$,
  '23514', null, 'shape: a longer time on an in-person meeting is refused');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'in_person', null, null, null, 'counselor', null, null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: an in-person meeting linked to a student account is refused');
select throws_ok($$ select pg_temp.try_shape(row(null, 'online', 'parcoursup', null, null, 'student', null, null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: an online booking without a student is refused');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', null, null, null, 'student', null, null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: an online booking without a topic is refused');
select throws_ok($$ select pg_temp.try_shape(row(null, 'in_person', 'autre', 'Bourses', null, 'counselor', null, null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: an in-person meeting with « Autre » is refused');
select throws_ok($$ select pg_temp.try_shape(row(null, 'in_person', null, null, 'refused', null, null, null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: an in-person meeting is never a request (no refused or pending)');
select throws_ok($$ select pg_temp.try_shape(row(null, 'in_person', null, null, null, 'student', null, null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: an in-person meeting is never cancelled by a student');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'parcoursup', null, null, 'student', null, null, null, null, 'Élève Test', null)::shape) $$,
  '23514', null, 'shape: a typed name on an online booking is refused');
select lives_ok($$ select pg_temp.try_shape(row(null, 'in_person', 'parcoursup', null, null, 'counselor', null, null, null, null, repeat('a', 40), null)::shape) $$,
  'shape: an in-person meeting with a 40-character name is accepted');
select throws_ok($$ select pg_temp.try_shape(row(null, 'in_person', null, null, null, 'counselor', null, null, null, null, repeat('a', 41), null)::shape) $$,
  '23514', null, 'shape: a typed name over 40 characters is refused');
select throws_ok($$ select pg_temp.try_shape(row(null, 'in_person', null, null, null, 'counselor', null, null, null, null, E'Élève\u2060Test', null)::shape) $$,
  '23514', null, 'shape: a typed name with an invisible character is refused');
select throws_ok($$ select pg_temp.try_shape(row(null, 'in_person', null, null, null, 'counselor', null, null, null, null, '', null)::shape) $$,
  '23514', null, 'shape: an empty typed name is refused (no name is stored as empty)');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'parcoursup', null, 'cancelled', null, null, null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: a cancellation always says who cancelled');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'parcoursup', null, null, 'counselor', 'malade', null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: a late-cancellation reason only comes with a student''s cancellation');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'parcoursup', null, 'refused', null, 'malade', null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: a refused request carries no late-cancellation reason');
select throws_ok($$
  insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, late_reason, request_id)
  values ('00000000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-000000000003',
          '2027-01-11', '10:05', '10:30', 'parcoursup', 'confirmed', 'malade', gen_random_uuid()) $$,
  '23514', null, 'shape: a confirmed booking carries no late-cancellation reason');
select throws_ok($$
  insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, late_reason, request_id)
  values ('00000000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-000000000003',
          '2027-01-11', '10:05', '10:30', 'parcoursup', 'pending', 'controle', gen_random_uuid()) $$,
  '23514', null, 'shape: a pending request carries no late-cancellation reason');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'parcoursup', null, null, 'student', 'fatigue', null, null, null, null, null)::shape) $$,
  '23514', null, 'shape: a late-cancellation reason outside the fixed list is refused');
select throws_ok($$ select pg_temp.try_shape(row(null, 'in_person', null, null, null, 'counselor', null, null, null, null, null, true)::shape) $$,
  '23514', null, 'shape: an in-person meeting is never « accepted automatically »');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000a', 'online', 'xyz', null, null, 'student', null, null, null, null, null, null)::shape) $$,
  'P0001', 'topic_invalid', 'shape: a topic outside the list is refused');
select throws_ok($$ select pg_temp.try_shape(row('00000000-0000-4000-8000-00000000000b', 'online', 'parcoursup', null, null, 'student', null, null, null, null, null, null)::shape) $$,
  'P0001', 'topic_invalid', 'shape: a topic of another level (Parcoursup for a Première student) is refused');
select throws_ok($$
  insert into public.bookings (student_id, date, start_time, end_time, topic, status, cancelled_by, request_id)
  values ('00000000-0000-4000-8000-00000000000a', '2027-01-11', '10:05', '10:30', 'parcoursup', 'cancelled', 'student',
          'c0000000-0000-4000-8000-000000000001') $$,
  '23505', null, 'bookings: the same request id twice for one student is refused (a retry books nothing new)');
select lives_ok($$
  insert into public.bookings (student_id, date, start_time, end_time, topic, status, cancelled_by, request_id)
  values ('00000000-0000-4000-8000-00000000000b', '2027-01-11', '10:05', '10:30', 'sat', 'cancelled', 'student',
          'c0000000-0000-4000-8000-000000000001') $$,
  'bookings: two students may happen to send the same request id (each student has their own)');
select lives_ok($$
  insert into public.bookings (source, date, start_time, end_time, status, cancelled_by, request_id)
  values ('in_person', '2027-01-11', '10:05', '10:30', 'cancelled', 'counselor', 'c0000000-0000-4000-8000-000000000002') $$,
  'bookings: an in-person meeting with its request id');
select throws_ok($$
  insert into public.bookings (source, date, start_time, end_time, status, cancelled_by, request_id)
  values ('in_person', '2027-01-11', '10:05', '10:30', 'cancelled', 'counselor', 'c0000000-0000-4000-8000-000000000002') $$,
  '23505', null, 'bookings: the same in-person request id twice is refused (her retry records nothing new)');

-- --- Counselor accounts and the server's settings (private) -------------------------
-- The runbook's order: her addresses, then the config row, then (at her first
-- sign-in) the link to her account.

select lives_ok($$ insert into private.counselors (email) values ('conseillere.test@example.test') $$,
  'counselors: an address is stored before its first sign-in');
select throws_ok($$ insert into private.counselors (email) values ('Bureau.Test@example.test') $$,
  '23514', null, 'counselors: an address with capitals is refused');
select throws_ok($$
  update private.counselors set user_id = '00000000-0000-4000-8000-00000000000d'
   where email = 'conseillere.test@example.test' $$,
  'P0001', 'counselor_domain', 'counselors: no account is linked before the config row says the school''s domain');
select throws_ok($$
  insert into private.config (allowed_domain, counselor_notify_email) values ('example.test', 'inconnue@example.test') $$,
  '23503', null, 'config: her notification address must be one of the counselor accounts');
select throws_ok($$
  insert into private.config (allowed_domain, counselor_notify_email) values ('Example.Test', 'conseillere.test@example.test') $$,
  '23514', null, 'config: the allowed domain is lowercase');
insert into private.counselors (email) values ('conseillere.test@autre-ecole.test');
select throws_ok($$
  insert into private.config (allowed_domain, counselor_notify_email) values ('example.test', 'conseillere.test@autre-ecole.test') $$,
  '23514', null, 'config: her notification address must be on the school''s domain');
select lives_ok($$
  insert into private.config (allowed_domain, counselor_notify_email) values ('example.test', 'conseillere.test@example.test') $$,
  'config: one row with the allowed domain and her notification address');
select throws_ok($$
  insert into private.config (allowed_domain, counselor_notify_email) values ('example.test', 'conseillere.test@example.test') $$,
  '23505', null, 'config: a second row is refused');
select lives_ok($$
  update private.counselors set user_id = '00000000-0000-4000-8000-00000000000d'
   where email = 'conseillere.test@example.test' $$,
  'counselors: its user id is filled in once it signs in');
select ok(
  exists (select 1 from pg_locks l
           where l.pid = pg_backend_pid() and l.locktype = 'advisory' and l.objsubid = 2
             and l.classid = 2
             and l.objid::bigint = (hashtext('00000000-0000-4000-8000-00000000000d')::bigint + 4294967296) % 4294967296),
  'counselors: linking an account takes that account''s lock (so a class can''t be given at the same time)');
select throws_ok($$
  update private.counselors set user_id = '00000000-0000-4000-8000-00000000000f'
   where email = 'conseillere.test@autre-ecole.test' $$,
  'P0001', 'counselor_domain', 'counselors: an address outside the school''s domain is never linked to an account');
select throws_ok($$
  update private.counselors set user_id = '00000000-0000-4000-8000-00000000000e'
   where email = 'conseillere.test@example.test' $$,
  'P0001', 'counselor_user_id_locked', 'counselors: a linked user id is never replaced by another one');
select throws_ok($$
  update private.counselors set email = 'bureau.test@example.test'
   where email = 'conseillere.test@example.test' $$,
  'P0001', 'counselor_email_locked', 'counselors: a stored address never changes (remove it and add the new one)');
select throws_ok($$
  insert into private.counselors (email, user_id) values ('bureau.test@example.test', '00000000-0000-4000-8000-00000000000e') $$,
  'P0001', 'counselor_email_mismatch', 'counselors: only the account with exactly this address can be linked to it');
select throws_ok($$
  insert into private.counselors (email, user_id) values ('eleve.test1@example.test', '00000000-0000-4000-8000-00000000000a') $$,
  'P0001', 'counselor_has_class', 'counselors: an account with a class can''t be linked before its class is cleared');
select lives_ok($$
  insert into public.profiles (id, email, full_name) values ('00000000-0000-4000-8000-00000000000d', 'conseillere.test@example.test', 'Conseillère Test') $$,
  'profiles: a counselor account has a profile with no class');
select throws_ok($$
  update public.profiles set class_name = 'Terminale B', level = 'terminale', class_year = '2026-2027'
   where id = '00000000-0000-4000-8000-00000000000d' $$,
  'P0001', 'counselor_has_class', 'profiles: a counselor account never gets a class (so it can never book as a student)');
select throws_ok($$ delete from private.counselors where email = 'conseillere.test@example.test' $$,
  '23503', null, 'counselors: the account named as her notification address can''t be removed');
select throws_ok($$ update private.config set counselor_notify_email = 'conseillere.test@autre-ecole.test' $$,
  '23514', null, 'config: her notification address can''t be changed to one outside the school''s domain');

-- --- Timetables: only a small grid, never a document --------------------------------

select throws_ok($$
  insert into public.timetables (student_id, school_year, weeks)
  values ('00000000-0000-4000-8000-00000000000a', '2026-2027', '["Maths", "Physique"]') $$,
  '23514', null, 'timetables: anything but a grid object is refused');

create function pg_temp.grid_ok(g jsonb) returns boolean language sql as $f$ select private.is_timetable_grid(g) $f$;
select ok(pg_temp.grid_ok(pg_temp.grid()),
  'timetables: the full grid (Q1 and Q2, Monday to Friday, the 8 periods of timetable.js) has the stored shape');
select ok(pg_temp.grid_ok(jsonb_set(pg_temp.grid(), '{Q1,1,07:45}', 'null')),
  'timetables: a cell still « À vérifier » (null) is kept as such');
select ok(pg_temp.grid_ok(jsonb_set(pg_temp.grid(), '{Q1,1}', '{"08:40": true}')),
  'timetables: a day with only some of the periods is accepted');
select ok(not pg_temp.grid_ok('{"Q1": {"Maths": {"Salle12": true}}}'),
  'timetables: Codex''s example (a subject and a room as keys) is refused');
select ok(not pg_temp.grid_ok(jsonb_set(pg_temp.grid(), '{Q1,Maths}', '{"Salle12": true}')),
  'timetables: a subject as a day key, in an otherwise full grid, is refused');
select ok(not pg_temp.grid_ok(jsonb_set(pg_temp.grid(), '{Q1,1,Salle12}', 'true')),
  'timetables: a room as a period key is refused');
select ok(not pg_temp.grid_ok(jsonb_set(pg_temp.grid(), '{Q1,1,09:00}', 'true')),
  'timetables: a time that is not a period start is refused (only the 8 periods)');
select ok(not pg_temp.grid_ok(pg_temp.grid() - 'Q2'),
  'timetables: a grid with only one week type is refused');
select ok(not pg_temp.grid_ok(pg_temp.grid() || '{"note": true}'),
  'timetables: anything but Q1 and Q2 at the top is refused');
select ok(not pg_temp.grid_ok(jsonb_set(pg_temp.grid(), '{Q1,6}', '{"08:40": true}')),
  'timetables: a sixth day is refused');
select ok(not pg_temp.grid_ok(jsonb_set(pg_temp.grid(), '{Q1}', (pg_temp.grid() -> 'Q1') - '5')),
  'timetables: a week with a day missing is refused');
select ok(not pg_temp.grid_ok(jsonb_set(pg_temp.grid(), '{Q1}', '[]')),
  'timetables: a week given as a list is refused');
select ok(not pg_temp.grid_ok(jsonb_set(pg_temp.grid(), '{Q1,1}', '5')),
  'timetables: a day given as a number is refused');
select ok(not pg_temp.grid_ok(jsonb_set(pg_temp.grid(), '{Q1,1}', '{}')),
  'timetables: an empty day is refused');
select ok(not pg_temp.grid_ok(jsonb_set(pg_temp.grid(), '{Q1,1,07:45}', '"Maths"')),
  'timetables: a word as a value is refused');
select ok(not pg_temp.grid_ok(jsonb_set(pg_temp.grid(), '{Q1,1,07:45}', '12')),
  'timetables: a number as a value is refused (yes / no / to check only)');
select ok(not pg_temp.grid_ok(jsonb_set(pg_temp.grid(), '{Q1,1,07:45}', '{"salle": true}')),
  'timetables: nesting below a period is refused');
select throws_ok($$
  insert into public.timetables (student_id, school_year, weeks)
  values ('00000000-0000-4000-8000-00000000000a', '2026-2027', '{"Q1": {"Maths": {"Salle12": true}}}') $$,
  '23514', null, 'timetables: the table itself refuses a grid of another shape');
select lives_ok($$
  insert into public.timetables (student_id, school_year, weeks)
  values ('00000000-0000-4000-8000-00000000000a', '2026-2027', jsonb_set(pg_temp.grid(), '{Q2,3,10:05}', 'true')) $$,
  'timetables: a student''s grid in the stored shape is accepted');

-- --- Free text: nothing hidden ------------------------------------------------------

select ok(private.is_clean_text('Bourses', 25), 'text: plain words are accepted');
select ok(private.is_clean_text(E'E\u0301le\u0300ve', 25), 'text: one combining accent per letter is accepted');
select ok(private.is_clean_text('منحة دراسية', 25), 'text: Arabic is accepted');
select ok(not private.is_clean_text(E'ab\U000E0041cd', 25), 'text: an invisible tag character is refused');
select ok(not private.is_clean_text(E'ab\uFE0Fcd', 25), 'text: a variation selector is refused');
select ok(not private.is_clean_text(E'ab\u3164cd', 25), 'text: a blank filler character is refused');
select ok(not private.is_clean_text(E'ab\u2800cd', 25), 'text: a braille blank is refused');
select ok(not private.is_clean_text(E'e\u0301\u0301\u0301', 25), 'text: stacked accents are refused');
select ok(not private.is_clean_text(E'Bourses\u00A0', 25), 'text: a trailing non-breaking space is refused');

-- --- Deleting: what the year-end deletion will rely on ----------------------------
-- The clock, inside this transaction only: after every appointment of this file
-- (an account can't be deleted while it holds one to come: 50_sign_in).
create or replace function private.now_moment() returns timestamptz language sql volatile set search_path = ''
as $$ select timestamptz '2027-07-01 10:00+03' $$;

select lives_ok($$ delete from auth.users where id = '00000000-0000-4000-8000-00000000000b' $$,
  'deleting: an account can be deleted');
select ok(
  not exists (select 1 from public.profiles where id = '00000000-0000-4000-8000-00000000000b')
  and not exists (select 1 from public.bookings where student_id = '00000000-0000-4000-8000-00000000000b')
  and not exists (select 1 from public.slot_holds h where h.slot_id in
                    ('a0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000006',
                     'a0000000-0000-4000-8000-000000000007', 'a0000000-0000-4000-8000-000000000008')),
  'deleting: its profile, bookings and holds go with it');
select lives_ok($$ delete from public.slots where id = 'a0000000-0000-4000-8000-000000000001' $$,
  'deleting: a slot no appointment holds can be removed');
select ok(
  (select slot_id is null and status = 'cancelled' from public.bookings where id = 'b0000000-0000-4000-8000-000000000001'),
  'deleting: a cancelled booking on that slot stays, without its slot');
select lives_ok($$ delete from auth.users where id = '00000000-0000-4000-8000-00000000000a' $$,
  'deleting: the account of a student with a saved timetable can be deleted');
select ok(
  not exists (select 1 from public.profiles where id = '00000000-0000-4000-8000-00000000000a')
  and not exists (select 1 from public.timetables where student_id = '00000000-0000-4000-8000-00000000000a')
  and not exists (select 1 from public.bookings where student_id = '00000000-0000-4000-8000-00000000000a'),
  'deleting: its profile, timetable and bookings go with it');

-- --- School days (official calendar) -------------------------------------------------

select ok(private.is_school_day('2026-09-14'), 'is_school_day: the first day of the year');
select ok(not private.is_school_day('2026-09-11'), 'is_school_day: a weekday before the first day is not');
select ok(not private.is_school_day('2027-01-06'), 'is_school_day: a holiday is not');
select ok(not private.is_school_day('2027-01-10'), 'is_school_day: a Sunday is not');

select * from finish();
rollback;
