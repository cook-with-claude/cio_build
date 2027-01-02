-- Races between real database connections (M1 race test; docs/architecture.md
-- 7.5 and 14; Codex checkpoint #2 S1, S2, S6 and #4 S7, B3, S2, S4, S5, S6).
-- One transaction can't wait for another, so this file opens extra
-- connections to the same database (dblink) and makes them meet on purpose:
-- one connection takes a lock and keeps its transaction open, the other sends
-- its call and is seen waiting FOR THAT CONNECTION'S LOCK (pg_blocking_pids,
-- not just "still running"), then the first commits and the second's answer
-- is checked.
--
-- Because the other connections only see committed rows, this file COMMITS
-- its fake data through a "setup" connection and removes it at the end (and
-- at the start, in case an earlier run stopped half-way). Fake data only
-- (rule 6), each row by its exact id, ids this file alone uses, except the
-- slots her actions open, removed by date (see the fixtures below). The
-- settings it changes are put back as they were.
--
-- The clock: for the same reason, the test clock is committed too, for the
-- length of this file: private.now_moment() is replaced by the real clock plus
-- an offset that each connection sets for itself (test.clock_offset; none =
-- the real clock). The real definition is read first and put back at the end.
-- If a run stops half-way, the first check below fails the next run: run
-- `npm run db:reset`. CI's database is thrown away after each run.
--
-- Where it can run: it connects as the local database's own user with the
-- local default password (never a real one), over the database's own network
-- address, the only way dblink lets a non-superuser connect. A hosted
-- database refuses that password, so nothing can be committed there. As a
-- second guard, it stops if the database holds anything but `.test`
-- accounts, and a session lock stops two runs at once on one database.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;
create extension if not exists dblink with schema extensions;

select plan(404);

select pg_get_functiondef('private.now_moment()'::regprocedure) as real_now_moment \gset

-- Stop here, before anything is committed, if this isn't a local test
-- database or an earlier run left its test clock behind.
do $$
begin
  if position('test.clock_offset' in pg_get_functiondef('private.now_moment()'::regprocedure)) > 0 then
    raise exception 'an earlier run of 41_booking_races stopped half-way and left its test clock: run npm run db:reset';
  end if;
  if exists (select 1 from private.config where allowed_domain <> 'example.test')
     or exists (select 1 from auth.users where email not like '%.test') then
    raise exception '41_booking_races commits fake rows: run it only on a local test database';
  end if;
  -- Her actions open slots with ids of their own on some of these days, all
  -- removed at the end, and close or cancel whole days: so nothing else may be
  -- there (Codex #4 S1).
  if exists (select 1 from public.slots where date in ('2027-01-22', '2027-01-25', '2027-01-28', '2027-02-02', '2027-02-03', '2027-03-02', '2027-03-03')) then
    raise exception '41_booking_races needs 22, 25 and 28 January, 2-3 February and 2-3 March 2027 empty, and won''t remove slots it didn''t create: clear them, or run npm run db:reset';
  end if;
  if exists (select 1 from public.slots where date between '2027-03-08' and '2027-04-02' or date between '2027-05-03' and '2027-05-28')
     or exists (select 1 from private.days_closed where day between '2027-03-08' and '2027-04-02' or day between '2027-05-03' and '2027-05-28') then
    raise exception '41_booking_races needs 8 March to 2 April and 3 to 28 May 2027 empty (slots and closed days), and won''t remove what it didn''t create: clear them, or run npm run db:reset';
  end if;
  -- Appointments too, even cancelled ones with no slot left, and closures: race 49
  -- empties these days, and the end removes the closures (Codex #4 S1).
  if exists (select 1 from public.bookings where date between '2027-05-03' and '2027-05-28')
     or exists (select 1 from private.closures where day between '2027-05-03' and '2027-05-28')
     or exists (select 1 from private.outbox where day between '2027-05-03' and '2027-05-28')
     or exists (select 1 from private.days_off where day between '2027-05-03' and '2027-05-28' and source = 'closure') then
    raise exception '41_booking_races needs no appointment and no closure from 3 to 28 May 2027, and won''t remove what it didn''t create: clear them, or run npm run db:reset';
  end if;
  -- Her clicks and meetings are removed by their exact ids (Codex #4 S6).
  if exists (select 1 from private.grid_requests r where r.request_id in (select ('c9000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid from generate_series(1, 250) n))
     or exists (select 1 from public.bookings b where b.request_id in (select ('c9000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid from generate_series(1, 250) n)) then
    raise exception '41_booking_races found clicks with its own ids, and won''t remove what it didn''t create: clear them, or run npm run db:reset';
  end if;
end
$$;
select ok(position('test.clock_offset' in :'real_now_moment') = 0, 'the real clock is in place');

-- --- Helpers (this session only) ------------------------------------------------------

create function pg_temp.conn_str() returns text language sql as $f$
  select format('host=%s port=%s dbname=%s user=postgres password=postgres',
                host(inet_server_addr()), inet_server_port(), current_database())
$f$;

-- A new connection acting as the student `uid` (null: as the database owner),
-- whose clock reads `at` (Beirut time) now and then runs on. Its process id
-- and clock offset are kept in this session's settings (test.pid_<name>,
-- test.offset_<name>).
create function pg_temp.open(name text, uid text, start_at timestamp) returns void language plpgsql as $f$
declare
  offset_ interval := (start_at at time zone 'Asia/Beirut') - clock_timestamp();
begin
  perform extensions.dblink_connect(name, pg_temp.conn_str());
  perform extensions.dblink_exec(name, format(
    $q$do $d$ begin perform set_config('test.clock_offset', %L, false); end $d$$q$, offset_::text));
  perform extensions.dblink_exec(name, 'set lock_timeout = ''10s''');  -- a missing lock turns red, never hangs
  perform set_config('test.offset_' || name, offset_::text, false);
  perform set_config('test.pid_' || name,
    (select t.pid::text from extensions.dblink(name, 'select pg_backend_pid()') as t(pid int)), false);
  if uid is not null then
    perform extensions.dblink_exec(name, format(
      'set request.jwt.claims = %L',
      json_build_object('sub', uid, 'role', 'authenticated')::text));
    perform extensions.dblink_exec(name, 'set role authenticated');
  end if;
end
$f$;

-- Closes every connection the next races don't use. The database takes 100 at
-- most: left open, one more race would make this file fail.
create function pg_temp.hang_up(but text[]) returns void language sql as $f$
  select extensions.dblink_disconnect(c) from unnest(extensions.dblink_get_connections()) c where c <> all (array_prepend('setup', but))
$f$;

create function pg_temp.pid(name text) returns int language sql as $f$
  select current_setting('test.pid_' || name)::int
$f$;

-- The Beirut time the connection's clock reads right now.
create function pg_temp.worker_now(name text) returns timestamp language sql volatile as $f$
  select (clock_timestamp() + current_setting('test.offset_' || name)::interval) at time zone 'Asia/Beirut'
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

-- True once the connection's call is waiting for a lock that the connection
-- `by` holds (5 seconds at most): blocked, not merely slow (Codex #4 S4).
create function pg_temp.is_waiting(name text, by text) returns boolean language plpgsql as $f$
declare
  deadline timestamptz := clock_timestamp() + interval '5 seconds';
begin
  loop
    if pg_temp.pid(by) = any (pg_blocking_pids(pg_temp.pid(name))) then
      return true;
    end if;
    if clock_timestamp() > deadline or extensions.dblink_is_busy(name) = 0 then
      return false;
    end if;
    perform pg_sleep(0.02);
  end loop;
end
$f$;

-- True once the connection's call waits for any lock (5 seconds at most): for a
-- crowd, where each waits for the one before it and not for the first holder.
create function pg_temp.is_blocked(name text) returns boolean language plpgsql as $f$
declare
  deadline timestamptz := clock_timestamp() + interval '5 seconds';
begin
  while cardinality(pg_blocking_pids(pg_temp.pid(name))) = 0 loop
    if clock_timestamp() > deadline or extensions.dblink_is_busy(name) = 0 then
      return false;
    end if;
    perform pg_sleep(0.02);
  end loop;
  return true;
end
$f$;

-- The answer of the call sent on `name`: 'ok' or the error's message (e.g.
-- 'slot_not_available'), and for a booking call 'ok:<status>'; 'timeout' if
-- it hasn't finished within 10 seconds (Codex #4 S4).
create function pg_temp.result(name text) returns text language plpgsql as $f$
declare
  r   text;
  err text;
begin
  if not pg_temp.wait_all(array[name]) then
    return 'timeout';
  end if;
  select t.r into r from extensions.dblink_get_result(name, false) as t(r text);
  err := extensions.dblink_error_message(name);
  perform 1 from extensions.dblink_get_result(name, false) as t(r text);  -- end of the result
  if err <> 'OK' then
    return regexp_replace(split_part(err, E'\n', 1), '^ERROR:\s+', '');
  end if;
  if r ~ '^\{' then
    return 'ok:' || (r::jsonb ->> 'status');
  end if;
  if r ~ '^[0-9]+$' then
    return 'ok:' || r;  -- how many times a copy filled (Codex #4 S7)
  end if;
  return 'ok';
end
$f$;

-- The e-mails that wait about that student's appointments (docs/jobs-and-emails.md,
-- step 2): one for each real change, whoever came first.
create function pg_temp.mails(student int) returns text language sql as $f$
  select coalesce(string_agg(o.kind || case when o.state <> 'queued' then ' ' || o.state else '' end, ', ' order by b.date, b.start_time, o.kind), 'none')
    from private.outbox o join public.bookings b on b.id = o.booking_id
   where b.student_id = format('00000000-0000-4000-9000-0000000000%s', lpad(student::text, 2, '0'))::uuid
$f$;

create function pg_temp.exec(name text, query text) returns text language sql as $f$
  select extensions.dblink_exec(name, query)
$f$;

-- The fixtures, by their exact ids (Codex #4 S5): students
-- 00000000-0000-4000-9000-0000000000NN (01-80; 30 is a counselor account),
-- slots a9000000-0000-4000-8000-0000000000NN (01-60), the two in-person
-- request ids e9000000-0000-4000-8000-00000000000N, her clicks
-- c9000000-0000-4000-8000-NNNNNNNNNNNN (1-250). Her actions (races 20 and up) also open
-- slots with ids of their own on Thu 28 January, Tue 2 and Wed 3 of February and March 2027,
-- from 8 March to 2 April (races 33 and up, closed days too) and from 3 to 28
-- May (races 39 and up), days checked
-- to be empty before anything is committed (above).
create function pg_temp.cleanup_sql() returns text language sql as $f$
  select $q$
    delete from public.bookings
     where student_id in (select format('00000000-0000-4000-9000-0000000000%s', lpad(n::text, 2, '0'))::uuid
                            from generate_series(1, 80) n)
        or (student_id is null and request_id in ('e9000000-0000-4000-8000-000000000001',
                                                  'e9000000-0000-4000-8000-000000000002'))
        or (student_id is null and request_id in (select ('c9000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
                                                    from generate_series(1, 250) n));
    delete from public.slots
     where id in (select format('a9000000-0000-4000-8000-0000000000%s', lpad(n::text, 2, '0'))::uuid
                    from generate_series(1, 60) n)
        or date in ('2027-01-28', '2027-02-02', '2027-02-03', '2027-03-02', '2027-03-03')
        or date between '2027-03-08' and '2027-04-02'
        or date between '2027-05-03' and '2027-05-28';
    delete from private.days_off where day between '2027-05-03' and '2027-05-28' and source = 'closure' and holiday is null;  -- races 47 and 49 (checked above: none before)
    delete from private.closures where day between '2027-05-03' and '2027-05-28';
    delete from private.outbox where day between '2027-05-03' and '2027-05-28';  -- her lines about them (a student's e-mail goes with its booking)
    delete from private.days_closed where day between '2027-03-08' and '2027-04-02' or day between '2027-05-03' and '2027-05-28';
    delete from private.grid_requests
     where request_id in (select ('c9000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid from generate_series(1, 250) n);
    delete from private.config
     where allowed_domain = 'example.test' and counselor_notify_email = 'conseillere.course@example.test';
    delete from private.counselors where email in ('conseillere.course@example.test', 'eleve.course41@example.test',
                                                   'eleve.course42@example.test');
    delete from private.classes where name in ('Terminale Course', 'Seconde Course');
    delete from auth.users
     where id in (select format('00000000-0000-4000-9000-0000000000%s', lpad(n::text, 2, '0'))::uuid
                    from generate_series(1, 80) n);
  $q$
$f$;

-- --- Setup, committed ------------------------------------------------------------------

select pg_temp.open('setup', null, '2027-01-11 10:00');

-- One run at a time on one database (Codex #4 S5): a session lock, held by
-- the setup connection until it disconnects at the end.
do $$
begin
  if not (select t.got from extensions.dblink('setup', 'select pg_try_advisory_lock(41, 1)') as t(got boolean)) then
    raise exception '41_booking_races is already running on this database';
  end if;
end
$$;

select pg_temp.exec('setup', pg_temp.cleanup_sql());

-- Her settings as they are, put back at the end, and the usual ones meanwhile.
select slot_minutes as real_minutes, cutoff_time as real_cutoff, approval_mode as real_approval, updated_at as real_updated_at
  from public.settings \gset
select pg_temp.exec('setup', $q$ update public.settings set slot_minutes = 25, cutoff_time = '13:35', approval_mode = true $q$);

select pg_temp.exec('setup', $q$
  create or replace function private.now_moment()
  returns timestamptz
  language sql
  volatile
  set search_path = ''
  as $b$
    select clock_timestamp()
           + coalesce(nullif(current_setting('test.clock_offset', true), '')::interval, interval '0')
  $b$
$q$);

select pg_temp.exec('setup', $q$
  -- Accounts written past sign-in, its triggers switched off for this
  -- statement (50_sign_in tests them). 30: the counselor account of the
  -- counselor/class race.
  set session_replication_role = replica;
  insert into auth.users (id, email)
  select format('00000000-0000-4000-9000-0000000000%s', lpad(n::text, 2, '0'))::uuid,
         case when n = 30 then 'conseillere.course@example.test' else format('eleve.course%s@example.test', n) end
    from generate_series(1, 80) n;
  set session_replication_role = origin;
  insert into public.profiles (id, email, full_name, class_name, level, class_year)
  select format('00000000-0000-4000-9000-0000000000%s', lpad(n::text, 2, '0'))::uuid,
         format('eleve.course%s@example.test', n), format('Élève Course %s', n), 'Terminale B', 'terminale', '2026-2027'
    from generate_series(1, 80) n
   where n <> 30;
  insert into public.profiles (id, email, full_name)
  values ('00000000-0000-4000-9000-000000000030', 'conseillere.course@example.test', 'Conseillère Course');
  insert into private.counselors (email) values ('conseillere.course@example.test');
  insert into private.classes (name, level) values ('Terminale Course', 'terminale'), ('Seconde Course', 'seconde');
  insert into private.config (allowed_domain, counselor_notify_email, testers_only)
  select 'example.test', 'conseillere.course@example.test', false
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
    ('a9000000-0000-4000-8000-000000000014', '2027-01-19', '10:05', '10:30', 'open'),
    ('a9000000-0000-4000-8000-000000000017', '2027-01-13', '14:30', '14:55', 'open'),
    ('a9000000-0000-4000-8000-000000000020', '2027-01-14', '13:35', '14:00', 'open'),
    ('a9000000-0000-4000-8000-000000000021', '2027-01-14', '14:00', '14:25', 'open'),  -- the one after it
    ('a9000000-0000-4000-8000-000000000022', '2027-01-15', '13:35', '14:00', 'open'),
    ('a9000000-0000-4000-8000-000000000023', '2027-01-15', '14:00', '14:25', 'open'),  -- the one after it
    ('a9000000-0000-4000-8000-000000000024', '2027-01-19', '11:00', '11:25', 'open'),
    ('a9000000-0000-4000-8000-000000000025', '2027-01-19', '13:35', '14:00', 'open'),
    ('a9000000-0000-4000-8000-000000000059', '2027-01-19', '14:30', '14:55', 'open'),
    ('a9000000-0000-4000-8000-000000000026', '2027-01-20', '08:40', '09:05', 'open'),
    ('a9000000-0000-4000-8000-000000000027', '2027-01-20', '10:05', '10:30', 'open'),
    ('a9000000-0000-4000-8000-000000000028', '2027-01-20', '11:00', '11:25', 'open'),
    ('a9000000-0000-4000-8000-000000000029', '2027-01-20', '13:35', '14:00', 'open'),
    ('a9000000-0000-4000-8000-000000000030', '2027-01-21', '08:40', '09:05', 'open'),
    ('a9000000-0000-4000-8000-000000000031', '2027-01-21', '10:05', '10:30', 'open'),
    ('a9000000-0000-4000-8000-000000000032', '2027-01-21', '11:00', '11:25', 'open'),
    ('a9000000-0000-4000-8000-000000000033', '2027-01-21', '11:25', '11:50', 'open'),  -- the one after it
    ('a9000000-0000-4000-8000-000000000034', '2027-01-21', '13:35', '14:00', 'open'),
    ('a9000000-0000-4000-8000-000000000035', '2027-01-21', '14:00', '14:25', 'open'),  -- the one after it
    ('a9000000-0000-4000-8000-000000000036', '2027-01-22', '08:40', '09:05', 'open'),
    ('a9000000-0000-4000-8000-000000000037', '2027-01-22', '09:05', '09:30', 'open'),  -- the one after it
    ('a9000000-0000-4000-8000-000000000038', '2027-01-22', '10:05', '10:30', 'open'),
    ('a9000000-0000-4000-8000-000000000039', '2027-01-22', '11:00', '11:25', 'open'),
    ('a9000000-0000-4000-8000-000000000040', '2027-01-22', '13:35', '14:00', 'open'),
    ('a9000000-0000-4000-8000-000000000041', '2027-01-22', '14:30', '14:55', 'open'),
    -- races 28-32
    ('a9000000-0000-4000-8000-000000000042', '2027-01-25', '08:40', '09:05', 'open'),
    ('a9000000-0000-4000-8000-000000000043', '2027-01-26', '08:40', '09:05', 'open'),
    ('a9000000-0000-4000-8000-000000000044', '2027-01-26', '09:05', '09:30', 'open'),
    ('a9000000-0000-4000-8000-000000000045', '2027-01-26', '10:05', '10:30', 'open'),
    ('a9000000-0000-4000-8000-000000000046', '2027-01-26', '10:30', '10:55', 'open'),
    ('a9000000-0000-4000-8000-000000000047', '2027-01-26', '11:00', '11:25', 'open'),
    ('a9000000-0000-4000-8000-000000000048', '2027-01-26', '13:35', '14:00', 'open'),
    ('a9000000-0000-4000-8000-000000000049', '2027-01-26', '14:00', '14:25', 'open'),
    ('a9000000-0000-4000-8000-000000000050', '2027-01-26', '14:30', '14:55', 'open'),
    ('a9000000-0000-4000-8000-000000000051', '2027-01-27', '08:40', '09:05', 'open'),
    ('a9000000-0000-4000-8000-000000000052', '2027-01-27', '09:05', '09:30', 'open'),
    ('a9000000-0000-4000-8000-000000000053', '2027-01-28', '08:40', '09:05', 'open'),
    ('a9000000-0000-4000-8000-000000000054', '2027-01-28', '10:05', '10:30', 'open'),
    ('a9000000-0000-4000-8000-000000000055', '2027-01-29', '08:40', '09:05', 'open');

  -- Student 26 already holds Thursday 11:00 (for the cancellation races).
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
select ok(pg_temp.is_waiting('s02', 's01'), 'race 1: student 2, booking the same slot, waits for student 1 (the day lock)');
select pg_temp.exec('s01', 'commit');
select is(pg_temp.result('s02'), 'slot_not_available', 'race 1: once student 1 commits, student 2 is told the slot is taken');
select is((select count(*)::int from public.slot_holds where slot_id = 'a9000000-0000-4000-8000-000000000001'), 1,
  'race 1: one appointment on the slot');
select is(pg_temp.mails(1) || ' / ' || pg_temp.mails(2), 'request_sent / none', 'race 1: one e-mail, to the student who got it');

-- --- 2. Twenty students, one slot, at the same instant -------------------------------------

select pg_temp.open(format('m%s', n), format('00000000-0000-4000-9000-0000000000%s', lpad(n::text, 2, '0')), '2027-01-11 10:00')
  from generate_series(3, 22) n;
select pg_temp.open('h0', null, '2027-01-11 10:00');  -- holds the day until all twenty are there (Codex #4 S7)
select pg_temp.exec('h0', 'begin');
select pg_temp.exec('h0', $q$ do $d$ begin perform private.lock_day('2027-01-13'); end $d$ $q$);
select pg_temp.send(format('m%s', n),
         $q$ select public.book_slot('a9000000-0000-4000-8000-000000000002', 'sat', null, null, null, gen_random_uuid())::text $q$)
  from generate_series(3, 22) n;
select is((select count(*)::int from generate_series(3, 22) n where pg_temp.is_blocked('m' || n)), 20, 'race 2: all twenty wait together');
select pg_temp.exec('h0', 'commit');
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
select pg_temp.exec('h0', 'begin');  -- holds the student's profile until all five taps are there
select pg_temp.exec('h0', $q$ do $d$ begin perform 1 from public.profiles where id = '00000000-0000-4000-9000-000000000023' for update; end $d$ $q$);
select pg_temp.send(format('t%s', n),
         format($q$ select public.book_slot(%L, 'sat', null, null, null, gen_random_uuid())::text $q$,
                format('a9000000-0000-4000-8000-0000000000%s', lpad((n + 2)::text, 2, '0'))))
  from generate_series(1, 5) n;
select is((select count(*)::int from generate_series(1, 5) n where pg_temp.is_blocked('t' || n)), 5, 'race 3: all five wait together');
select pg_temp.exec('h0', 'commit');
create temporary table race3 as
  select n, pg_temp.result(format('t%s', n)) as answer from generate_series(1, 5) n;
select is((select count(*)::int from race3 where answer = 'ok:pending'), 1, 'race 3: one booking out of five at once');
select is((select count(*)::int from race3 where answer = 'one_booking_limit'), 4, 'race 3: the four others get one_booking_limit');
select is((select count(*)::int from public.bookings where student_id = '00000000-0000-4000-9000-000000000023'), 1,
  'race 3: the student holds one booking');
select is(pg_temp.mails(23), 'request_sent', 'race 3: and gets one e-mail');

-- --- 4. The same tap sent twice at once (a retry while the first still runs) -------------------

select pg_temp.hang_up('{}');
select pg_temp.open('r1', '00000000-0000-4000-9000-000000000024', '2027-01-11 10:00');
select pg_temp.open('r2', '00000000-0000-4000-9000-000000000024', '2027-01-11 10:00');
select pg_temp.exec('r1', 'begin');
select pg_temp.send('r1', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000008', 'sat', null, null, null, 'e9100000-0000-4000-8000-000000000001')::text $q$);
select is(pg_temp.result('r1'), 'ok:pending', 'race 4: the first copy books (not committed yet)');
select pg_temp.send('r2', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000008', 'sat', null, null, null, 'e9100000-0000-4000-8000-000000000001')::text $q$);
select ok(pg_temp.is_waiting('r2', 'r1'), 'race 4: the second copy waits for the first');
select pg_temp.exec('r1', 'commit');
select is(pg_temp.result('r2'), 'ok:pending', 'race 4: the second copy gets the same booking back, as a success');
select is((select count(*)::int from public.bookings where student_id = '00000000-0000-4000-9000-000000000024'), 1,
  'race 4: one booking');
select is(pg_temp.mails(24), 'request_sent', 'race 4: one e-mail');

-- --- 5. The clock is read after the wait (Codex #1, #4 S7) ------------------------------------

-- Someone holds Wednesday's day lock; student 25 confirms at 13:34:59.5 on
-- Monday and waits past 13:35, Wednesday's cutoff.
select pg_temp.open('h1', null, '2027-01-11 10:00');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-01-13'); end $d$ $q$);
select pg_temp.open('s25', '00000000-0000-4000-9000-000000000025', '2027-01-11 13:34:59.5');
select pg_temp.send('s25', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000009', 'sat', null, null, null, gen_random_uuid())::text $q$);
select ok(pg_temp.is_waiting('s25', 'h1'), 'race 5: a booking confirmed at 13:34:59.5 waits for the day');
select ok(pg_temp.worker_now('s25') < '2027-01-11 13:35', 'race 5: and it was already waiting before 13:35');
select pg_sleep(0.6);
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
select ok(pg_temp.is_waiting('s26', 'h1'), 'race 5: a free cancellation sent at 13:34:59.5 waits for the day');
select ok(pg_temp.worker_now('s26') < '2027-01-12 13:35', 'race 5: and it was already waiting before 13:35');
select pg_sleep(0.6);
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
select ok(pg_temp.is_waiting('s27', 'h1'), 'race 6: an online booking of a time she is recording waits for her');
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
select ok(pg_temp.is_waiting('h1', 's28'), 'race 6: her in-person record of the same time waits for the student');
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
select ok(pg_temp.is_waiting('w2', 'w1'), 'race 7: opening a 30-minute slot in an empty week waits while a 25-minute one is being opened');
select pg_temp.exec('w1', 'commit');
select is(pg_temp.result('w2'), 'bad_slot_time', 'race 7: the week keeps the first length: the 30-minute slot is refused');

-- --- 8. A counselor link against a class (the account lock, Codex #2 S2) ------------------------

select pg_temp.exec('w1', 'begin');
select pg_temp.exec('w1', $q$ update private.counselors set user_id = '00000000-0000-4000-9000-000000000030'
                              where email = 'conseillere.course@example.test' $q$);
select pg_temp.send('w2', $q$ update public.profiles set class_name = 'Terminale B', level = 'terminale', class_year = '2026-2027'
                               where id = '00000000-0000-4000-9000-000000000030' $q$);
select ok(pg_temp.is_waiting('w2', 'w1'), 'race 8: giving a class to an account being linked as a counselor waits');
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
select ok(pg_temp.is_waiting('w2', 'w1'), 'race 9: a second booking written for the same student waits (the trigger''s profile lock)');
select pg_temp.exec('w1', 'commit');
select is(pg_temp.result('w2'), 'one_booking_limit', 'race 9: then it is refused: one_booking_limit');
select is((select count(*)::int from public.bookings where student_id = '00000000-0000-4000-9000-000000000029'), 1,
  'race 9: the student holds one booking');

-- --- 10. A cancellation that waits past the session's start (Codex #4 B3) ---------------------
-- Someone outside the usual lock order holds the slot row of student 26's
-- session (Thursday 11:00). The student cancels late at 10:59:59.5, with a
-- reason, and waits for that row past 11:00: the session has started.

select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform 1 from public.slots where id = 'a9000000-0000-4000-8000-000000000010' for update; end $d$ $q$);
select pg_temp.open('s26b', '00000000-0000-4000-9000-000000000026', '2027-01-14 10:59:59.5');
select pg_temp.send('s26b', $q$ select public.cancel_my_booking('$q$ ||
  (select id::text from public.bookings where student_id = '00000000-0000-4000-9000-000000000026') ||
  $q$', 'malade')::text $q$);
select ok(pg_temp.is_waiting('s26b', 'h1'), 'race 10: a late cancellation sent at 10:59:59.5 waits for its slot');
select ok(pg_temp.worker_now('s26b') < '2027-01-14 11:00', 'race 10: and it was already waiting before 11:00');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('s26b'), 'session_started', 'race 10: it gets the slot after 11:00: session_started');

-- --- 11. A booking that waits for its slot row past the cutoff (Codex #4 S6) ------------------

select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform 1 from public.slots where id = 'a9000000-0000-4000-8000-000000000017' for update; end $d$ $q$);
select pg_temp.open('s31', '00000000-0000-4000-9000-000000000031', '2027-01-11 13:34:59.5');
select pg_temp.send('s31', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000017', 'sat', null, null, null, gen_random_uuid())::text $q$);
select ok(pg_temp.is_waiting('s31', 'h1'), 'race 11: a booking confirmed at 13:34:59.5 waits for its slot row');
select ok(pg_temp.worker_now('s31') < '2027-01-11 13:35', 'race 11: and it was already waiting before 13:35');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('s31'), 'day_closed', 'race 11: it gets the slot after 13:35: day_closed');

-- --- 12. A longer request and a booking of its next slot at once (Codex #4 S6) ---------------

-- The longer request first: the other booking still gets the next slot, and
-- the longer time becomes dropped.
select pg_temp.open('s32', '00000000-0000-4000-9000-000000000032', '2027-01-11 10:00');
select pg_temp.open('s33', '00000000-0000-4000-9000-000000000033', '2027-01-11 10:00');
select pg_temp.exec('s32', 'begin');
select pg_temp.send('s32', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000020', 'sat', null, 'dossier', null, gen_random_uuid())::text $q$);
select is(pg_temp.result('s32'), 'ok:pending', 'race 12: student 32 asks for 50 minutes on Thursday 13:35 (not committed yet)');
select pg_temp.send('s33', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000021', 'sat', null, null, null, gen_random_uuid())::text $q$);
select ok(pg_temp.is_waiting('s33', 's32'), 'race 12: student 33, booking 14:00, waits');
select pg_temp.exec('s32', 'commit');
select is(pg_temp.result('s33'), 'ok:pending', 'race 12: then books it');
select is((select long_status from public.bookings where student_id = '00000000-0000-4000-9000-000000000032'), 'dropped',
  'race 12: and student 32''s longer time is dropped');

-- The next slot first: the longer request is refused.
select pg_temp.open('s34', '00000000-0000-4000-9000-000000000034', '2027-01-11 10:00');
select pg_temp.open('s35', '00000000-0000-4000-9000-000000000035', '2027-01-11 10:00');
select pg_temp.exec('s34', 'begin');
select pg_temp.send('s34', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000023', 'sat', null, null, null, gen_random_uuid())::text $q$);
select is(pg_temp.result('s34'), 'ok:pending', 'race 12: student 34 books Friday 14:00 (not committed yet)');
select pg_temp.send('s35', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000022', 'sat', null, 'dossier', null, gen_random_uuid())::text $q$);
select ok(pg_temp.is_waiting('s35', 's34'), 'race 12: student 35, asking for 50 minutes on Friday 13:35, waits');
select pg_temp.exec('s34', 'commit');
select is(pg_temp.result('s35'), 'long_not_available', 'race 12: then is told the longer time isn''t possible');

-- --- 13. The maintenance switch against a booking (Codex #4 S2) ------------------------------

-- The switch first: a booking sent while it is being turned on waits, then is refused.
select pg_temp.exec('w1', 'begin');
select pg_temp.exec('w1', 'update private.config set maintenance = true');
select pg_temp.open('s36', '00000000-0000-4000-9000-000000000036', '2027-01-11 10:00');
select pg_temp.send('s36', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000024', 'sat', null, null, null, gen_random_uuid())::text $q$);
select ok(pg_temp.is_waiting('s36', 'w1'), 'race 13: a booking sent while the switch is being turned on waits');
select pg_temp.exec('w1', 'commit');
select is(pg_temp.result('s36'), 'maintenance', 'race 13: then is refused: maintenance');
select pg_temp.exec('setup', 'update private.config set maintenance = false');

-- The booking first (waiting for its day): the switch waits for it to finish.
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-01-19'); end $d$ $q$);
select pg_temp.open('s37', '00000000-0000-4000-9000-000000000037', '2027-01-11 10:00');
select pg_temp.send('s37', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000025', 'sat', null, null, null, gen_random_uuid())::text $q$);
select ok(pg_temp.is_waiting('s37', 'h1'), 'race 13: a booking waits for its day');
select pg_temp.send('w1', 'update private.config set maintenance = true');
select ok(pg_temp.is_waiting('w1', 's37'), 'race 13: turning the switch on waits for that booking');
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('s37'), 'ok:pending', 'race 13: the booking that started first goes through');
select is(pg_temp.result('w1'), 'ok', 'race 13: then the switch is on');
select pg_temp.exec('setup', 'update private.config set maintenance = false');

-- A tap sent again while the first still runs, and the switch between the two: the
-- student has the appointment, so the second answer must be that, not « maintenance ».
select pg_temp.open('s79', '00000000-0000-4000-9000-000000000079', '2027-01-11 10:00');
select pg_temp.open('s79b', '00000000-0000-4000-9000-000000000079', '2027-01-11 10:00');
select pg_temp.exec('s79', 'begin');
select pg_temp.send('s79', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000059', 'sat', null, null, null, 'e9100000-0000-4000-8000-000000000079')::text $q$);
select is(pg_temp.result('s79'), 'ok:pending', 'race 13: a student books (not committed yet)');
select pg_temp.send('w1', 'update private.config set maintenance = true');
select ok(pg_temp.is_waiting('w1', 's79'), 'race 13: turning the switch on waits for that booking');
select pg_temp.send('s79b', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000059', 'sat', null, null, null, 'e9100000-0000-4000-8000-000000000079')::text $q$);
select ok(pg_temp.is_blocked('s79b'), 'race 13: the same tap sent again waits too');
select pg_temp.exec('s79', 'commit');
select is(pg_temp.result('w1'), 'ok', 'race 13: the switch is on');
select is(pg_temp.result('s79b'), 'ok:pending', 'race 13: and the second tap gets the appointment, not « maintenance »');
select pg_temp.exec('setup', 'update private.config set maintenance = false');

-- --- 14. Two different classes picked at once (sign-in step, Codex #3) ---------------------------

select pg_temp.exec('setup', $q$ update public.profiles set class_name = null, level = null, class_year = null
                                  where id = '00000000-0000-4000-9000-000000000038' $q$);
select pg_temp.open('s38', '00000000-0000-4000-9000-000000000038', '2027-01-11 10:00');
select pg_temp.open('s38b', '00000000-0000-4000-9000-000000000038', '2027-01-11 10:00');
select pg_temp.exec('s38', 'begin');
select pg_temp.exec('s38', $q$ do $d$ begin perform public.choose_my_class('Seconde Course'); end $d$ $q$);
select pg_temp.send('s38b', $q$ select public.choose_my_class('Terminale Course')::text $q$);
select ok(pg_temp.is_waiting('s38b', 's38'), 'race 14: a second class picked from another tab waits for the first');
select pg_temp.exec('s38', 'commit');
select is(pg_temp.result('s38b'), 'class_already_set', 'race 14: then is refused: class_already_set');
select is((select class_name || '/' || level from public.profiles where id = '00000000-0000-4000-9000-000000000038'),
  'Seconde Course/seconde', 'race 14: the first class stays');

-- --- 15. As Supabase's own sign-in service (role supabase_auth_admin) -------------------------
-- The other files write accounts as the database owner. The service has far
-- fewer rights: deleting an account must still remove everything behind it,
-- and creating one must still make the profile.

select extensions.dblink_connect('auth', format('host=%s port=%s dbname=%s user=supabase_auth_admin password=postgres',
                                                host(inet_server_addr()), inet_server_port(), current_database()));
select is((select t.u from extensions.dblink('auth', 'select current_user::text') as t(u text)), 'supabase_auth_admin',
  'service 15: connected as the sign-in service');
select is((select count(*)::int from public.slot_holds h join public.bookings b on b.id = h.booking_id
            where b.student_id = '00000000-0000-4000-9000-000000000034'), 1, 'service 15: student 34 holds a slot');
create function pg_temp.auth_clock(at timestamp) returns text language sql as $f$
  select pg_temp.exec('auth', format('do $d$ begin perform set_config(''test.clock_offset'', %L, false); end $d$',
                                     ((at at time zone 'Asia/Beirut') - clock_timestamp())::text))
$f$;
select pg_temp.auth_clock('2027-01-11 10:00');
select throws_ok($t$ select pg_temp.exec('auth', $q$ delete from auth.users where id = '00000000-0000-4000-9000-000000000034' $q$) $t$,
  'P0001', 'has_appointment', 'service 15: it can''t delete the account of a student whose appointment is to come');
select pg_temp.auth_clock('2027-01-15 14:25');
select lives_ok($t$ select pg_temp.exec('auth', $q$ delete from auth.users where id = '00000000-0000-4000-9000-000000000034' $q$) $t$,
  'service 15: once the appointment is over, it can');
select pg_temp.auth_clock('2027-01-11 10:00');
select ok(
  not exists (select 1 from public.profiles where id = '00000000-0000-4000-9000-000000000034')
  and not exists (select 1 from public.bookings where student_id = '00000000-0000-4000-9000-000000000034')
  and not exists (select 1 from public.slot_holds where slot_id = 'a9000000-0000-4000-8000-000000000023'),
  'service 15: the profile, the booking and its hold are gone (the slot is free again)');
select lives_ok($t$ select pg_temp.exec('auth', $q$
  insert into auth.users (id, email, raw_app_meta_data, raw_user_meta_data)
  values ('00000000-0000-4000-9000-000000000034', 'eleve.course34@example.test', '{"provider": "google", "providers": ["google"]}',
          '{"full_name": "Élève Course 34", "email_verified": true, "picture": "https://photo.example.test/a.jpg", "custom_claims": {"hd": "example.test"}}') $q$) $t$,
  'service 15: it can create an account');
select is((select full_name || '/' || email from public.profiles where id = '00000000-0000-4000-9000-000000000034'),
  'Élève Course 34/eleve.course34@example.test', 'service 15: and the account has its profile');
-- What the service does next, and again at every later sign-in.
select is((select t.a from extensions.dblink('auth', $q$ select private.before_user_created(
             '{"user": {"email": "eleve.course99@example.test", "app_metadata": {"provider": "google"},
               "user_metadata": {"email_verified": true, "custom_claims": {"hd": "example.test"}}}}')::text $q$) as t(a text)), '{}',
  'service 15: it can call the hook');
select lives_ok($t$ select pg_temp.exec('auth', $q$
  insert into auth.identities (user_id, provider, provider_id, identity_data)
  values ('00000000-0000-4000-9000-000000000034', 'google', 'g-course34',
          '{"sub": "g-course34", "email": "eleve.course34@example.test", "email_verified": true, "custom_claims": {"hd": "example.test"}}') $q$) $t$,
  'service 15: it can attach the Google account');
select lives_ok($t$ select pg_temp.exec('auth', $q$
  update auth.identities set last_sign_in_at = now(), identity_data = identity_data || '{"picture": "x"}'
   where user_id = '00000000-0000-4000-9000-000000000034' $q$) $t$,
  'service 15: it can update the Google account at a later sign-in');
select lives_ok($t$ select pg_temp.exec('auth', $q$
  update auth.users set last_sign_in_at = now(), raw_user_meta_data = '{"picture": "x"}'
   where id = '00000000-0000-4000-9000-000000000034' $q$) $t$,
  'service 15: and the account itself');
-- "No error" could also mean "no row": look at what was written.
select ok((select i.last_sign_in_at is not null and u.last_sign_in_at is not null
                  and i.identity_data ->> 'email' = 'eleve.course34@example.test' and not i.identity_data ? 'picture'
                  and u.raw_user_meta_data = '{"full_name": "Élève Course 34"}'
             from auth.users u join auth.identities i on i.user_id = u.id
            where u.id = '00000000-0000-4000-9000-000000000034'),
  'service 15: both were written, without the photo');
select lives_ok($t$ select pg_temp.exec('auth', $q$
  insert into auth.audit_log_entries (id, payload) values ('00000000-0000-4000-9000-0000000000a1', '{}') $q$) $t$,
  'service 15: writing to the audit table is no error');
select is_empty($$ select 1 from auth.audit_log_entries where id = '00000000-0000-4000-9000-0000000000a1' $$,
  'service 15: but nothing is kept');
select throws_ok($t$ select * from extensions.dblink('auth', 'select count(*) from private.counselors') as t(n int) $t$,
  '42501', null, 'service 15: it can''t read the counselor accounts');

-- --- 16. Becoming a counselor account against a booking (Codex #3 B3) -------------------------
-- Students 41 and 42 have signed in; then their addresses are stored as a
-- counselor's, so their next Google sign-in would give the role.

select set_config('test.pid_auth', (select t.pid::text from extensions.dblink('auth', 'select pg_backend_pid()') as t(pid int)), false);
create function pg_temp.google_sign_in(n int) returns text language sql as $f$
  select format($q$ insert into auth.identities (user_id, provider, provider_id, identity_data)
                    values ('00000000-0000-4000-9000-0000000000%1$s', 'google', 'g-course%1$s',
                            '{"email": "eleve.course%1$s@example.test", "email_verified": true, "custom_claims": {"hd": "example.test"}}')
                 $q$, n)
$f$;
create function pg_temp.sign_in_again(n int) returns text language sql as $f$
  select format($q$ update auth.identities set updated_at = clock_timestamp() where user_id = '00000000-0000-4000-9000-0000000000%s' $q$, n)
$f$;
select pg_temp.exec('auth', pg_temp.google_sign_in(n)) from unnest(array[41, 42]) n;
select pg_temp.exec('setup', $q$ insert into private.counselors (email) values ('eleve.course41@example.test'), ('eleve.course42@example.test') $q$);

-- The booking first: the sign-in waits, sees the appointment, gives no role.
select pg_temp.open('s41', '00000000-0000-4000-9000-000000000041', '2027-01-11 10:00');
select pg_temp.exec('s41', 'begin');
select pg_temp.send('s41', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000026', 'sat', null, null, null, gen_random_uuid())::text $q$);
select is(pg_temp.result('s41'), 'ok:pending', 'race 16: account 41 books (not committed yet)');
select pg_temp.send('auth', pg_temp.sign_in_again(41));
select ok(pg_temp.is_waiting('auth', 's41'), 'race 16: its sign-in, which would make it a counselor''s, waits');
select pg_temp.exec('s41', 'commit');
select is(pg_temp.result('auth'), 'ok', 'race 16: the sign-in works');
select is((select state from private.counselor_accounts() where address = 'eleve.course41@example.test'), 'has_appointment',
  'race 16: but gives no role: the appointment can still be cancelled');

-- The sign-in first: the booking waits, then is refused.
select pg_temp.open('s42', '00000000-0000-4000-9000-000000000042', '2027-01-11 10:00');
select pg_temp.exec('auth', 'begin');
select pg_temp.exec('auth', pg_temp.sign_in_again(42));
select pg_temp.send('s42', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000027', 'sat', null, null, null, gen_random_uuid())::text $q$);
select ok(pg_temp.is_waiting('s42', 'auth'), 'race 16: account 42''s booking waits for the sign-in that makes it a counselor''s');
select pg_temp.exec('auth', 'commit');
select is(pg_temp.result('s42'), 'not_a_student', 'race 16: then is refused');
select is((select state from private.counselor_accounts() where address = 'eleve.course42@example.test'), 'linked', 'race 16: account 42 is linked');

-- --- 17. Two Google accounts attached to one account at once (Codex #3 S3) --------------------

select extensions.dblink_connect('auth2', format('host=%s port=%s dbname=%s user=supabase_auth_admin password=postgres',
                                                 host(inet_server_addr()), inet_server_port(), current_database()));
select set_config('test.pid_auth2', (select t.pid::text from extensions.dblink('auth2', 'select pg_backend_pid()') as t(pid int)), false);
select pg_temp.exec('auth', 'begin');
select pg_temp.exec('auth', pg_temp.google_sign_in(43));
select pg_temp.send('auth2', replace(pg_temp.google_sign_in(43), 'g-course43', 'g-autre43'));
select ok(pg_temp.is_waiting('auth2', 'auth'), 'race 17: a second Google account for the same account waits');
select pg_temp.exec('auth', 'commit');
select is(pg_temp.result('auth2'), 'account_conflict', 'race 17: then is refused: account_conflict');

-- --- 18. A class picked just before midnight on the last school day (Codex #3 S11) ------------

select pg_temp.exec('setup', $q$ update public.profiles set class_name = null, level = null, class_year = null
                                  where id = '00000000-0000-4000-9000-000000000044' $q$);
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform 1 from public.profiles where id = '00000000-0000-4000-9000-000000000044' for update; end $d$ $q$);
select pg_temp.open('s44', '00000000-0000-4000-9000-000000000044',
  (select last_day + time '23:59:59.5' from private.school_years where name = '2026-2027'));
select pg_temp.send('s44', $q$ select public.choose_my_class('Terminale Course')::text $q$);
select ok(pg_temp.is_waiting('s44', 'h1'), 'race 18: a class picked at 23:59:59.5 on the last school day waits for its profile');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('s44'), 'no_school_year', 'race 18: it gets it after midnight: no_school_year');

-- --- 19. Deleting an account while it books (Codex #3 B4) --------------------------------------

select pg_temp.open('s45', '00000000-0000-4000-9000-000000000045', '2027-01-11 10:00');
select pg_temp.exec('s45', 'begin');
select pg_temp.send('s45', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000028', 'sat', null, null, null, gen_random_uuid())::text $q$);
select is(pg_temp.result('s45'), 'ok:pending', 'race 19: student 45 books (not committed yet)');
select pg_temp.send('w1', $q$ select private.delete_account('eleve.course45@example.test') $q$);
select ok(pg_temp.is_waiting('w1', 's45'), 'race 19: deleting the account waits');
select pg_temp.exec('s45', 'commit');
select is(pg_temp.result('w1'), 'has_appointment', 'race 19: then is refused: the appointment stays');
-- The same without delete_account (the dashboard's button).
select pg_temp.open('s46', '00000000-0000-4000-9000-000000000046', '2027-01-11 10:00');
select pg_temp.exec('s46', 'begin');
select pg_temp.send('s46', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000029', 'sat', null, null, null, gen_random_uuid())::text $q$);
select is(pg_temp.result('s46'), 'ok:pending', 'race 19: student 46 books (not committed yet)');
select pg_temp.send('auth', $q$ delete from auth.users where id = '00000000-0000-4000-9000-000000000046' $q$);
select ok(pg_temp.is_waiting('auth', 's46'), 'race 19: deleting the account directly waits too');
select pg_temp.exec('s46', 'commit');
select is(pg_temp.result('auth'), 'has_appointment', 'race 19: and is refused');

-- --- Her actions against a student, or against herself (races 20 and up) ----------------------
-- c1 and c2: her account (30, linked in race 8) signed in on two devices.
-- `pend` books past book_slot, so a race can start from a known state.

select pg_temp.hang_up(array['h1', 'w1']);
select pg_temp.open('c1', '00000000-0000-4000-9000-000000000030', '2027-01-11 10:00');
select pg_temp.open('c2', '00000000-0000-4000-9000-000000000030', '2027-01-11 10:00');

-- Race 19 again, with her cancellation: whichever moment the deletion falls on, it
-- is refused, so the « annulé » isn't erased with the account.
select pg_temp.exec('c1', 'begin');
select pg_temp.send('c1', format($q$ select public.cancel_booking(%L, false)::text $q$,
  (select id from public.bookings where student_id = '00000000-0000-4000-9000-000000000045')));
select is(pg_temp.result('c1'), 'ok:cancelled', 'race 19: she cancels student 45 (not committed yet)');
select pg_temp.send('w1', $q$ select private.delete_account('eleve.course45@example.test') $q$);
select is(pg_temp.result('w1'), 'has_appointment', 'race 19: deleting the account still sees the appointment');
select pg_temp.exec('c1', 'commit');
select pg_temp.send('w1', $q$ select private.delete_account('eleve.course45@example.test') $q$);
select is(pg_temp.result('w1'), 'email_waiting', 'race 19: then the e-mail that must leave');
select is(pg_temp.mails(45), 'booking_cancelled', 'race 19: which still waits');

create function pg_temp.pend(student int, slot int, long text) returns text language sql as $f$
  select pg_temp.exec('setup', format($q$
    with b as (
      insert into public.bookings (id, student_id, slot_id, date, start_time, end_time, topic, status, long_status, long_reason, request_id)
      select 'b9000000-0000-4000-8000-0000000000%1$s', '00000000-0000-4000-9000-0000000000%1$s', s.id, s.date, s.start_time,
             s.end_time, 'sat', 'pending', %3$L, %4$L, gen_random_uuid()
        from public.slots s where s.id = 'a9000000-0000-4000-8000-0000000000%2$s'
      returning id, slot_id)
    insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
  $q$, student, slot, long, case when long is not null then 'dossier' end))
$f$;
create function pg_temp.state(student int) returns text language sql as $f$
  select concat_ws(' ', b.status, b.long_status, 'by=' || b.cancelled_by,
                   'holds=' || (select count(*) from public.slot_holds h where h.booking_id = b.id))
    from public.bookings b where b.id = ('b9000000-0000-4000-8000-0000000000' || student)::uuid
$f$;

-- --- 20. She closes a time while a student books it ---------------------------------------------

select pg_temp.open('s47', '00000000-0000-4000-9000-000000000047', '2027-01-11 10:00');
select pg_temp.exec('c1', 'begin');
select pg_temp.send('c1', $q$ select public.set_cell('2027-01-21', '08:40', 'none', 'c9000000-0000-4000-8000-000000000001')::text $q$);
select is(pg_temp.result('c1'), 'ok', 'race 20: she closes Thursday 08:40 (not committed yet)');
select pg_temp.send('s47', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000030', 'sat', null, null, null, gen_random_uuid())::text $q$);
select ok(pg_temp.is_waiting('s47', 'c1'), 'race 20: student 47, booking it, waits for her');
select pg_temp.exec('c1', 'commit');
select is(pg_temp.result('s47'), 'slot_not_available', 'race 20: then is told it is not available');

select pg_temp.exec('s47', 'begin');
select pg_temp.send('s47', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000031', 'sat', null, null, null, gen_random_uuid())::text $q$);
select is(pg_temp.result('s47'), 'ok:pending', 'race 20: student 47 books Thursday 10:05 (not committed yet)');
select pg_temp.send('c1', $q$ select public.set_cell('2027-01-21', '10:05', 'protected', 'c9000000-0000-4000-8000-000000000002')::text $q$);
select ok(pg_temp.is_waiting('c1', 's47'), 'race 20: she protects it, and waits for the student');
select pg_temp.exec('s47', 'commit');
select is(pg_temp.result('c1'), 'cell_has_booking', 'race 20: then is told it holds an appointment');

-- --- 21. She gives 50 minutes while a student books the next slot ---------------------------------

select pg_temp.open('s50', '00000000-0000-4000-9000-000000000050', '2027-01-11 10:00');
select pg_temp.pend(49, 32, 'requested');
select pg_temp.exec('c1', 'begin');
select pg_temp.send('c1', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000049', 'accept_long')::text $q$);
select is(pg_temp.result('c1'), 'ok:confirmed', 'race 21: she gives student 49 50 minutes (not committed yet)');
select pg_temp.send('s50', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000033', 'sat', null, null, null, gen_random_uuid())::text $q$);
select ok(pg_temp.is_waiting('s50', 'c1'), 'race 21: student 50, booking the second slot, waits for her');
select pg_temp.exec('c1', 'commit');
select is(pg_temp.result('s50'), 'slot_not_available', 'race 21: then is told it is taken');
select is(pg_temp.state(49), 'confirmed granted holds=2', 'race 21: student 49 has both slots');

select pg_temp.pend(51, 34, 'requested');
select pg_temp.exec('s50', 'begin');
select pg_temp.send('s50', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000035', 'sat', null, null, null, gen_random_uuid())::text $q$);
select is(pg_temp.result('s50'), 'ok:pending', 'race 21: this time student 50 books the second slot first (not committed yet)');
select pg_temp.send('c1', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000051', 'accept_long')::text $q$);
select ok(pg_temp.is_waiting('c1', 's50'), 'race 21: she gives student 51 50 minutes, and waits');
select pg_temp.exec('s50', 'commit');
select is(pg_temp.result('c1'), 'not_requested', 'race 21: then learns the longer time is gone');
select is(pg_temp.state(51), 'pending dropped holds=1', 'race 21: student 51''s request still waits, at 25 minutes');

-- --- 22. She answers the same request on two devices -------------------------------------------------

select pg_temp.pend(52, 36, 'requested');
select pg_temp.exec('c1', 'begin');
select pg_temp.send('c1', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000052', 'accept_long')::text $q$);
select is(pg_temp.result('c1'), 'ok:confirmed', 'race 22: « 50 min » on one device (not committed yet)');
select pg_temp.send('c2', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000052', 'accept_long')::text $q$);
select ok(pg_temp.is_waiting('c2', 'c1'), 'race 22: the same on the other device waits');
select pg_temp.exec('c1', 'commit');
select is(pg_temp.result('c2'), 'ok:confirmed', 'race 22: then succeeds, nothing more to do');
select is(pg_temp.state(52), 'confirmed granted holds=2', 'race 22: one appointment on two slots');
select is(pg_temp.mails(52), 'request_accepted', 'race 22: one e-mail');

select pg_temp.pend(53, 38, null);
select pg_temp.exec('c1', 'begin');
select pg_temp.send('c1', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000053', 'accept')::text $q$);
select is(pg_temp.result('c1'), 'ok:confirmed', 'race 22: « Accepter » on one device (not committed yet)');
select pg_temp.send('c2', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000053', 'refuse')::text $q$);
select ok(pg_temp.is_waiting('c2', 'c1'), 'race 22: « Refuser » on the other waits');
select pg_temp.exec('c1', 'commit');
select is(pg_temp.result('c2'), 'already_answered', 'race 22: then is told it was already answered');
select is(pg_temp.state(53), 'confirmed holds=1', 'race 22: the first answer stands');
select is(pg_temp.mails(53), 'request_accepted', 'race 22: and is the only e-mail');

-- --- 23. She and the student cancel the same booking --------------------------------------------------

select pg_temp.pend(54, 39, null);
select pg_temp.open('s54', '00000000-0000-4000-9000-000000000054', '2027-01-11 10:00');
select pg_temp.exec('s54', 'begin');
select pg_temp.send('s54', $q$ select public.cancel_my_booking('b9000000-0000-4000-8000-000000000054', null)::text $q$);
select is(pg_temp.result('s54'), 'ok:cancelled', 'race 23: student 54 cancels (not committed yet)');
select pg_temp.send('c1', $q$ select public.cancel_booking('b9000000-0000-4000-8000-000000000054', true)::text $q$);
select ok(pg_temp.is_waiting('c1', 's54'), 'race 23: she cancels it too, and waits');
select pg_temp.exec('s54', 'commit');
select is(pg_temp.result('c1'), 'ok:cancelled', 'race 23: then gets it back already cancelled');
select is(pg_temp.state(54), 'cancelled by=student holds=0', 'race 23: one cancellation, the student''s');
select is(pg_temp.mails(54), 'none', 'race 23: so no e-mail says she cancelled');
select is((select count(*)::int from public.slots where id = 'a9000000-0000-4000-8000-000000000039'), 1,
  'race 23: the slot the student freed stays open');

-- --- 24. An answer that waits past the cutoff, a cancellation past the session's start -----------------

-- Friday 22 closes on Wednesday 20 at 13:35.
select pg_temp.pend(55, 40, null);
select pg_temp.open('c3', '00000000-0000-4000-9000-000000000030', '2027-01-20 13:34:59.5');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-01-22'); end $d$ $q$);
select pg_temp.send('c3', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000055', 'refuse')::text $q$);
select ok(pg_temp.is_waiting('c3', 'h1'), 'race 24: « Refuser » sent at 13:34:59.5 waits for the day');
select ok(pg_temp.worker_now('c3') < '2027-01-20 13:35', 'race 24: and it was already waiting before 13:35');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('c3'), 'request_expired', 'race 24: it gets the day after the cutoff: request_expired');

select pg_temp.open('c4', '00000000-0000-4000-9000-000000000030', '2027-01-22 13:34:59.5');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform 1 from public.slots where id = 'a9000000-0000-4000-8000-000000000040' for update; end $d$ $q$);
select pg_temp.send('c4', $q$ select public.cancel_booking('b9000000-0000-4000-8000-000000000055', true)::text $q$);
select ok(pg_temp.is_waiting('c4', 'h1'), 'race 24: a cancellation sent half a second before the session waits for its slot');
select ok(pg_temp.worker_now('c4') < '2027-01-22 13:35', 'race 24: and it was already waiting before the session');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('c4'), 'session_started', 'race 24: it gets it after the start: session_started');

-- --- 25. The same empty time opened on two devices, and two days of an empty week ------------------------

select pg_temp.exec('c1', 'begin');
select pg_temp.send('c1', $q$ select public.set_cell('2027-02-02', '08:40', 'open', 'c9000000-0000-4000-8000-000000000003')::text $q$);
select is(pg_temp.result('c1'), 'ok', 'race 25: she opens Tuesday 2 February 08:40 (not committed yet)');
select pg_temp.send('c2', $q$ select public.open_day('2027-02-02', 'c9000000-0000-4000-8000-000000000006')::text $q$);
select ok(pg_temp.is_waiting('c2', 'c1'), 'race 25: opening the whole day on the other device waits');
select pg_temp.exec('c1', 'commit');
select is(pg_temp.result('c2'), 'ok', 'race 25: then fills only what is still empty, with no raw error');
select is((select count(*)::int from public.slots where date = '2027-02-02' and start_time = '08:40'), 1,
  'race 25: one slot at 08:40');
select pg_temp.exec('c1', 'begin');
select pg_temp.send('c1', $q$ select public.close_day('2027-02-02', 'c9000000-0000-4000-8000-000000000007')::text $q$);
select is(pg_temp.result('c1'), 'ok', 'race 25: she closes Tuesday (not committed yet)');
select pg_temp.send('c2', $q$ select public.open_day('2027-02-03', 'c9000000-0000-4000-8000-000000000008')::text $q$);
select is(pg_temp.result('c2'), 'ok', 'race 25: another day of the week doesn''t wait for it');
select pg_temp.exec('c1', 'commit');

-- An empty week being given another slot length: she gets that length, not an error.
select pg_temp.exec('w1', 'begin');
select pg_temp.exec('w1', $q$ insert into public.slots (date, start_time, end_time, kind)
                              values ('2027-03-02', '08:40', '09:10', 'open') $q$);
select pg_temp.send('c1', $q$ select public.open_day('2027-03-03', 'c9000000-0000-4000-8000-000000000009')::text $q$);
select ok(pg_temp.is_waiting('c1', 'w1'), 'race 25: opening a day of a week whose first slot is being written waits');
select pg_temp.exec('w1', 'commit');
select is(pg_temp.result('c1'), 'ok', 'race 25: then opens it');
select is((select max(end_time - start_time) from public.slots where date = '2027-03-03'), interval '30 minutes',
  'race 25: at the length the week got (30 minutes, not her setting''s 25)');

-- A change to her grid that waits for the day past midnight.
select pg_temp.open('c5', '00000000-0000-4000-9000-000000000030', '2027-02-02 23:59:59.5');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-02-02'); end $d$ $q$);
select pg_temp.send('c5', $q$ select public.set_cell('2027-02-02', '08:40', 'open', 'c9000000-0000-4000-8000-000000000004')::text $q$);
select ok(pg_temp.is_waiting('c5', 'h1'), 'race 25: a time opened half a second before midnight waits for the day');
select ok(pg_temp.worker_now('c5') < '2027-02-03 00:00', 'race 25: and it was already waiting before midnight');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('c5'), 'day_past', 'race 25: it gets the day after midnight: day_past');

-- --- 26. Her settings being changed --------------------------------------------------------------------
-- (update_settings, the next step, holds the settings row for itself: her
-- other actions wait for it.)

select pg_temp.pend(56, 41, null);
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform 1 from public.settings for update; end $d$ $q$);
select pg_temp.send('c1', $q$ select public.set_cell('2027-02-02', '09:05', 'open', 'c9000000-0000-4000-8000-000000000005')::text $q$);
select ok(pg_temp.is_waiting('c1', 'h1'), 'race 26: a change to her grid waits for her settings');
select pg_temp.send('c2', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000056', 'refuse')::text $q$);
select ok(pg_temp.is_waiting('c2', 'h1'), 'race 26: and so does an answer');
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('c1'), 'ok', 'race 26: then the time is opened');
select is(pg_temp.result('c2'), 'ok:refused', 'race 26: and the request answered');

-- --- 27. She closes the whole day while a student books in it -------------------------------------------

select pg_temp.open('s48', '00000000-0000-4000-9000-000000000048', '2027-01-11 10:00');
select pg_temp.exec('s48', 'begin');
select pg_temp.send('s48', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000041', 'sat', null, null, null, gen_random_uuid())::text $q$);
select is(pg_temp.result('s48'), 'ok:pending', 'race 27: student 48 books Friday 14:30 (not committed yet)');
select pg_temp.send('c1', $q$ select public.close_day('2027-01-22', 'c9000000-0000-4000-8000-000000000010')::text $q$);
select ok(pg_temp.is_waiting('c1', 's48'), 'race 27: she closes Friday, and waits for the student');
select pg_temp.exec('s48', 'commit');
select is(pg_temp.result('c1'), 'ok', 'race 27: then the day closes');
select is(
  (select string_agg(to_char(start_time, 'HH24:MI'), ' ' order by start_time) from public.slots where date = '2027-01-22'),
  '08:40 09:05 10:05 13:35 14:30', 'race 27: the booked times stay, this student''s included; only the free one (11:00) is gone');

-- --- 28. She closes the whole day before a student books in it ------------------------------------------

select pg_temp.open('s61', '00000000-0000-4000-9000-000000000061', '2027-01-11 10:00');
select pg_temp.exec('c1', 'begin');
select pg_temp.send('c1', $q$ select public.close_day('2027-01-25', 'c9000000-0000-4000-8000-000000000011')::text $q$);
select is(pg_temp.result('c1'), 'ok', 'race 28: she closes Monday 25 (not committed yet)');
select pg_temp.send('s61', $q$ select public.book_slot('a9000000-0000-4000-8000-000000000042', 'sat', null, null, null, gen_random_uuid())::text $q$);
select ok(pg_temp.is_waiting('s61', 'c1'), 'race 28: student 61, booking in it, waits for her');
select pg_temp.exec('c1', 'commit');
select is(pg_temp.result('s61'), 'slot_not_available', 'race 28: then is told it is not available');
select is((select count(*)::int from public.bookings where student_id = '00000000-0000-4000-9000-000000000061'), 0,
  'race 28: no booking is left');

-- --- 29. She answers a request while the student cancels it (Codex #4 S6) ----------------------------------

select pg_temp.open('s62', '00000000-0000-4000-9000-000000000062', '2027-01-11 10:00');
select pg_temp.pend(62, 43, 'requested');
select pg_temp.exec('c1', 'begin');
select pg_temp.send('c1', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000062', 'accept_long')::text $q$);
select is(pg_temp.result('c1'), 'ok:confirmed', 'race 29: she gives student 62 50 minutes (not committed yet)');
select pg_temp.send('s62', $q$ select public.cancel_my_booking('b9000000-0000-4000-8000-000000000062', null)::text $q$);
select ok(pg_temp.is_waiting('s62', 'c1'), 'race 29: student 62, cancelling, waits for her');
select pg_temp.exec('c1', 'commit');
select is(pg_temp.result('s62'), 'ok:cancelled', 'race 29: then cancels the whole appointment');
select is(pg_temp.state(62), 'cancelled granted by=student holds=0', 'race 29: nothing is held any more');
select is(pg_temp.mails(62), 'none', 'race 29: « acceptée » is taken back');
select is((select count(*)::int from public.slots s where s.id in ('a9000000-0000-4000-8000-000000000043', 'a9000000-0000-4000-8000-000000000044') and s.kind = 'open' and not exists (select 1 from public.slot_holds h where h.slot_id = s.id)), 2, 'race 29: both slots are free again');

select pg_temp.open('s63', '00000000-0000-4000-9000-000000000063', '2027-01-11 10:00');
select pg_temp.pend(63, 45, 'requested');
select pg_temp.exec('s63', 'begin');
select pg_temp.send('s63', $q$ select public.cancel_my_booking('b9000000-0000-4000-8000-000000000063', null)::text $q$);
select is(pg_temp.result('s63'), 'ok:cancelled', 'race 29: student 63 cancels first (not committed yet)');
select pg_temp.send('c1', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000063', 'accept_long')::text $q$);
select ok(pg_temp.is_waiting('c1', 's63'), 'race 29: she gives them 50 minutes, and waits');
select pg_temp.exec('s63', 'commit');
select is(pg_temp.result('c1'), 'already_answered', 'race 29: then learns there is nothing left to answer');
select is(pg_temp.state(63), 'cancelled dropped by=student holds=0', 'race 29: the cancellation stands');
select is(pg_temp.mails(63), 'none', 'race 29: no e-mail');
select is((select count(*)::int from public.slots s where s.id in ('a9000000-0000-4000-8000-000000000045', 'a9000000-0000-4000-8000-000000000046') and s.kind = 'open' and not exists (select 1 from public.slot_holds h where h.slot_id = s.id)), 2, 'race 29: neither slot is held');

select pg_temp.open('s64', '00000000-0000-4000-9000-000000000064', '2027-01-11 10:00');
select pg_temp.pend(64, 47, null);
select pg_temp.exec('c1', 'begin');
select pg_temp.send('c1', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000064', 'refuse')::text $q$);
select is(pg_temp.result('c1'), 'ok:refused', 'race 29: she refuses student 64 (not committed yet)');
select pg_temp.send('s64', $q$ select public.cancel_my_booking('b9000000-0000-4000-8000-000000000064', null)::text $q$);
select ok(pg_temp.is_waiting('s64', 'c1'), 'race 29: student 64, cancelling, waits for her');
select pg_temp.exec('c1', 'commit');
select is(pg_temp.result('s64'), 'ok:refused', 'race 29: then is told it was refused, nothing cancelled');
select is(pg_temp.state(64), 'refused holds=0', 'race 29: one outcome: refused');
select is(pg_temp.mails(64), 'request_refused', 'race 29: one e-mail');

select pg_temp.open('s65', '00000000-0000-4000-9000-000000000065', '2027-01-11 10:00');
select pg_temp.pend(65, 48, null);
select pg_temp.exec('s65', 'begin');
select pg_temp.send('s65', $q$ select public.cancel_my_booking('b9000000-0000-4000-8000-000000000065', null)::text $q$);
select is(pg_temp.result('s65'), 'ok:cancelled', 'race 29: student 65 cancels first (not committed yet)');
select pg_temp.send('c1', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000065', 'refuse')::text $q$);
select ok(pg_temp.is_waiting('c1', 's65'), 'race 29: she refuses, and waits');
select pg_temp.exec('s65', 'commit');
select is(pg_temp.result('c1'), 'already_answered', 'race 29: then learns it is already over');
select is(pg_temp.state(65), 'cancelled by=student holds=0', 'race 29: one outcome: cancelled by the student');
select is(pg_temp.mails(65), 'none', 'race 29: no e-mail');

-- --- 30. She cancels on two devices, with two choices for the slot: the first one counts -------------------

select pg_temp.pend(66, 49, null);
select pg_temp.exec('c1', 'begin');
select pg_temp.send('c1', $q$ select public.cancel_booking('b9000000-0000-4000-8000-000000000066', false)::text $q$);
select is(pg_temp.result('c1'), 'ok:cancelled', 'race 30: she cancels student 66 and leaves the time open (not committed yet)');
select pg_temp.send('c2', $q$ select public.cancel_booking('b9000000-0000-4000-8000-000000000066', true)::text $q$);
select ok(pg_temp.is_waiting('c2', 'c1'), 'race 30: the other device, closing the time, waits');
select pg_temp.exec('c1', 'commit');
select is(pg_temp.result('c2'), 'ok:cancelled', 'race 30: then gets it back already cancelled');
select is((select count(*)::int from public.slots s where s.id in ('a9000000-0000-4000-8000-000000000049') and s.kind = 'open' and not exists (select 1 from public.slot_holds h where h.slot_id = s.id)), 1, 'race 30: the time stays open');
select pg_temp.pend(67, 50, null);
select pg_temp.exec('c1', 'begin');
select pg_temp.send('c1', $q$ select public.cancel_booking('b9000000-0000-4000-8000-000000000067', true)::text $q$);
select is(pg_temp.result('c1'), 'ok:cancelled', 'race 30: she cancels student 67 and closes the time (not committed yet)');
select pg_temp.send('c2', $q$ select public.cancel_booking('b9000000-0000-4000-8000-000000000067', false)::text $q$);
select ok(pg_temp.is_waiting('c2', 'c1'), 'race 30: the other device, leaving it open, waits');
select pg_temp.exec('c1', 'commit');
select is(pg_temp.result('c2'), 'ok:cancelled', 'race 30: then gets it back already cancelled');
select is((select count(*)::int from public.slots s where s.id in ('a9000000-0000-4000-8000-000000000050') and s.kind = 'open' and not exists (select 1 from public.slot_holds h where h.slot_id = s.id)), 0, 'race 30: the time stays closed');
select is(pg_temp.mails(66) || ' / ' || pg_temp.mails(67), 'booking_cancelled / booking_cancelled', 'race 30: one e-mail each');

-- --- 31. Waits that cross a limit, one lock at a time (Codex #4 B3, S6) --------------------------------------

-- « 50 min » waits for the second slot only, past the cutoff (Wednesday 27
-- closes on Monday 25 at 13:35).
select pg_temp.pend(68, 51, 'requested');
select pg_temp.open('c6', '00000000-0000-4000-9000-000000000030', '2027-01-25 13:34:59.5');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform 1 from public.slots where id = 'a9000000-0000-4000-8000-000000000052' for update; end $d$ $q$);
select pg_temp.send('c6', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000068', 'accept_long')::text $q$);
select ok(pg_temp.is_waiting('c6', 'h1'), 'race 31: « 50 min » sent at 13:34:59.5 waits for the second slot');
select ok(pg_temp.worker_now('c6') < '2027-01-25 13:35', 'race 31: and it was already waiting before 13:35');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('c6'), 'request_expired', 'race 31: it gets it after the cutoff: request_expired');
select is(pg_temp.state(68), 'pending requested holds=1', 'race 31: no second slot is held');

-- A time, then a whole day, opened just before midnight, waiting only for the
-- week (its first slot is being written on another day).
create temporary table before_midnight as select count(*)::int as n from public.slots where date = '2027-02-02';
select pg_temp.open('c7', '00000000-0000-4000-9000-000000000030', '2027-02-02 23:59:59.5');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform pg_advisory_xact_lock(1, date '2027-02-01' - date '2000-01-03'); end $d$ $q$);
select pg_temp.send('c7', $q$ select public.set_cell('2027-02-02', '10:05', 'open', 'c9000000-0000-4000-8000-000000000012')::text $q$);
select ok(pg_temp.is_waiting('c7', 'h1'), 'race 31: a time opened half a second before midnight waits for the week');
select ok(pg_temp.worker_now('c7') < '2027-02-03 00:00', 'race 31: and it was already waiting before midnight');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('c7'), 'day_past', 'race 31: it gets it after midnight: day_past');
select pg_temp.open('c8', '00000000-0000-4000-9000-000000000030', '2027-02-02 23:59:59.5');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform pg_advisory_xact_lock(1, date '2027-02-01' - date '2000-01-03'); end $d$ $q$);
select pg_temp.send('c8', $q$ select public.open_day('2027-02-02', 'c9000000-0000-4000-8000-000000000013')::text $q$);
select ok(pg_temp.is_waiting('c8', 'h1'), 'race 31: the whole day opened half a second before midnight waits for the week');
select ok(pg_temp.worker_now('c8') < '2027-02-03 00:00', 'race 31: and it was already waiting before midnight');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('c8'), 'day_past', 'race 31: it gets it after midnight: day_past');
select is((select count(*)::int from public.slots where date = '2027-02-02'), (select n from before_midnight),
  'race 31: nothing was added to the day gone by');

-- Her cutoff hour changes while she answers: the new hour counts. (Friday 29
-- closes on Wednesday 27; the hour is put back right after.)
select pg_temp.pend(71, 55, null);
select pg_temp.open('c9', '00000000-0000-4000-9000-000000000030', '2027-01-27 13:00');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ update public.settings set cutoff_time = '12:00' $q$);
select pg_temp.send('c9', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000071', 'refuse')::text $q$);
select ok(pg_temp.is_waiting('c9', 'h1'), 'race 31: « Refuser » at 13:00 waits while the cutoff moves from 13:35 to 12:00');
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('c9'), 'request_expired', 'race 31: then follows the new hour: request_expired');
select pg_temp.exec('setup', $q$ update public.settings set cutoff_time = '13:35', slot_minutes = 25 $q$);

-- --- 32. Her account is taken off the list while it acts (Codex #4 B2) -----------------------------------------

select pg_temp.pend(69, 53, null);
select pg_temp.pend(70, 54, null);
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-01-28'); end $d$ $q$);
create temporary table race32 (name text, what text, query text);
insert into race32 values
  ('c1', 'opening a time', $q$ select public.set_cell('2027-01-28', '11:00', 'open', 'c9000000-0000-4000-8000-000000000014')::text $q$),
  ('c2', 'opening the day', $q$ select public.open_day('2027-01-28', 'c9000000-0000-4000-8000-000000000015')::text $q$),
  ('c3', 'closing the day', $q$ select public.close_day('2027-01-28', 'c9000000-0000-4000-8000-000000000016')::text $q$),
  ('c4', 'an answer', $q$ select public.answer_request('b9000000-0000-4000-8000-000000000069', 'refuse')::text $q$),
  ('c5', 'a cancellation', $q$ select public.cancel_booking('b9000000-0000-4000-8000-000000000070', true)::text $q$);
select pg_temp.send(name, query) from race32 order by name;
select ok(pg_temp.is_waiting(name, 'h1'), 'race 32: ' || what || ' waits for the day') from race32 order by name;
select pg_temp.exec('setup', $q$ update private.counselors set user_id = null where email = 'conseillere.course@example.test' $q$);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result(name), 'not_counselor', 'race 32: ' || what || ', once the account is off the list: not_counselor')
  from race32 order by name;
select is(
  (select string_agg(to_char(start_time, 'HH24:MI') || ' ' || kind, ', ' order by start_time) from public.slots where date = '2027-01-28'),
  '08:40 open, 10:05 open', 'race 32: the day is as it was');
select is(pg_temp.state(69) || ', ' || pg_temp.state(70), 'pending holds=1, pending holds=1', 'race 32: and so are the two requests');

-- The other order: a removal waits for the action already under way.
select pg_temp.exec('setup', $q$ update private.counselors set user_id = '00000000-0000-4000-9000-000000000030'
                                  where email = 'conseillere.course@example.test' $q$);
select pg_temp.exec('c1', 'begin');
select pg_temp.send('c1', $q$ select public.set_cell('2027-01-28', '11:00', 'open', 'c9000000-0000-4000-8000-000000000017')::text $q$);
select is(pg_temp.result('c1'), 'ok', 'race 32: she opens a time (not committed yet)');
select pg_temp.send('w1', $q$ update private.counselors set user_id = null where email = 'conseillere.course@example.test' $q$);
select ok(pg_temp.is_waiting('w1', 'c1'), 'race 32: taking her account off the list waits for it');
select pg_temp.exec('c1', 'commit');
select is(pg_temp.result('w1'), 'ok', 'race 32: then is done');
select pg_temp.send('c1', $q$ select public.set_cell('2027-01-28', '11:00', 'none', 'c9000000-0000-4000-8000-000000000018')::text $q$);
select is(pg_temp.result('c1'), 'not_counselor', 'race 32: and her next click is refused');

-- --- Her other actions (races 33 and up): d1 and d2, two of her devices, on Mon 15 March 10:00 -----------------

select pg_temp.exec('setup', $q$
  update private.counselors set user_id = '00000000-0000-4000-9000-000000000030' where email = 'conseillere.course@example.test';
  insert into public.slots (date, start_time, end_time, kind)
  select d::date, t::time, t::time + interval '25 minutes', 'open'
    from (values ('2027-03-08', '08:40'), ('2027-03-08', '09:05'), ('2027-03-08', '10:05'), ('2027-03-11', '08:40'),
                 ('2027-03-11', '10:05'), ('2027-03-12', '08:40'),
                 ('2027-03-22', '08:40'), ('2027-03-22', '10:05'), ('2027-03-23', '08:40'), ('2027-03-23', '10:05'),
                 ('2027-03-24', '08:40'), ('2027-03-24', '10:05'), ('2027-03-31', '08:40'), ('2027-03-31', '10:05'),
                 ('2027-04-01', '08:40'), ('2027-04-01', '10:05')) x (d, t);
$q$);
select pg_temp.hang_up(array['h1']);
select pg_temp.open('d1', '00000000-0000-4000-9000-000000000030', '2027-03-15 10:00');
select pg_temp.open('d2', '00000000-0000-4000-9000-000000000030', '2027-03-15 10:00');
select pg_temp.open('s' || n, '00000000-0000-4000-9000-0000000000' || n, '2027-03-15 10:00') from unnest(array[72, 73, 74, 77, 78]) n;

-- The calls, as text for pg_temp.send. `n` is her click.
create function pg_temp.book(d date, t time) returns text language sql as $f$
  select format('select public.book_slot(%L, ''sat'', null, null, null, gen_random_uuid())::text',
                (select id from public.slots where date = d and start_time = t))
$f$;
create function pg_temp.her(action text, n int) returns text language sql as $f$
  select format('select (public.%s)::text', replace(action, '#', quote_literal('c9000000-0000-4000-8000-' || lpad(n::text, 12, '0'))))
$f$;
create function pg_temp.of(d date, t time) returns text language sql as $f$
  select coalesce(string_agg(concat_ws(' ', b.source, b.status, 'by=' || b.cancelled_by,
                                       'holds=' || (select count(*) from public.slot_holds h where h.booking_id = b.id)), ', ' order by b.created_at), 'none')
    from public.bookings b where b.date = d and b.start_time = t
$f$;
create function pg_temp.day(d date) returns text language sql as $f$
  select coalesce(string_agg(to_char(start_time, 'HH24:MI') || ' ' || kind, ', ' order by start_time), 'empty') from public.slots where date = d
$f$;

-- --- 33. She records a meeting while the same time is booked online, or changed on her other device (R13) --------

select pg_temp.exec('d1', 'begin');
select pg_temp.send('d1', pg_temp.her($$add_in_person_booking('2027-03-22', '08:40', 'Élève Test 1', null, #)$$, 101));
select is(pg_temp.result('d1'), 'ok:confirmed', 'race 33: she records a meeting on Monday 08:40 (not committed yet)');
select pg_temp.send('s72', pg_temp.book('2027-03-22', '08:40'));
select ok(pg_temp.is_waiting('s72', 'd1'), 'race 33: student 72, booking it, waits for her');
select pg_temp.exec('d1', 'commit');
select is(pg_temp.result('s72'), 'slot_not_available', 'race 33: then is told it is taken');

select pg_temp.exec('s72', 'begin');
select pg_temp.send('s72', pg_temp.book('2027-03-22', '10:05'));
select is(pg_temp.result('s72'), 'ok:pending', 'race 33: student 72 books Monday 10:05 (not committed yet)');
select pg_temp.send('d1', pg_temp.her($$add_in_person_booking('2027-03-22', '10:05', null, null, #)$$, 102));
select ok(pg_temp.is_waiting('d1', 's72'), 'race 33: she records a meeting there, and waits');
select pg_temp.exec('s72', 'commit');
select is(pg_temp.result('d1'), 'slot_not_available', 'race 33: then learns it was booked online');
select is(pg_temp.of('2027-03-22', '10:05'), 'online pending holds=1', 'race 33: only the student''s booking is there');

select pg_temp.exec('d1', 'begin');
select pg_temp.send('d1', pg_temp.her($$add_in_person_booking('2027-03-22', '11:00', null, null, #)$$, 103));
select is(pg_temp.result('d1'), 'ok:confirmed', 'race 33: a meeting on a closed time, Monday 11:00 (not committed yet)');
select pg_temp.send('d2', pg_temp.her($$set_cell('2027-03-22', '11:00', 'protected', #)$$, 104));
select ok(pg_temp.is_waiting('d2', 'd1'), 'race 33: protecting it on the other device waits');
select pg_temp.exec('d1', 'commit');
select is(pg_temp.result('d2'), 'cell_has_booking', 'race 33: then is told it holds an appointment');
select pg_temp.exec('d2', 'begin');
select pg_temp.send('d2', pg_temp.her($$set_cell('2027-03-22', '13:35', 'open', #)$$, 105));
select is(pg_temp.result('d2'), 'ok', 'race 33: she opens Monday 13:35 on one device (not committed yet)');
select pg_temp.send('d1', pg_temp.her($$add_in_person_booking('2027-03-22', '13:35', null, null, #)$$, 106));
select ok(pg_temp.is_waiting('d1', 'd2'), 'race 33: a meeting there on the other waits');
select pg_temp.exec('d2', 'commit');
select is(pg_temp.result('d1'), 'ok:confirmed', 'race 33: then takes the slot just opened, with no raw error');

select pg_temp.exec('d1', 'begin');
select pg_temp.send('d1', pg_temp.her($$add_in_person_booking('2027-03-22', '14:30', 'Élève Test 2', 'sat', #)$$, 107));
select is(pg_temp.result('d1'), 'ok:confirmed', 'race 33: a meeting at 14:30 (not committed yet)');
select pg_temp.send('d2', pg_temp.her($$add_in_person_booking('2027-03-22', '14:30', 'Élève Test 2', 'sat', #)$$, 107));
select ok(pg_temp.is_waiting('d2', 'd1'), 'race 33: the same click sent again meanwhile waits');
select pg_temp.exec('d1', 'commit');
select is(pg_temp.result('d2'), 'ok:confirmed', 'race 33: then gets the same meeting');
select is(pg_temp.of('2027-03-22', '14:30'), 'in_person confirmed holds=1', 'race 33: recorded once');
-- One id for two days at once: a bug in the app, but no raw error.
select pg_temp.exec('d1', 'begin');
select pg_temp.send('d1', pg_temp.her($$add_in_person_booking('2027-03-19', '14:30', null, null, #)$$, 108));
select is(pg_temp.result('d1'), 'ok:confirmed', 'race 33: a meeting on Friday (not committed yet)');
select pg_temp.send('d2', pg_temp.her($$add_in_person_booking('2027-03-24', '14:30', null, null, #)$$, 108));
select ok(pg_temp.is_waiting('d2', 'd1'), 'race 33: the same id for another day waits');
select pg_temp.exec('d1', 'commit');
select is(pg_temp.result('d2'), 'bad_request', 'race 33: then is refused');

-- --- 34. The week copied while a day of it changes, and on two devices (R11) ----------------------------------------

select pg_temp.exec('d2', 'begin');
select pg_temp.send('d2', pg_temp.her($$set_cell('2027-03-18', '08:40', 'protected', #)$$, 110));
select is(pg_temp.result('d2'), 'ok', 'race 34: she protects Thursday 18 08:40 (not committed yet)');
select pg_temp.exec('d1', 'begin');
select pg_temp.send('d1', pg_temp.her($$copy_previous_week('2027-03-15', #)$$, 111));
select ok(pg_temp.is_waiting('d1', 'd2'), 'race 34: copying the week before into it waits for Thursday');
select pg_temp.exec('d2', 'commit');
select is(pg_temp.result('d1'), 'ok:5', 'race 34: then copies five times, with no deadlock (not committed yet)');
select pg_temp.send('d2', pg_temp.her($$copy_previous_week('2027-03-15', #)$$, 112));
select ok(pg_temp.is_waiting('d2', 'd1'), 'race 34: a second copy on the other device waits');
select pg_temp.exec('d1', 'commit');
select is(pg_temp.result('d2'), 'ok:0', 'race 34: then finds nothing left to fill');
select is(pg_temp.day('2027-03-15') || ' / ' || pg_temp.day('2027-03-18') || ' / ' || pg_temp.day('2027-03-19'),
  '08:40 open, 09:05 open, 10:05 open / 08:40 protected, 10:05 open / 08:40 open, 14:30 open',
  'race 34: copied once; her protected time stays');
select is((select count(*)::int from public.slots where copy_batch = 'c9000000-0000-4000-8000-000000000112'), 0,
  'race 34: the second copy added nothing');

-- --- 35. A copy undone while a student books a copied time (R11) -------------------------------------------------------

select pg_temp.exec('s73', 'begin');
select pg_temp.send('s73', pg_temp.book('2027-03-18', '10:05'));
select is(pg_temp.result('s73'), 'ok:pending', 'race 35: student 73 books Thursday 10:05, a copied time (not committed yet)');
select pg_temp.send('d1', pg_temp.her('undo_copy(#)', 111));
select ok(pg_temp.is_waiting('d1', 's73'), 'race 35: she undoes the copy, and waits');
select pg_temp.exec('s73', 'commit');
select is(pg_temp.result('d1'), 'ok', 'race 35: then it is undone');
select is(pg_temp.day('2027-03-15') || ' / ' || pg_temp.day('2027-03-18') || ' / ' || pg_temp.day('2027-03-19'),
  'empty / 08:40 protected, 10:05 open / 14:30 open', 'race 35: all but the time booked since');
select is(pg_temp.of('2027-03-18', '10:05'), 'online pending holds=1', 'race 35: and the booking survives');

select pg_temp.send('d1', pg_temp.her($$copy_previous_week('2027-03-15', #)$$, 113));
select is(pg_temp.result('d1'), 'ok:4', 'race 35: she copies again');
select pg_temp.exec('d1', 'begin');
select pg_temp.send('d1', pg_temp.her('undo_copy(#)', 113));
select is(pg_temp.result('d1'), 'ok', 'race 35: and undoes it (not committed yet)');
select pg_temp.send('s74', pg_temp.book('2027-03-19', '08:40'));
select ok(pg_temp.is_waiting('s74', 'd1'), 'race 35: student 74, booking a copied time, waits');
select pg_temp.exec('d1', 'commit');
select is(pg_temp.result('s74'), 'slot_not_available', 'race 35: then is told it is not available');

-- --- 36. Her settings against a booking, and a save that waits past the cutoff ------------------------------------------------

-- Wednesday 31 closes on Monday 29 (a holiday) at 13:35.
select pg_temp.open('d3', '00000000-0000-4000-9000-000000000030', '2027-03-29 10:00');
select pg_temp.open('s75b', '00000000-0000-4000-9000-000000000075', '2027-03-29 10:00');
select pg_temp.exec('s75b', 'begin');
select pg_temp.send('s75b', pg_temp.book('2027-03-31', '08:40'));
select is(pg_temp.result('s75b'), 'ok:pending', 'race 36: student 75 books Wednesday 31 (not committed yet)');
select pg_temp.send('d3', pg_temp.her('update_settings(#, p_approval_mode => false)', 120));
select ok(pg_temp.is_waiting('d3', 's75b'), 'race 36: she switches approval mode off, and waits');
select pg_temp.exec('s75b', 'commit');
select is(pg_temp.result('d3'), 'ok', 'race 36: then it is off');
select is(pg_temp.of('2027-03-31', '08:40'), 'online pending holds=1', 'race 36: the request made before still waits for her');
select pg_temp.exec('d3', 'begin');
select pg_temp.send('d3', pg_temp.her('update_settings(#, p_approval_mode => true)', 121));
select is(pg_temp.result('d3'), 'ok', 'race 36: she switches it on again (not committed yet)');
select pg_temp.open('s76b', '00000000-0000-4000-9000-000000000076', '2027-03-29 10:00');
select pg_temp.send('s76b', pg_temp.book('2027-04-01', '08:40'));
select ok(pg_temp.is_waiting('s76b', 'd3'), 'race 36: student 76, booking Thursday, waits');
select pg_temp.exec('d3', 'commit');
select is(pg_temp.result('s76b'), 'ok:pending', 'race 36: then books under the new setting: a request');

select pg_temp.open('d4', '00000000-0000-4000-9000-000000000030', '2027-03-29 13:34:59.5');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-03-31'); end $d$ $q$);
select pg_temp.send('d4', pg_temp.her($$update_settings(#, p_cutoff_time => '18:00')$$, 122));
select ok(pg_temp.is_waiting('d4', 'h1'), 'race 36: the hour moved to 18:00 at 13:34:59.5 waits for a day');
select ok(pg_temp.worker_now('d4') < '2027-03-29 13:35', 'race 36: and it was already waiting before 13:35');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('d4'), 'ok', 'race 36: then it is saved');
select is((select string_agg(day || ' ' || to_char(closed_at at time zone 'Asia/Beirut', 'MM-DD HH24:MI:SS'), ', ' order by day)
             from private.days_closed where day between '2027-03-08' and '2027-04-02'),
  '2027-03-30 03-28 13:35:00, 2027-03-31 03-29 13:35:00',
  'race 36: the 13:35 deadline passed while it waited: Wednesday stays closed (Monday, a holiday, has no list)');
select is((select status || ' ' || auto_accepted from public.bookings where date = '2027-03-31'), 'confirmed true',
  'race 36: and its request is accepted');
-- Two saves at once: the second waits before it holds anything, else each
-- would wait for the other.
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-03-31'); end $d$ $q$);
select pg_temp.send('d3', pg_temp.her('update_settings(#, 30)', 123));
select ok(pg_temp.is_waiting('d3', 'h1'), 'race 36: a save waits for a day');
select pg_temp.send('d4', pg_temp.her('update_settings(#, 45)', 124));
select ok(pg_temp.is_waiting('d4', 'd3'), 'race 36: two devices save at once: the second waits for the first');
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('d3') || ' ' || pg_temp.result('d4'), 'ok ok', 'race 36: then both are saved (no deadlock)');
select is((select slot_minutes from public.settings), 45, 'race 36: and the second one counts');
select pg_temp.exec('setup', $q$ update public.settings set cutoff_time = '13:35', slot_minutes = 25 $q$);

-- --- 37. A whole day cancelled while a student books or cancels in it ---------------------------------------------------------------

select pg_temp.exec('s77', 'begin');
select pg_temp.send('s77', pg_temp.book('2027-03-23', '08:40'));
select is(pg_temp.result('s77'), 'ok:pending', 'race 37: student 77 books Tuesday 23 (not committed yet)');
select pg_temp.send('d1', pg_temp.her($$cancel_day('2027-03-23', #)$$, 130));
select ok(pg_temp.is_waiting('d1', 's77'), 'race 37: she cancels the whole day, and waits');
select pg_temp.exec('s77', 'commit');
select is(pg_temp.result('d1'), 'ok', 'race 37: then it is done');
select is(pg_temp.of('2027-03-23', '08:40') || ' / ' || pg_temp.day('2027-03-23'), 'online cancelled by=counselor holds=0 / empty',
  'race 37: the booking made meanwhile is cancelled too');
select is(pg_temp.mails(77), 'day_cancelled', 'race 37: its « demande envoyée » is replaced by « annulé »');

select pg_temp.exec('d1', 'begin');
select pg_temp.send('d1', pg_temp.her($$cancel_day('2027-03-24', #)$$, 131));
select is(pg_temp.result('d1'), 'ok', 'race 37: she cancels Wednesday 24 (not committed yet)');
select pg_temp.send('s78', pg_temp.book('2027-03-24', '08:40'));
select ok(pg_temp.is_waiting('s78', 'd1'), 'race 37: student 78, booking in it, waits');
select pg_temp.send('s77', pg_temp.book('2027-03-22', '08:40'));
select ok(pg_temp.is_waiting('s77', 'd1'), 'race 37: on another day too: she cancels a day alone');
select pg_temp.exec('d1', 'commit');
select is(pg_temp.result('s77'), 'slot_not_available', 'race 37: then that call gets its normal answer');
select is(pg_temp.result('s78'), 'slot_not_available', 'race 37: then is told it is not available');
select is(pg_temp.of('2027-03-24', '08:40'), 'none', 'race 37: no booking is left on a day she cancelled');
-- The same click twice at once.
select pg_temp.exec('d1', 'begin');
select pg_temp.send('d1', pg_temp.her($$cancel_day('2027-03-24', #)$$, 132));
select is(pg_temp.result('d1'), 'ok', 'race 37: a click (not committed yet)');
select pg_temp.send('d2', pg_temp.her($$cancel_day('2027-03-24', #)$$, 132));
select ok(pg_temp.is_waiting('d2', 'd1'), 'race 37: sent again meanwhile, it waits');
select pg_temp.exec('d1', 'commit');
select is(pg_temp.result('d2'), 'ok', 'race 37: then succeeds, nothing more to do');

select pg_temp.exec('s72', 'begin');
select pg_temp.send('s72', format('select public.cancel_my_booking(%L, null)::text',
  (select id from public.bookings where date = '2027-03-22' and student_id is not null)));
select is(pg_temp.result('s72'), 'ok:cancelled', 'race 37: student 72 cancels Monday 10:05 (not committed yet)');
select pg_temp.send('d1', pg_temp.her($$cancel_day('2027-03-22', #)$$, 133));
select ok(pg_temp.is_waiting('d1', 's72'), 'race 37: she cancels Monday, and waits');
select pg_temp.exec('s72', 'commit');
select is(pg_temp.result('d1'), 'ok', 'race 37: then it is done');
select is(pg_temp.of('2027-03-22', '10:05') || ' / ' || pg_temp.of('2027-03-22', '14:30'),
  'online cancelled by=student holds=0 / in_person cancelled by=counselor holds=0', 'race 37: one cancellation each');
select is(pg_temp.mails(72), 'none', 'race 37: no e-mail to the student who cancelled first');
select pg_temp.exec('d1', 'begin');
select pg_temp.send('d1', pg_temp.her($$cancel_day('2027-03-18', #)$$, 134));
select is(pg_temp.result('d1'), 'ok', 'race 37: she cancels Thursday 18 (not committed yet)');
select pg_temp.send('s73', format('select public.cancel_my_booking(%L, null)::text',
  (select id from public.bookings where date = '2027-03-18')));
select ok(pg_temp.is_waiting('s73', 'd1'), 'race 37: student 73, cancelling, waits');
select pg_temp.exec('d1', 'commit');
select is(pg_temp.result('s73'), 'ok:cancelled', 'race 37: then gets it back already cancelled');
select is(pg_temp.of('2027-03-18', '10:05'), 'online cancelled by=counselor holds=0', 'race 37: by her');
select is(pg_temp.mails(73), 'day_cancelled', 'race 37: one e-mail');

-- A session that starts while she waits (Friday 19, 14:30).
select pg_temp.open('d5', '00000000-0000-4000-9000-000000000030', '2027-03-19 14:29:59.5');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-03-19'); end $d$ $q$);
select pg_temp.send('d5', pg_temp.her($$cancel_day('2027-03-19', #)$$, 135));
select ok(pg_temp.is_waiting('d5', 'h1'), 'race 37: half a second before a session, cancelling the day waits');
select ok(pg_temp.worker_now('d5') < '2027-03-19 14:30', 'race 37: and it was already waiting before the session');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('d5'), 'ok', 'race 37: then it is done');
select is(pg_temp.of('2027-03-19', '14:30'), 'in_person confirmed holds=1', 'race 37: the session that started meanwhile stays');

-- --- 38. Her account is taken off the list while one of these actions waits ----------------------------------------------------------

create function pg_temp.removed(query text) returns text language plpgsql as $f$
declare
  waited boolean;
  answer text;
begin
  perform pg_temp.exec('h1', 'begin');
  perform pg_temp.exec('h1', $q$ do $d$ begin perform 1 from public.settings for update; end $d$ $q$);
  perform pg_temp.send('d2', query);
  waited := pg_temp.is_waiting('d2', 'h1');
  perform pg_temp.exec('setup', $q$ update private.counselors set user_id = null where email = 'conseillere.course@example.test' $q$);
  perform pg_temp.exec('h1', 'commit');
  answer := pg_temp.result('d2');
  perform pg_temp.exec('setup', $q$ update private.counselors set user_id = '00000000-0000-4000-9000-000000000030'
                                     where email = 'conseillere.course@example.test' $q$);
  return case when waited then 'waited, ' else 'did not wait, ' end || answer;
end
$f$;
select is(pg_temp.removed(pg_temp.her(q, n)), 'waited, not_counselor', 'race 38: ' || what || ', once the account is off the list: not_counselor')
  from (values ('a meeting given in person', $$add_in_person_booking('2027-04-01', '11:00', null, null, #)$$, 140),
               ('a copy', $$copy_previous_week('2027-03-15', #)$$, 141),
               ('its undo', 'undo_copy(#)', 113),
               ('a setting', $$update_settings(#, 30, '20:00', false)$$, 142),
               ('a whole day cancelled', $$cancel_day('2027-04-01', #)$$, 143)) x (what, q, n);
select is(pg_temp.day('2027-04-01') || ' / ' || pg_temp.of('2027-04-01', '08:40') || ' / ' || pg_temp.day('2027-03-15')
          || (select concat_ws(' ', ' /', slot_minutes, cutoff_time = '13:35', approval_mode) from public.settings),
  '08:40 open, 10:05 open / online pending holds=1 / empty / 25 t t', 'race 38: nothing changed');

-- --- Races 39 and up (Codex's review of this step): from Mon 3 to Fri 28 May; "today" is Mon 10 May 10:00 ----------------

select pg_temp.hang_up(array['h1']);
select pg_temp.exec('setup', $q$
  insert into public.slots (date, start_time, end_time, kind)
  select d::date, t::time, t::time + interval '25 minutes', 'open'
    from (values ('2027-05-12', '08:40'), ('2027-05-12', '10:05'), ('2027-05-12', '10:30'), ('2027-05-12', '11:00'), ('2027-05-12', '11:25'),
                 ('2027-05-13', '08:40'),
                 ('2027-05-18', '08:40'), ('2027-05-18', '10:05'), ('2027-05-19', '08:40'), ('2027-05-19', '10:05'),
                 ('2027-05-20', '08:40'), ('2027-05-20', '09:05'), ('2027-05-21', '08:40'), ('2027-05-21', '10:05')) x (d, t);
$q$);
select pg_temp.open('d1', '00000000-0000-4000-9000-000000000030', '2027-05-10 10:00');
select pg_temp.open('d2', '00000000-0000-4000-9000-000000000030', '2027-05-10 10:00');
select pg_temp.open('s' || n, '00000000-0000-4000-9000-0000000000' || n, '2027-05-10 10:00') from generate_series(60, 68) n;

create function pg_temp.book_long(d date, t time) returns text language sql as $f$
  select format('select public.book_slot(%L, ''sat'', null, ''dossier'', null, gen_random_uuid())::text',
                (select id from public.slots where date = d and start_time = t))
$f$;
create function pg_temp.booking_at(d date, t time) returns uuid language sql as $f$
  select id from public.bookings where date = d and start_time = t and status in ('pending', 'confirmed')
$f$;
create function pg_temp.answers(d date, t time, a text) returns text language sql as $f$
  select format('select public.answer_request(%L, %L)::text', pg_temp.booking_at(d, t), a)
$f$;
-- One call left open on `first`, the other sent on `second` and seen waiting
-- for it, then the first ends (p_end: commit or rollback): both answers.
create function pg_temp.meet_up(first text, first_call text, second text, second_call text, p_end text default 'commit') returns text language plpgsql as $f$
declare
  a text; waited boolean;
begin
  perform pg_temp.exec(first, 'begin');
  perform pg_temp.send(first, first_call);
  a := pg_temp.result(first);
  perform pg_temp.send(second, second_call);
  waited := pg_temp.is_waiting(second, first);
  perform pg_temp.exec(first, p_end);
  return a || case when waited then ', waits, ' else ', DID NOT WAIT, ' end || pg_temp.result(second);
end
$f$;

-- --- 39. « 50 min » and a meeting given in person on its second half ---------------------------------------

select pg_temp.send('s60', pg_temp.book_long('2027-05-12', '10:05'));
select is(pg_temp.result('s60'), 'ok:pending', 'race 39: student 60 asks for 50 minutes at 10:05');
select is(pg_temp.meet_up('d1', pg_temp.answers('2027-05-12', '10:05', 'accept_long'),
                          'd2', pg_temp.her($$add_in_person_booking('2027-05-12', '10:30', null, null, #)$$, 150)),
  'ok:confirmed, waits, slot_not_available', 'race 39: she gives the 50 minutes; a meeting at 10:30 on her other device waits, then is refused');
select pg_temp.send('s61', pg_temp.book_long('2027-05-12', '11:00'));
select is(pg_temp.result('s61'), 'ok:pending', 'race 39: student 61 asks for 50 minutes at 11:00');
select is(pg_temp.meet_up('d1', pg_temp.her($$add_in_person_booking('2027-05-12', '11:25', null, null, #)$$, 151),
                          'd2', pg_temp.answers('2027-05-12', '11:00', 'accept_long')),
  'ok:confirmed, waits, not_requested', 'race 39: the meeting at 11:25 first: « 50 min » waits, then can''t be given');
select is(pg_temp.of('2027-05-12', '10:05') || ' / ' || pg_temp.of('2027-05-12', '11:00') || ' / ' || pg_temp.of('2027-05-12', '11:25'),
  'online confirmed holds=2 / online pending holds=1 / in_person confirmed holds=1', 'race 39: nothing overlaps');

-- --- 40. A copy while the week it copies changes (Codex #4 S1), or a meeting goes into the week it fills --------

select is(pg_temp.meet_up('d2', pg_temp.her($$close_day('2027-05-20', #)$$, 152), 'd1', pg_temp.her($$copy_previous_week('2027-05-24', #)$$, 153)),
  'ok, waits, ok:4', 'race 40: she closes Thursday 20; copying that week waits, then copies what is left');
select is(pg_temp.day('2027-05-27'), 'empty', 'race 40: nothing of the closed day');
select pg_temp.send('d1', pg_temp.her('undo_copy(#)', 153));
select is(pg_temp.result('d1'), 'ok', 'race 40: she undoes it');
select is(pg_temp.meet_up('d2', pg_temp.her($$add_in_person_booking('2027-05-26', '08:40', null, null, #)$$, 154),
                          'd1', pg_temp.her($$copy_previous_week('2027-05-24', #)$$, 155)),
  'ok:confirmed, waits, ok:3', 'race 40: a meeting on an empty time; the copy waits, then fills the others');
select is(pg_temp.meet_up('d1', pg_temp.her('undo_copy(#)', 155), 'd2', pg_temp.her($$add_in_person_booking('2027-05-26', '10:05', null, null, #)$$, 156)),
  'ok, waits, ok:confirmed', 'race 40: an undo; a meeting on a time it removes waits, then opens it');
select is(pg_temp.meet_up('d1', pg_temp.her($$copy_previous_week('2027-05-24', #)$$, 157),
                          'd2', pg_temp.her($$add_in_person_booking('2027-05-28', '08:40', null, null, #)$$, 158)),
  'ok:2, waits, ok:confirmed', 'race 40: a copy; a meeting on a time it fills waits, then takes that slot');
select is(pg_temp.day('2027-05-26') || ' / ' || pg_temp.day('2027-05-28'), '08:40 open, 10:05 open / 08:40 open, 10:05 open', 'race 40: one slot each');
select pg_temp.send('d1', pg_temp.her('undo_copy(#)', 157));
select is(pg_temp.result('d1') || ' ' || pg_temp.day('2027-05-28'), 'ok 08:40 open', 'race 40: undone, only the time with her meeting stays');

-- --- 41. A new slot length while a student books in a week already prepared ----------------------------------------

select is(pg_temp.meet_up('d1', pg_temp.her('update_settings(#, 30)', 160), 's62', pg_temp.book('2027-05-18', '08:40')),
  'ok, waits, ok:pending', 'race 41: she picks 30 minutes; a booking waits, then goes through');
select is(pg_temp.meet_up('s63', pg_temp.book('2027-05-18', '10:05'), 'd1', pg_temp.her('update_settings(#, 25)', 161)),
  'ok:pending, waits, ok', 'race 41: the other way round too');
select is((select string_agg(distinct (end_time - start_time)::text, ' ') from public.bookings where date = '2027-05-18'), '00:25:00',
  'race 41: both appointments keep that week''s 25 minutes');

-- --- 42. The cutoff hour moves while a student cancels ----------------------------------------------------------------

-- Thursday 13 closes on Tuesday 11. At 13:00 she moves the hour to 12:00.
select pg_temp.send('s64', pg_temp.book('2027-05-13', '08:40'));
select is(pg_temp.result('s64'), 'ok:pending', 'race 42: student 64 books Thursday 13');
select pg_temp.open('d3', '00000000-0000-4000-9000-000000000030', '2027-05-11 13:00');
select pg_temp.open('s64b', '00000000-0000-4000-9000-000000000064', '2027-05-11 13:00');
select is(pg_temp.meet_up('d3', pg_temp.her($$update_settings(#, p_cutoff_time => '12:00')$$, 162),
                          's64b', format('select public.cancel_my_booking(%L, null)::text', pg_temp.booking_at('2027-05-13', '08:40'))),
  'ok, waits, reason_required', 'race 42: a cancellation without a reason waits, then follows the new hour: it is late');
select is(pg_temp.of('2027-05-13', '08:40'), 'online confirmed holds=1', 'race 42: the appointment stands');
select pg_temp.exec('setup', $q$ update public.settings set cutoff_time = '13:35' $q$);
-- Friday 21 closes on Wednesday 19.
select pg_temp.send('s65', pg_temp.book('2027-05-21', '08:40'));
select is(pg_temp.result('s65'), 'ok:pending', 'race 42: student 65 books Friday 21');
select pg_temp.open('d4', '00000000-0000-4000-9000-000000000030', '2027-05-19 13:00');
select pg_temp.open('s65b', '00000000-0000-4000-9000-000000000065', '2027-05-19 13:00');
select is(pg_temp.meet_up('s65b', format('select public.cancel_my_booking(%L, null)::text', pg_temp.booking_at('2027-05-21', '08:40')),
                          'd4', pg_temp.her($$update_settings(#, p_cutoff_time => '12:00')$$, 163)),
  'ok:cancelled, waits, ok', 'race 42: cancelled in time first: the new hour waits');
select is(pg_temp.of('2027-05-21', '08:40') || ' / ' || pg_temp.day('2027-05-21'), 'online cancelled by=student holds=0 / 08:40 open, 10:05 open',
  'race 42: it stays a free cancellation');
select pg_temp.exec('setup', $q$ update public.settings set cutoff_time = '13:35' $q$);
select pg_temp.exec('setup', $q$ delete from private.days_closed where day between '2027-05-18' and '2027-05-21' $q$);

-- --- 43. A day closed by the timed job while she moves the hour -----------------------------------------------------------

-- h1 plays the job, with its locks (settings shared, then the day); the real one:
-- 48_tick_races. It closes Friday 14 at 13:35 on Wednesday 12.
select pg_temp.open('d5', '00000000-0000-4000-9000-000000000030', '2027-05-12 13:36');
create function pg_temp.job(d date, closed timestamptz) returns text language sql as $f$
  select format($q$ with s as materialized (select 1 from public.settings for share) select private.settle_day(%L, %L, %L)::text from s $q$, d, closed, closed)
$f$;
select is(pg_temp.meet_up('h1', pg_temp.job('2027-05-14', '2027-05-12 13:35:10+03'), 'd5', pg_temp.her($$update_settings(#, p_cutoff_time => '18:00')$$, 164)),
  'ok, waits, ok', 'race 43: the job closes a day; moving the hour waits for it');
select is((select to_char(closed_at at time zone 'Asia/Beirut', 'HH24:MI:SS') || ' ' || to_char(list_due_at at time zone 'Asia/Beirut', 'HH24:MI:SS')
             from private.days_closed where day = '2027-05-14'), '13:35:10 13:40:10', 'race 43: the times the job wrote stay');
select pg_temp.exec('setup', $q$ delete from private.days_closed where day = '2027-05-14' $q$);
select pg_temp.exec('setup', $q$ update public.settings set cutoff_time = '13:35' $q$);
select is(pg_temp.meet_up('d5', pg_temp.her($$update_settings(#, p_cutoff_time => '18:00')$$, 165), 'h1', pg_temp.job('2027-05-14', '2027-05-12 13:36:10+03')),
  'ok, waits, ok', 'race 43: she moves the hour first: the job waits');
select is((select to_char(closed_at at time zone 'Asia/Beirut', 'HH24:MI:SS') from private.days_closed where day = '2027-05-14'), '13:35:00',
  'race 43: and keeps the times she recorded');
select pg_temp.exec('setup', $q$ update public.settings set cutoff_time = '13:35' $q$);

-- --- 44. A whole day cancelled against her other device ----------------------------------------------------------------------

select pg_temp.send('s66', pg_temp.book('2027-05-21', '08:40'));
select is(pg_temp.result('s66'), 'ok:pending', 'race 44: student 66 asks for Friday 21');
select is(pg_temp.meet_up('d1', pg_temp.her($$cancel_day('2027-05-21', #)$$, 170), 'd2', pg_temp.answers('2027-05-21', '08:40', 'accept')),
  'ok, waits, already_answered', 'race 44: she cancels the day; « Accepter » waits, then is told it is over');
select is(pg_temp.meet_up('d2', pg_temp.her($$set_cell('2027-05-21', '11:00', 'open', #)$$, 171), 'd1', pg_temp.her($$cancel_day('2027-05-21', #)$$, 172)),
  'ok, waits, ok', 'race 44: a time opened there first: the cancellation waits');
select is(pg_temp.of('2027-05-21', '08:40') || ' / ' || pg_temp.day('2027-05-21'),
  'online cancelled by=student holds=0, online cancelled by=counselor holds=0 / empty', 'race 44: nothing is left on that day');
select pg_temp.send('s67', pg_temp.book('2027-05-19', '08:40'));
select is(pg_temp.result('s67'), 'ok:pending', 'race 44: student 67 asks for Wednesday 19');
select is(pg_temp.meet_up('d2', pg_temp.answers('2027-05-19', '08:40', 'accept'), 'd1', pg_temp.her($$cancel_day('2027-05-19', #)$$, 173)),
  'ok:confirmed, waits, ok', 'race 44: accepted first: the cancellation waits');
select is(pg_temp.of('2027-05-19', '08:40'), 'online cancelled by=counselor holds=0', 'race 44: then cancels it');
select is(pg_temp.mails(67), 'booking_cancelled, day_cancelled', 'race 44: « annulé » alone is left (the first is race 30s)');
select is(pg_temp.meet_up('d2', pg_temp.her($$copy_previous_week('2027-05-17', #)$$, 174), 'd1', pg_temp.her($$cancel_day('2027-05-19', #)$$, 175)),
  'ok:6, waits, ok', 'race 44: a copy into that week first: the cancellation waits');
select is(pg_temp.day('2027-05-19') || ' / ' || pg_temp.day('2027-05-20'), 'empty / 08:40 open', 'race 44: then empties its day, and only that one');

-- --- 45. A copy, and an undo, that wait past midnight -------------------------------------------------------------------------

-- A week that ends while its copy waits.
select pg_temp.open('d6', '00000000-0000-4000-9000-000000000030', '2027-05-16 23:59:59.5');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-05-14'); end $d$ $q$);
select pg_temp.send('d6', pg_temp.her($$copy_previous_week('2027-05-10', #)$$, 180));
select ok(pg_temp.is_waiting('d6', 'h1') and pg_temp.worker_now('d6') < '2027-05-17 00:00', 'race 45: on Sunday at 23:59:59.5, copying into that week waits');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('d6'), 'day_past', 'race 45: after midnight the week is over: day_past');
-- A day that ends while its copy is undone: Tuesday 18 has a free copied time, 11:00, and so has Thursday 20.
select pg_temp.open('d7', '00000000-0000-4000-9000-000000000030', '2027-05-18 23:59:59.5');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-05-20'); end $d$ $q$);
select pg_temp.exec('setup', $q$ insert into public.slots (date, start_time, end_time, kind) values ('2027-05-18', '11:00', '11:25', 'open') $q$);
select pg_temp.exec('setup', $q$ update public.slots set copy_batch = 'c9000000-0000-4000-8000-000000000174' where date = '2027-05-18' $q$);
select pg_temp.send('d7', pg_temp.her('undo_copy(#)', 174));
select ok(pg_temp.is_waiting('d7', 'h1') and pg_temp.worker_now('d7') < '2027-05-19 00:00', 'race 45: on Tuesday at 23:59:59.5, an undo waits');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('d7'), 'ok', 'race 45: then is done');
select is(pg_temp.day('2027-05-18') || ' / ' || pg_temp.day('2027-05-20'), '08:40 open, 10:05 open, 11:00 open / empty',
  'race 45: Tuesday, gone by, isn''t touched; Thursday''s copied time is removed');

-- --- 46. One id for two clicks, the first failing while the second waits (Codex #4 B1) --------------------------------------------

select pg_temp.open('d8', '00000000-0000-4000-9000-000000000030', '2027-05-13 10:04:59.5');
select pg_temp.exec('d1', 'begin');
select pg_temp.send('d1', pg_temp.her($$add_in_person_booking('2027-05-20', '14:30', null, null, #)$$, 190));
select is(pg_temp.result('d1'), 'ok:confirmed', 'race 46: a meeting on Thursday 20 (not committed yet)');
select pg_temp.send('d8', pg_temp.her($$add_in_person_booking('2027-05-13', '10:05', null, null, #)$$, 190));
select ok(pg_temp.is_waiting('d8', 'd1') and pg_temp.worker_now('d8') < '2027-05-13 10:05',
  'race 46: half a second before 10:05, the same id for a meeting at 10:05 waits');
select pg_sleep(0.6);
select pg_temp.exec('d1', 'rollback');
select is(pg_temp.result('d8'), 'bad_request', 'race 46: the first is given up after 10:05: the second is refused, not recorded with an old clock');
select is(pg_temp.of('2027-05-13', '10:05') || ' / ' || pg_temp.of('2027-05-20', '14:30'), 'none / none', 'race 46: no meeting was recorded');

-- --- 47. A school closure added while a student books that day (Codex #4 B3) --------------------------------------------------------

select pg_temp.open('w2', null, '2027-05-10 10:00');
select pg_temp.exec('setup', $q$ insert into public.slots (date, start_time, end_time, kind) values ('2027-05-19', '10:05', '10:30', 'open') $q$);
select is(pg_temp.meet_up('s68', pg_temp.book('2027-05-19', '10:05'),
                          'w2', $q$ insert into private.days_off (day, label, source) values ('2027-05-19', 'Fermeture test', 'closure') returning 'added' $q$),
  'ok:pending, waits, day_off_has_bookings', 'race 47: a closure waits for the booking, then is refused: it has to cancel it');
select ok(private.is_school_day('2027-05-19'), 'race 47: the day is still a school day');

-- --- 48. A crowd of calls can't keep her waiting (security audit) ---------------------------------------------------------------------

-- A call shares the settings; she cancels a day, and waits for it; a call that
-- comes after her waits behind her instead of passing in front.
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform 1 from public.settings for share; end $d$ $q$);
select pg_temp.send('d1', pg_temp.her($$cancel_day('2027-05-27', #)$$, 191));
select ok(pg_temp.is_waiting('d1', 'h1'), 'race 48: she cancels a day while a call runs: she waits for it');
select pg_temp.send('s62', pg_temp.book('2027-05-19', '10:05'));
select ok(pg_temp.is_waiting('s62', 'd1'), 'race 48: a booking sent after her waits behind her');
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('d1'), 'ok', 'race 48: she goes first');
select is(pg_temp.result('s62'), 'slot_not_available', 'race 48: then the booking gets its normal answer');

-- --- 49. The school closes a day while someone acts on it (private.close_days) ----------------------------------------------------------

select pg_temp.hang_up('{h1,d1,d2,w2,s60,s61,s62,s63,s64}');
select pg_temp.exec('setup', $q$
  delete from public.bookings where date between '2027-05-10' and '2027-05-28';
  delete from public.slots where date between '2027-05-17' and '2027-05-28';
  insert into public.slots (date, start_time, end_time, kind)
  select d::date, t::time, t::time + interval '25 minutes', 'open'
    from unnest(array['2027-05-18', '2027-05-19', '2027-05-20', '2027-05-21', '2027-05-24']) d, unnest(array['08:40', '10:05']) t
$q$);
select pg_temp.open('w3', null, '2027-05-10 10:00');
create function pg_temp.closes(d date) returns text language sql as $f$
  -- (The code is worked out before the line waits for any lock, as when someone looked first.)
  select format('select string_agg(l, '' / '') from private.close_days(%1$L, 1, private.closure_code(%1$L, 1, ''Grève'', private.now_local()), ''Grève'') l', d)
$f$;

-- A student books while the line runs, both orders.
select is(pg_temp.meet_up('s60', pg_temp.book('2027-05-18', '08:40'), 'w2', pg_temp.closes('2027-05-18')),
  'ok:pending, waits, ok', 'race 49: a booking first: the closure waits for it');
select is(pg_temp.of('2027-05-18', '08:40') || ' / ' || pg_temp.day('2027-05-18') || ' / ' || private.is_school_day('2027-05-18'),
  'online cancelled by=school holds=0 / empty / false', 'race 49: then cancels it');
select is(pg_temp.meet_up('w2', pg_temp.closes('2027-05-19'), 's60', pg_temp.book('2027-05-19', '08:40')),
  'ok, waits, not_school_day', 'race 49: the closure first: the booking waits, then is refused');
select is(pg_temp.of('2027-05-19', '08:40'), 'none', 'race 49: no appointment is left on that day');

-- The line run twice at the same moment, on a day with an appointment.
select pg_temp.send('s61', pg_temp.book('2027-05-20', '08:40'));
select is(pg_temp.result('s61'), 'ok:pending', 'race 49: student 61 asks for Thursday 20');
select is(pg_temp.meet_up('w2', pg_temp.closes('2027-05-20'), 'w3', pg_temp.closes('2027-05-20')),
  'ok, waits, preview_changed', 'race 49: the same closure twice at once: the second waits, then is refused: the day is already closed');
select is(pg_temp.of('2027-05-20', '08:40') || ' / ' || (select count(*) from private.days_off where day = '2027-05-20'),
  'online cancelled by=school holds=0 / 1', 'race 49: one cancellation, one day off');
select is(pg_temp.mails(61) || ' / ' || (select count(*) from private.outbox where kind = 'closure_notice' and day = '2027-05-20'),
  'closure_cancelled / 1', 'race 49: one e-mail to the student, one line to her');

-- She acts on the day meanwhile.
select pg_temp.send('s62', pg_temp.book('2027-05-21', '08:40'));
select is(pg_temp.result('s62'), 'ok:pending', 'race 49: student 62 asks for Friday 21');
select is(pg_temp.meet_up('d1', pg_temp.her($$cancel_day('2027-05-21', #)$$, 200), 'w2', pg_temp.closes('2027-05-21'), 'rollback'),
  'ok, waits, ok', 'race 49: she cancels the day, but her call fails: the closure waited');
select is(pg_temp.of('2027-05-21', '08:40'), 'online cancelled by=school holds=0', 'race 49: and does it');
select is(pg_temp.mails(62), 'closure_cancelled', 'race 49: and only the school''s e-mail is left');
select is(pg_temp.meet_up('w2', pg_temp.closes('2027-05-24'), 'd1', pg_temp.her($$set_cell('2027-05-24', '11:00', 'open', #)$$, 201), 'rollback'),
  'ok, waits, ok', 'race 49: a closure given up: opening a time, which waited, goes on');
select is(pg_temp.meet_up('w2', pg_temp.closes('2027-05-24'), 'd1', pg_temp.her($$set_cell('2027-05-24', '11:25', 'open', #)$$, 202)),
  'ok, waits, not_school_day', 'race 49: a closure that goes through: it is refused');
select is(pg_temp.day('2027-05-24'), 'empty', 'race 49: nothing is open on that day');

-- A meeting in person recorded while the line runs: nobody had seen it (Codex #4 B5).
select is(pg_temp.meet_up('d1', pg_temp.her($$add_in_person_booking('2027-05-27', '14:30', null, null, #)$$, 203), 'w2', pg_temp.closes('2027-05-27')),
  'ok:confirmed, waits, preview_changed', 'race 49: a meeting in person first: the closure waits, then has to be looked at again');
select ok(private.is_school_day('2027-05-27'), 'race 49: the day is still a school day');
select is(pg_temp.meet_up('w2', pg_temp.closes('2027-05-27'), 'd1', pg_temp.her($$add_in_person_booking('2027-05-27', '14:30', null, null, #)$$, 204)),
  'ok, waits, not_school_day', 'race 49: looked at again, the closure goes through: the next meeting is refused');

-- A day that ends while the line waits: a wrong date by then, nothing is written.
select pg_temp.open('w4', null, '2027-05-26 23:59:59.5');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-05-26'); end $d$ $q$);
select pg_temp.send('w4', pg_temp.closes('2027-05-26'));
select ok(pg_temp.is_waiting('w4', 'h1') and pg_temp.worker_now('w4') < '2027-05-27 00:00', 'race 49: half a second before midnight, closing the day waits');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('w4'), 'day_past', 'race 49: after midnight, the day is over: day_past');
select is_empty($$ select 1 from private.days_off where day = '2027-05-26' $$, 'race 49: and it isn''t a day off');

-- --- 50. A calendar import that crosses a cutoff (Codex #4, second pass, B1) ------------------------------------------------

-- Wednesday 26, half a second before 13:35: the import waits for Friday 28, which
-- closes meanwhile. It decides with the hour it has once it goes on.
select pg_temp.open('w5', null, '2027-05-26 13:34:59.5');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ do $d$ begin perform private.lock_day('2027-05-28'); end $d$ $q$);
select pg_temp.exec('w5', 'begin');
select pg_temp.send('w5', $q$ select private.add_holiday('2027-05-28', 'Fête test', '2026-2027', private.settle_before_import()) $q$);
select ok(pg_temp.is_waiting('w5', 'h1') and pg_temp.worker_now('w5') < '2027-05-26 13:35', 'race 50: just before the cutoff, the import waits for the day');
select pg_sleep(0.6);
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('w5'), 'ok', 'race 50: then goes on, after the cutoff');
select is((select t.r from extensions.dblink('w5', $q$ select to_char(closed_at at time zone 'Asia/Beirut', 'DD HH24:MI') from private.days_closed where day = '2027-05-28' $q$) as t(r text)),
  '26 13:35', 'race 50: the day is recorded as closed, so it can''t reopen and its list goes out');
select pg_temp.exec('w5', 'rollback');

-- --- 51. A student saves a timetable while the account changes, or twice at once ------------------------------------

create function pg_temp.saves(value text) returns text language sql as $f$
  select format('select public.save_my_timetable(%L, gen_random_uuid())', jsonb_build_object('Q1', w, 'Q2', w))
    from (select jsonb_object_agg(d::text, jsonb_build_object('08:40', value::jsonb)) w from generate_series(1, 5) d) x
$f$;
select is(pg_temp.meet_up('s62', pg_temp.saves('true'), 's62b', pg_temp.saves('false')), 'ok, waits, ok',
  'race 51: two taps at once: one after the other')
  from (select pg_temp.open('s62b', '00000000-0000-4000-9000-000000000062', '2027-05-10 10:00')) x;
select is((select t.r from extensions.dblink('setup', $q$ select count(*) || ' ' || min(weeks #>> '{Q1,1,08:40}') from public.timetables where student_id = '00000000-0000-4000-9000-000000000062' $q$) as t(r text)),
  '1 false', 'race 51: one timetable, the last one sent');
-- Saving and deleting at the same moment, on two devices: the last one counts,
-- and a deletion never misses a save still under way (Codex #4 B2).
create function pg_temp.timetable_62() returns text language sql as $f$
  select t.r from extensions.dblink('setup', $q$ select coalesce(min(weeks #>> '{Q1,1,08:40}'), 'none') from public.timetables where student_id = '00000000-0000-4000-9000-000000000062' $q$) as t(r text)
$f$;
select is(pg_temp.meet_up('s62', 'select public.delete_my_timetable(gen_random_uuid())', 's62b', pg_temp.saves('true')), 'ok, waits, ok',
  'race 51: deleting first: the save waits');
select is(pg_temp.timetable_62(), 'true', 'race 51: then is kept');
select pg_temp.exec('setup', $q$ delete from public.timetables where student_id = '00000000-0000-4000-9000-000000000062' $q$);
select is(pg_temp.meet_up('s62', pg_temp.saves('true'), 's62b', 'select public.delete_my_timetable(gen_random_uuid())'), 'ok, waits, ok',
  'race 51: a very first save, not finished: deleting waits for it');
select is(pg_temp.timetable_62(), 'none', 'race 51: and deletes it');
-- The same tap twice at once (the first reply is slow).
select is(pg_temp.meet_up('s62', replace(pg_temp.saves('true'), 'gen_random_uuid()', $$'c5000000-0000-4000-8000-000000000001'$$),
    's62b', replace(pg_temp.saves('true'), 'gen_random_uuid()', $$'c5000000-0000-4000-8000-000000000001'$$)), 'ok, waits, ok',
  'race 51: the same tap sent twice at once: the second waits, and is a success');
select pg_temp.exec('h1', 'begin');
select pg_temp.exec('h1', $q$ delete from public.profiles where id = '00000000-0000-4000-9000-000000000063' $q$);
select pg_temp.send('s63', pg_temp.saves('true'));
select ok(pg_temp.is_waiting('s63', 'h1'), 'race 51: the account is being removed: saving a timetable waits');
select pg_temp.exec('h1', 'commit');
select is(pg_temp.result('s63'), 'no_profile', 'race 51: then a plain refusal, not a database error that names the account');
select is(pg_temp.meet_up('h1', $q$ delete from public.profiles where id = '00000000-0000-4000-9000-000000000062' $q$, 's62', 'select public.delete_my_timetable(gen_random_uuid())'),
  'ok, waits, ok', 'race 51: deleting one''s timetable while the account is being removed: nothing left to delete, no error');

-- --- Clean up -------------------------------------------------------------------------------------

select pg_temp.hang_up('{}');
select pg_temp.exec('setup', pg_temp.cleanup_sql());
select pg_temp.exec('setup', format('update public.settings set slot_minutes = %L, cutoff_time = %L, approval_mode = %L, updated_at = %L',
  :'real_minutes', :'real_cutoff', :'real_approval', :'real_updated_at'));
select is((select concat_ws(' ', slot_minutes, cutoff_time, approval_mode, updated_at) from public.settings),
  concat_ws(' ', :'real_minutes', :'real_cutoff', :'real_approval', :'real_updated_at'), 'her settings are as they were');
select pg_temp.exec('setup', :'real_now_moment');
-- (Asked on the connection that put it back: this session may still have the
-- test clock in its cache.)
select is((select t.d from extensions.dblink('setup', $q$ select pg_get_functiondef('private.now_moment()'::regprocedure) $q$) as t(d text)),
  :'real_now_moment', 'the real clock is back');
select is_empty($$ select 1 from public.slots where id::text like 'a9000000-%'
                       or date in ('2027-01-28', '2027-02-02', '2027-02-03', '2027-03-02', '2027-03-03')
                       or date between '2027-03-08' and '2027-04-02' or date between '2027-05-03' and '2027-05-28' $$, 'the fake slots are gone, those she opened included');
select is_empty($$ select 1 from private.days_closed where day between '2027-03-08' and '2027-04-02' or day between '2027-05-03' and '2027-05-28' $$, 'and the days she closed');
select is_empty($$ select 1 from private.days_off where day between '2027-05-03' and '2027-05-28' and source = 'closure' union all select 1 from private.closures where day between '2027-05-03' and '2027-05-28'
                   union all select 1 from private.outbox where day between '2027-05-03' and '2027-05-28' $$, 'and the school closures, with her lines about them');
select is_empty($$ select 1 from private.grid_requests where request_id::text in (select 'c9000000-0000-4000-8000-' || lpad(n::text, 12, '0') from generate_series(1, 250) n) $$, 'and her clicks');
select is_empty($$ select 1 from public.bookings where student_id is null
                      and request_id::text in (select 'c9000000-0000-4000-8000-' || lpad(n::text, 12, '0') from generate_series(1, 250) n) $$, 'and the meetings she recorded');
select is_empty($$ select 1 from auth.users where id::text like '00000000-0000-4000-9000-%' $$, 'the fake accounts are gone');
select extensions.dblink_disconnect('setup');

select * from finish();
rollback;
