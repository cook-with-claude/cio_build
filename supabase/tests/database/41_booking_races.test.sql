-- Races between real database connections (M1 race test; docs/architecture.md
-- 7.5 and 14; Codex checkpoint #2 S1, S2, S6 and #4 S7).
-- One transaction can't wait for another, so this file opens extra
-- connections to the same database (dblink) and makes them meet on purpose:
-- one connection takes a lock and keeps its transaction open, the other sends
-- its call and is seen waiting, then the first commits and the second's answer
-- is checked.
--
-- Because the other connections only see committed rows, this file COMMITS
-- its fake data through a "setup" connection and removes it at the end (and
-- at the start, in case an earlier run stopped half-way). Fake data only
-- (rule 6), all with ids this file alone uses.
--
-- The clock: for the same reason, the test clock is committed too, for the
-- length of this file: private.now_local() is replaced by the real clock plus
-- an offset that each connection sets for itself (test.clock_offset; none =
-- the real clock). The real definition is read first and put back at the end.
-- If a run stops half-way, the first check below fails the next run: run
-- `npm run db:reset`.
--
-- Connects as the local database's own user (local default password, never a
-- real one), over the database's own network address: the only way dblink
-- lets a non-superuser connect.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;
create extension if not exists dblink with schema extensions;

select plan(38);

select pg_get_functiondef('private.now_local()'::regprocedure) as real_now_local \gset

-- Stop here, before anything is committed, if this isn't a local test
-- database or an earlier run left its test clock behind.
do $$
begin
  if position('test.clock_offset' in pg_get_functiondef('private.now_local()'::regprocedure)) > 0 then
    raise exception 'an earlier run of 41_booking_races stopped half-way and left its test clock: run npm run db:reset';
  end if;
  if exists (select 1 from private.config where allowed_domain <> 'example.test')
     or exists (select 1 from auth.users where email not like '%.test') then
    raise exception '41_booking_races commits fake rows: run it only on a local test database';
  end if;
end
$$;
select ok(position('test.clock_offset' in :'real_now_local') = 0, 'the real clock is in place');

-- --- Helpers (this session only) ------------------------------------------------------

create function pg_temp.conn_str() returns text language sql as $f$
  select format('host=%s port=%s dbname=%s user=postgres password=postgres',
                host(inet_server_addr()), inet_server_port(), current_database())
$f$;

-- A new connection acting as the student `uid` (null: as the database owner),
-- whose clock reads `at` now and then runs on.
create function pg_temp.open(name text, uid text, at timestamp) returns void language plpgsql as $f$
begin
  perform extensions.dblink_connect(name, pg_temp.conn_str());
  perform extensions.dblink_exec(name, format(
    $q$do $d$ begin perform set_config('test.clock_offset',
         (%L::timestamp - (clock_timestamp() at time zone 'Asia/Beirut'))::text, false); end $d$$q$,
    at));
  if uid is not null then
    perform extensions.dblink_exec(name, format(
      'set request.jwt.claims = %L',
      json_build_object('sub', uid, 'role', 'authenticated')::text));
    perform extensions.dblink_exec(name, 'set role authenticated');
  end if;
end
$f$;

create function pg_temp.send(name text, query text) returns boolean language sql as $f$
  select extensions.dblink_send_query(name, query) = 1
$f$;

-- Waits until none of the connections is busy (10 seconds at most).
create function pg_temp.wait_all(names text[]) returns boolean language plpgsql as $f$
declare
  deadline timestamptz := clock_timestamp() + interval '10 seconds';
begin
  while exists (select 1 from unnest(names) n where extensions.dblink_is_busy(n) = 1) loop
    if clock_timestamp() > deadline then
      return false;
    end if;
    perform pg_sleep(0.02);
  end loop;
  return true;
end
$f$;

-- True if the connection's call is still running after a short wait (it is
-- waiting for a lock).
create function pg_temp.is_waiting(name text) returns boolean language plpgsql as $f$
begin
  perform pg_sleep(0.3);
  return extensions.dblink_is_busy(name) = 1;
end
$f$;

-- The answer of the call sent on `name`: 'ok' or the error's message (e.g.
-- 'slot_not_available'), and for a booking call 'ok:<status>'.
create function pg_temp.result(name text) returns text language plpgsql as $f$
declare
  r   text;
  err text;
begin
  perform pg_temp.wait_all(array[name]);
  select t.r into r from extensions.dblink_get_result(name, false) as t(r text);
  err := extensions.dblink_error_message(name);
  perform 1 from extensions.dblink_get_result(name, false) as t(r text);  -- end of the result
  if err <> 'OK' then
    return regexp_replace(split_part(err, E'\n', 1), '^ERROR:\s+', '');
  end if;
  if r ~ '^\{' then
    return 'ok:' || (r::jsonb ->> 'status');
  end if;
  return 'ok';
end
$f$;

create function pg_temp.exec(name text, query text) returns text language sql as $f$
  select extensions.dblink_exec(name, query)
$f$;

-- The fixtures' ids: students 00000000-0000-4000-9000-0000000000NN, slots
-- a9000000-...-0000000000NN, in-person request ids e9000000-...
create function pg_temp.cleanup_sql() returns text language sql as $f$
  select $q$
    delete from public.bookings
     where student_id::text like '00000000-0000-4000-9000-%' or request_id::text like 'e9000000-%';
    delete from public.slots where id::text like 'a9000000-%';
    delete from private.config
     where allowed_domain = 'example.test' and counselor_notify_email = 'conseillere.course@example.test';
    delete from private.counselors where email = 'conseillere.course@example.test';
    delete from auth.users where id::text like '00000000-0000-4000-9000-%';
  $q$
$f$;

-- --- Setup, committed ------------------------------------------------------------------

select pg_temp.open('setup', null, '2027-01-11 10:00');
select pg_temp.exec('setup', pg_temp.cleanup_sql());

select pg_temp.exec('setup', $q$
  create or replace function private.now_local()
  returns timestamp
  language sql
  volatile
  set search_path = ''
  as $b$
    select clock_timestamp() at time zone 'Asia/Beirut'
           + coalesce(nullif(current_setting('test.clock_offset', true), '')::interval, interval '0')
  $b$
$q$);

select pg_temp.exec('setup', $q$
  insert into auth.users (id, email)
  select format('00000000-0000-4000-9000-0000000000%s', lpad(n::text, 2, '0'))::uuid,
         format('eleve.course%s@example.test', n)
    from generate_series(1, 30) n;
  insert into public.profiles (id, email, full_name, class_name, level, class_year)
  select format('00000000-0000-4000-9000-0000000000%s', lpad(n::text, 2, '0'))::uuid,
         format('eleve.course%s@example.test', n), format('Élève Course %s', n), 'Terminale B', 'terminale', '2026-2027'
    from generate_series(1, 29) n;
  -- 30: the counselor account of the last race (no class)
  update auth.users set email = 'conseillere.course@example.test' where id = '00000000-0000-4000-9000-000000000030';
  insert into public.profiles (id, email, full_name)
  values ('00000000-0000-4000-9000-000000000030', 'conseillere.course@example.test', 'Conseillère Course');
  insert into private.counselors (email) values ('conseillere.course@example.test');
  insert into private.config (allowed_domain, counselor_notify_email)
  select 'example.test', 'conseillere.course@example.test'
   where not exists (select 1 from private.config);

  insert into public.slots (id, date, start_time, end_time, kind) values
    ('a9000000-0000-4000-8000-000000000001', '2027-01-13', '08:40', '09:05', 'open'),
    ('a9000000-0000-4000-8000-000000000002', '2027-01-13', '10:05', '10:30', 'open'),
    ('a9000000-0000-4000-8000-000000000003', '2027-01-13', '11:00', '11:25', 'open'),
    ('a9000000-0000-4000-8000-000000000004', '2027-01-14', '08:40', '09:05', 'open'),
    ('a9000000-0000-4000-8000-000000000005', '2027-01-15', '08:40', '09:05', 'open'),
    ('a9000000-0000-4000-8000-000000000006', '2027-01-18', '08:40', '09:05', 'open'),
    ('a9000000-0000-4000-8000-000000000007', '2027-01-19', '08:40', '09:05', 'open'),
    ('a9000000-0000-4000-8000-000000000008', '2027-01-14', '10:05', '10:30', 'open'),
    ('a9000000-0000-4000-8000-000000000009', '2027-01-13', '13:35', '14:00', 'open'),
    ('a9000000-0000-4000-8000-000000000010', '2027-01-14', '11:00', '11:25', 'open'),
    ('a9000000-0000-4000-8000-000000000011', '2027-01-15', '10:05', '10:30', 'open'),
    ('a9000000-0000-4000-8000-000000000012', '2027-01-15', '10:30', '10:55', 'open'),
    ('a9000000-0000-4000-8000-000000000013', '2027-01-18', '10:05', '10:30', 'open'),
    ('a9000000-0000-4000-8000-000000000014', '2027-01-19', '10:05', '10:30', 'open');

  -- Student 26 already holds Thursday 11:00 (for the cancellation race).
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, request_id)
    values ('00000000-0000-4000-9000-000000000026', 'a9000000-0000-4000-8000-000000000010',
            '2027-01-14', '11:00', '11:25', 'sat', 'confirmed', gen_random_uuid())
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b;
$q$);

-- --- 1. Two students, the same slot -------------------------------------------------------

select pg_temp.open('s01', '00000000-0000-4000-9000-000000000001', '2027-01-11 10:00');
select pg_temp.open('s02', '00000000-0000-4000-9000-000000000002', '2027-01-11 10:00');
select pg_temp.exec('s01', 'begin');
select pg_temp.send('s01', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000001', 'sat', null, null, null, gen_random_uuid())::text $q$);
select is(pg_temp.result('s01'), 'ok:pending', 'race 1: student 1 books Wednesday 08:40 (not committed yet)');
select pg_temp.send('s02', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000001', 'sat', null, null, null, gen_random_uuid())::text $q$);
select ok(pg_temp.is_waiting('s02'), 'race 1: student 2, booking the same slot, waits (the day lock)');
select pg_temp.exec('s01', 'commit');
select is(pg_temp.result('s02'), 'slot_not_available', 'race 1: once student 1 commits, student 2 is told the slot is taken');
select is((select count(*)::int from public.slot_holds where slot_id = 'a9000000-0000-4000-8000-000000000001'), 1,
  'race 1: one appointment on the slot');

-- --- 2. Twenty students, one slot, at the same instant -------------------------------------

select pg_temp.open(format('m%s', n), format('00000000-0000-4000-9000-0000000000%s', lpad(n::text, 2, '0')), '2027-01-11 10:00')
  from generate_series(3, 22) n;
select pg_temp.send(format('m%s', n),
         $q$ select public.book_slot('a9000000-0000-4000-8000-000000000002', 'sat', null, null, null, gen_random_uuid())::text $q$)
  from generate_series(3, 22) n;
select ok(pg_temp.wait_all(array(select format('m%s', n) from generate_series(3, 22) n)),
  'race 2: all twenty calls finish (no deadlock)');
create temporary table race2 as
  select n, pg_temp.result(format('m%s', n)) as answer from generate_series(3, 22) n;
select is((select count(*)::int from race2 where answer = 'ok:pending'), 1, 'race 2: exactly one student gets the slot');
select is((select count(*)::int from race2 where answer = 'slot_not_available'), 19, 'race 2: the 19 others are told it is taken');
select is((select count(*)::int from public.bookings where slot_id = 'a9000000-0000-4000-8000-000000000002'), 1,
  'race 2: one booking row on the slot');

-- --- 3. One student, five taps on five days at once ------------------------------------------

select pg_temp.open(format('t%s', n), '00000000-0000-4000-9000-000000000023', '2027-01-11 10:00')
  from generate_series(1, 5) n;
select pg_temp.send(format('t%s', n),
         format($q$ select public.book_slot(%L, 'sat', null, null, null, gen_random_uuid())::text $q$,
                format('a9000000-0000-4000-8000-0000000000%s', lpad((n + 2)::text, 2, '0'))))
  from generate_series(1, 5) n;
create temporary table race3 as
  select n, pg_temp.result(format('t%s', n)) as answer from generate_series(1, 5) n;
select is((select count(*)::int from race3 where answer = 'ok:pending'), 1, 'race 3: one booking out of five at once');
select is((select count(*)::int from race3 where answer = 'one_booking_limit'), 4, 'race 3: the four others get one_booking_limit');
select is((select count(*)::int from public.bookings where student_id = '00000000-0000-4000-9000-000000000023'), 1,
  'race 3: the student holds one booking');

-- --- 4. The same tap sent twice at once (a retry while the first still runs) -------------------

select pg_temp.open('r1', '00000000-0000-4000-9000-000000000024', '2027-01-11 10:00');
select pg_temp.open('r2', '00000000-0000-4000-9000-000000000024', '2027-01-11 10:00');
select pg_temp.exec('r1', 'begin');
select pg_temp.send('r1', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000008', 'sat', null, null, null, 'e9100000-0000-4000-8000-000000000001')::text $q$);
select is(pg_temp.result('r1'), 'ok:pending', 'race 4: the first copy books (not committed yet)');
select pg_temp.send('r2', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000008', 'sat', null, null, null, 'e9100000-0000-4000-8000-000000000001')::text $q$);
select ok(pg_temp.is_waiting('r2'), 'race 4: the second copy waits');
select pg_temp.exec('r1', 'commit');
select is(pg_temp.result('r2'), 'ok:pending', 'race 4: the second copy gets the same booking back, as a success');
select is((select count(*)::int from public.bookings where student_id = '00000000-0000-4000-9000-000000000024'), 1,
  'race 4: one booking');

-- --- 5. The clock is read after the wait (Codex #1, #4 S7) ------------------------------------

-- Someone holds Wednesday's day lock; student 25 confirms at 13:34:59.5 on
-- Monday and waits past 13:35, Wednesday's cutoff.
select pg_temp.open('h1', null, '2027-01-11 10:00');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-01-13'); end $d$ $q$);
select pg_temp.open('s25', '00000000-0000-4000-9000-000000000025', '2027-01-11 13:34:59.5');
select pg_temp.send('s25', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000009', 'sat', null, null, null, gen_random_uuid())::text $q$);
select ok(pg_temp.is_waiting('s25'), 'race 5: a booking confirmed at 13:34:59.5 waits for the day');
select pg_sleep(0.5);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('s25'), 'day_closed', 'race 5: it gets the day after 13:35, so it is refused: day_closed');

-- The same for a cancellation: student 26 cancels Thursday at 13:34:59.5 on
-- Tuesday, with no reason (free until 13:35), and waits past the cutoff.
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-01-14'); end $d$ $q$);
select pg_temp.open('s26', '00000000-0000-4000-9000-000000000026', '2027-01-12 13:34:59.5');
select pg_temp.send('s26', $q$ select public.cancel_my_booking('$q$ ||
  (select id::text from public.bookings where student_id = '00000000-0000-4000-9000-000000000026') ||
  $q$', null)::text $q$);
select ok(pg_temp.is_waiting('s26'), 'race 5: a free cancellation sent at 13:34:59.5 waits for the day');
select pg_sleep(0.5);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('s26'), 'reason_required', 'race 5: after the wait it is late: reason_required');

-- --- 6. A meeting she gives in person against an online booking --------------------------------
-- (add_in_person_booking comes with her functions; here the in-person row is
-- written as the server will write it, in one statement with its hold.)

-- She is first.
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$
  with b as (
    insert into public.bookings (source, slot_id, date, start_time, end_time, status, request_id)
    values ('in_person', 'a9000000-0000-4000-8000-000000000011', '2027-01-15', '10:05', '10:30', 'confirmed',
            'e9000000-0000-4000-8000-000000000001')
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$q$);
select pg_temp.open('s27', '00000000-0000-4000-9000-000000000027', '2027-01-11 10:00');
select pg_temp.send('s27', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000011', 'sat', null, null, null, gen_random_uuid())::text $q$);
select ok(pg_temp.is_waiting('s27'), 'race 6: an online booking of a time she is recording waits');
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('s27'), 'slot_not_available', 'race 6: she was first: the student is told the slot is taken');
select is((select count(*)::int from public.slot_holds where slot_id = 'a9000000-0000-4000-8000-000000000011'), 1,
  'race 6: one appointment on the slot');

-- The student is first.
select pg_temp.open('s28', '00000000-0000-4000-9000-000000000028', '2027-01-11 10:00');
select pg_temp.exec('s28', 'begin');
select pg_temp.send('s28', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000012', 'sat', null, null, null, gen_random_uuid())::text $q$);
select is(pg_temp.result('s28'), 'ok:pending', 'race 6: a student books Friday 10:30 (not committed yet)');
select pg_temp.send('h1', $q$
  with b as (
    insert into public.bookings (source, slot_id, date, start_time, end_time, status, request_id)
    values ('in_person', 'a9000000-0000-4000-8000-000000000012', '2027-01-15', '10:30', '10:55', 'confirmed',
            'e9000000-0000-4000-8000-000000000002')
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$q$);
select ok(pg_temp.is_waiting('h1'), 'race 6: her in-person record of the same time waits');
select pg_temp.exec('s28', 'commit');
select matches(pg_temp.result('h1'), '^duplicate key', 'race 6: the student was first: her record is refused by the slot''s key');
select is((select count(*)::int from public.slot_holds where slot_id = 'a9000000-0000-4000-8000-000000000012'), 1,
  'race 6: still one appointment on the slot');

-- --- 7. A week's slot length (slots_guard's week lock, Codex #2 S1) -----------------------------

select pg_temp.open('w1', null, '2027-01-11 10:00');
select pg_temp.open('w2', null, '2027-01-11 10:00');
select pg_temp.exec('w1', 'begin');
select pg_temp.exec('w1', $q$ insert into public.slots (id, date, start_time, end_time, kind)
                              values ('a9000000-0000-4000-8000-000000000015', '2027-02-01', '08:40', '09:05', 'open') $q$);
select pg_temp.send('w2', $q$ insert into public.slots (id, date, start_time, end_time, kind)
                               values ('a9000000-0000-4000-8000-000000000016', '2027-02-02', '08:40', '09:10', 'open') $q$);
select ok(pg_temp.is_waiting('w2'), 'race 7: opening a 30-minute slot in an empty week waits while a 25-minute one is being opened');
select pg_temp.exec('w1', 'commit');
select is(pg_temp.result('w2'), 'bad_slot_time', 'race 7: the week keeps the first length: the 30-minute slot is refused');

-- --- 8. A counselor link against a class (the account lock, Codex #2 S2) ------------------------

select pg_temp.exec('w1', 'begin');
select pg_temp.exec('w1', $q$ update private.counselors set user_id = '00000000-0000-4000-9000-000000000030'
                              where email = 'conseillere.course@example.test' $q$);
select pg_temp.send('w2', $q$ update public.profiles set class_name = 'Terminale B', level = 'terminale', class_year = '2026-2027'
                               where id = '00000000-0000-4000-9000-000000000030' $q$);
select ok(pg_temp.is_waiting('w2'), 'race 8: giving a class to an account being linked as a counselor waits');
select pg_temp.exec('w1', 'commit');
select is(pg_temp.result('w2'), 'counselor_has_class', 'race 8: the link was first: the class is refused');
select is((select class_name from public.profiles where id = '00000000-0000-4000-9000-000000000030'), null,
  'race 8: the counselor account has no class');

-- --- 9. The table's own « one upcoming booking » lock, past the functions -----------------
-- Two writers that skip book_slot (a buggy server function) add an active
-- booking for the same student on two days at once: the trigger's profile
-- lock makes the second wait and then refuse.

select pg_temp.exec('w1', 'begin');
select pg_temp.exec('w1', $q$
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, request_id)
    values ('00000000-0000-4000-9000-000000000029', 'a9000000-0000-4000-8000-000000000013',
            '2027-01-18', '10:05', '10:30', 'sat', 'confirmed', gen_random_uuid())
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$q$);
select pg_temp.send('w2', $q$
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, request_id)
    values ('00000000-0000-4000-9000-000000000029', 'a9000000-0000-4000-8000-000000000014',
            '2027-01-19', '10:05', '10:30', 'sat', 'confirmed', gen_random_uuid())
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$q$);
select ok(pg_temp.is_waiting('w2'), 'race 9: a second booking written for the same student waits (the trigger''s profile lock)');
select pg_temp.exec('w1', 'commit');
select is(pg_temp.result('w2'), 'one_booking_limit', 'race 9: then it is refused: one_booking_limit');
select is((select count(*)::int from public.bookings where student_id = '00000000-0000-4000-9000-000000000029'), 1,
  'race 9: the student holds one booking');

-- --- Clean up -------------------------------------------------------------------------------------

select extensions.dblink_disconnect(c) from unnest(extensions.dblink_get_connections()) c where c <> 'setup';
select pg_temp.exec('setup', pg_temp.cleanup_sql());
select pg_temp.exec('setup', :'real_now_local');
select is(pg_get_functiondef('private.now_local()'::regprocedure), :'real_now_local', 'the real clock is back');
select is_empty($$ select 1 from public.slots where id::text like 'a9000000-%' $$, 'the fake slots are gone');
select is_empty($$ select 1 from auth.users where id::text like '00000000-0000-4000-9000-%' $$, 'the fake accounts are gone');
select extensions.dblink_disconnect('setup');

select * from finish();
rollback;
