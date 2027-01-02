-- The timed job against her, a student, a closure and itself, at the same moment
-- (M4, Codex checkpoints #5 and #4; docs/architecture.md 7.5, 9 and 14).
-- Whoever comes first, there is one result, and at most one e-mail for it.
--
-- It works as 41_booking_races does (read its header first): real connections
-- (dblink), fake rows and a test clock COMMITTED for the length of the file, then
-- removed. "Today" is Monday 14 June 2027: Wednesday 16 closes at 13:35, its
-- « Liste définitive » is due at 13:40. (Tuesday 15 is a holiday, Achoura: if the
-- calendar moves it to the 14th or the 16th, choose another week.)
--   - The job acts on every day, so this file asks for a database with no booking
--     and nothing in the job's own tables, and stops at once otherwise.
--   - A race that raises is a failed test (meet_up catches it), so the clean-up
--     still runs. Only a run that is killed leaves rows and the clock behind:
--     run `npm run db:reset`.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;
create extension if not exists dblink with schema extensions;

select plan(49);

select pg_get_functiondef('private.now_moment()'::regprocedure) as real_now_moment \gset

-- Stop here, before anything is committed, if this isn't a local test database, or
-- if something this file would commit, change or remove is already there.
do $$
begin
  if position('test.clock_offset' in pg_get_functiondef('private.now_moment()'::regprocedure)) > 0 then
    raise exception 'an earlier run of a race test stopped half-way and left its test clock: run npm run db:reset';
  end if;
  if exists (select 1 from private.config where allowed_domain <> 'example.test')
     or exists (select 1 from auth.users where email not like '%.test') then
    raise exception '48_tick_races commits fake rows: run it only on a local test database';
  end if;
  if exists (select 1 from public.bookings) or exists (select 1 from private.outbox) or exists (select 1 from private.lists_sent)
     or exists (select 1 from private.job_state) or exists (select 1 from private.days_closed)
     or exists (select 1 from public.slots where date between '2027-06-07' and '2027-06-20')
     or exists (select 1 from private.closures where day = '2027-06-16')
     or exists (select 1 from private.grid_requests where request_id::text like 'c4800000-%')
     or exists (select 1 from auth.users where id::text like '00000000-0000-4000-d000-%')
     or exists (select 1 from private.counselors where email = 'conseillere.job@example.test') then
    raise exception '48_tick_races needs a database with no booking, no closed day and nothing in the outbox, and won''t remove what it didn''t create: run npm run db:reset';
  end if;
end
$$;

-- --- Helpers (this session only; 41's, shortened) ---------------------------------------

create function pg_temp.exec(name text, query text) returns text language sql as $f$
  select extensions.dblink_exec(name, query)
$f$;

-- A new connection whose clock reads that time today and then runs on: as the
-- database owner, or signed in as account n (0: her, 1 and 2: students).
create function pg_temp.open(name text, clock time, n int default null) returns void language plpgsql as $f$
begin
  perform extensions.dblink_connect(name, format('host=%s port=%s dbname=%s user=postgres password=postgres',
                                                 host(inet_server_addr()), inet_server_port(), current_database()));
  perform pg_temp.exec(name, format('do $d$ begin perform set_config(''test.clock_offset'', %L, false); end $d$',
    (('2027-06-14'::date + clock) at time zone 'Asia/Beirut' - clock_timestamp())::text));
  perform pg_temp.exec(name, 'set lock_timeout = ''10s''');  -- a missing lock turns red, never hangs
  if n is not null then
    perform pg_temp.exec(name, format('set request.jwt.claims = %L',
      json_build_object('sub', '00000000-0000-4000-d000-' || lpad(n::text, 12, '0'), 'role', 'authenticated')::text));
    perform pg_temp.exec(name, 'set role authenticated');
  end if;
end
$f$;

-- The answer of the call sent on `name`: 'ok', 'ok:<status>' for a booking, the
-- error's message, or 'timeout' after 10 seconds.
create function pg_temp.result(name text) returns text language plpgsql as $f$
declare
  deadline timestamptz := clock_timestamp() + interval '10 seconds';
  r   text;
  err text;
begin
  while extensions.dblink_is_busy(name) = 1 loop
    if clock_timestamp() > deadline then
      return 'timeout';
    end if;
    perform pg_sleep(0.02);
  end loop;
  select t.r into r from extensions.dblink_get_result(name, false) as t(r text);
  err := extensions.dblink_error_message(name);
  perform 1 from extensions.dblink_get_result(name, false) as t(r text);  -- end of the result
  if err <> 'OK' then
    return regexp_replace(split_part(err, E'\n', 1), '^ERROR:\s+', '');
  end if;
  return case when r ~ '^\{' then 'ok:' || (r::jsonb ->> 'status') else 'ok' end;
end
$f$;

-- One call on `first`, its transaction left open; the other on `second`, seen
-- waiting for a lock that `first` holds (pg_blocking_pids: blocked, not merely
-- slow); then `first` commits. Both answers.
create function pg_temp.meet_up(first text, first_call text, second text, second_call text) returns text language plpgsql as $f$
declare
  pid1     int;
  pid2     int;
  answer   text;
  ended    text;
  waited   boolean;
  deadline timestamptz;
begin
  select t.pid into pid1 from extensions.dblink(first, 'select pg_backend_pid()') as t(pid int);
  select t.pid into pid2 from extensions.dblink(second, 'select pg_backend_pid()') as t(pid int);
  perform pg_temp.exec(first, 'begin');
  perform extensions.dblink_send_query(first, first_call);
  answer := pg_temp.result(first);
  perform extensions.dblink_send_query(second, second_call);
  deadline := clock_timestamp() + interval '1 second';  -- (the job waits 2 seconds at most)
  loop
    waited := pid1 = any (pg_blocking_pids(pid2));
    exit when waited or extensions.dblink_is_busy(second) = 0 or clock_timestamp() > deadline;
    perform pg_sleep(0.02);
  end loop;
  -- (« false »: a refusal of the commit-time checks is reported, not raised.)
  ended := extensions.dblink_exec(first, 'commit', false);
  return concat_ws(', ', answer, case when ended is distinct from 'COMMIT' then 'NOT COMMITTED' end,
                   case when waited then 'waits' else 'DID NOT WAIT' end, pg_temp.result(second));
exception when others then
  perform extensions.dblink_exec(first, 'rollback', false);
  return 'raised: ' || sqlerrm;
end
$f$;

-- The calls, as text.
create function pg_temp.tick() returns text language sql as $f$ select 'select private.tick()::text'::text $f$;
create function pg_temp.her(action text) returns text language sql as $f$
  select format('select (public.%s)::text', replace(action, '#', quote_literal('c4800000-0000-4000-8000-' || lpad((random() * 1e9)::int::text, 12, '0'))))
$f$;
create function pg_temp.closure() returns text language sql as $f$
  select $q$ select string_agg(l, ' ') from private.close_days('2027-06-16', 1, private.closure_code('2027-06-16', 1, null, private.now_local())) l $q$::text
$f$;

-- What there is to see: Wednesday's appointments, when it closed and when its
-- list is due, and how many e-mails wait: confirmations, and lists for that day.
-- Then the other kinds, if any.
create function pg_temp.seen() returns text language sql as $f$
  select coalesce((select string_agg(concat_ws(' ', b.status, 'by=' || b.cancelled_by), ' + ' order by b.start_time) from public.bookings b where b.date = '2027-06-16'), 'no booking')
         || ' / ' || coalesce((select to_char(c.closed_at at time zone 'Asia/Beirut', 'HH24:MI') || ' ' || to_char(c.list_due_at at time zone 'Asia/Beirut', 'HH24:MI')
                                 from private.days_closed c where c.day = '2027-06-16'), 'open')
         || ' / ' || (select count(*) filter (where o.kind = 'booking_confirmed') || ' confirmed, ' || count(*) filter (where o.kind = 'final_list' and o.day = '2027-06-16') || ' list'
                               || coalesce(' + ' || string_agg(o.kind, ' ' order by o.kind) filter (where o.kind not in ('booking_confirmed', 'final_list')), '')
                        from private.outbox o)
$f$;

-- Everything the races commit, removed. (It asked for empty tables, above.)
create function pg_temp.wipe_sql() returns text language sql as $f$
  select $q$
    delete from public.bookings;
    delete from public.slots where date = '2027-06-16';
    delete from private.outbox;
    delete from private.lists_sent;
    delete from private.job_state;
    delete from private.days_closed;
    delete from private.days_off where day = '2027-06-16' and source = 'closure';
    delete from private.closures where day = '2027-06-16';
    delete from private.grid_requests where request_id::text like 'c4800000-%';
  $q$::text
$f$;
-- Before each race: two open times on Wednesday, a request of student 1 on the
-- first, and the usual hour.
create function pg_temp.scene() returns text language sql as $f$
  select pg_temp.exec('setup', pg_temp.wipe_sql() || $q$
    update public.settings set cutoff_time = '13:35';
    insert into public.slots (id, date, start_time, end_time, kind) values
      ('a4800000-0000-4000-8000-000000000001', '2027-06-16', '08:40', '09:05', 'open'),
      ('a4800000-0000-4000-8000-000000000002', '2027-06-16', '10:05', '10:30', 'open');
    with b as (
      insert into public.bookings (id, student_id, slot_id, date, start_time, end_time, topic, status, request_id)
      values ('b4800000-0000-4000-8000-000000000001', '00000000-0000-4000-d000-000000000001', 'a4800000-0000-4000-8000-000000000001',
              '2027-06-16', '08:40', '09:05', 'sat', 'pending', gen_random_uuid())
      returning id, slot_id)
    insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b;
  $q$)
$f$;

-- --- Setup, committed -------------------------------------------------------------------

-- Every connection is opened before anything is committed. Before the cutoff
-- (13:30), after it (13:36), and once the list is due (13:41).
select pg_temp.open('setup', '13:30');
select pg_temp.open('job', '13:36');
select pg_temp.open('job2', '13:36');
select pg_temp.open('late', '13:41');
select pg_temp.open('late2', '13:41');
select pg_temp.open('her', '13:36', 0);
select pg_temp.open('her_before', '13:30', 0);
select pg_temp.open('s1', '13:36', 1);
select pg_temp.open('s1_tab', '13:36', 1);
select pg_temp.open('s2', '13:36', 2);
select pg_temp.open('s2_before', '13:30', 2);

-- One race file at a time on one database: the same session lock as 41, which
-- replaces the same clock.
do $$
begin
  if not (select t.got from extensions.dblink('setup', 'select pg_try_advisory_lock(41, 1)') as t(got boolean)) then
    raise exception 'another race test is already running on this database';
  end if;
end
$$;

select slot_minutes as real_minutes, cutoff_time as real_cutoff, approval_mode as real_approval, updated_at as real_updated_at
  from public.settings \gset

-- One string is one transaction: the clock and the rows come together or not at all.
select pg_temp.exec('setup', $q$
  create or replace function private.now_moment()
  returns timestamptz
  language sql
  volatile
  set search_path = ''
  as $b$
    select clock_timestamp()
           + coalesce(nullif(current_setting('test.clock_offset', true), '')::interval, interval '0')
  $b$;
  update public.settings set slot_minutes = 25, cutoff_time = '13:35', approval_mode = true;
  -- Accounts written past sign-in, its triggers switched off for this statement
  -- (50_sign_in tests them).
  set session_replication_role = replica;
  insert into auth.users (id, email) values
    ('00000000-0000-4000-d000-000000000000', 'conseillere.job@example.test'),
    ('00000000-0000-4000-d000-000000000001', 'eleve.job1@example.test'),
    ('00000000-0000-4000-d000-000000000002', 'eleve.job2@example.test');
  set session_replication_role = origin;
  insert into public.profiles (id, email, full_name) values
    ('00000000-0000-4000-d000-000000000000', 'conseillere.job@example.test', 'Conseillère Job');
  insert into public.profiles (id, email, full_name, class_name, level, class_year) values
    ('00000000-0000-4000-d000-000000000001', 'eleve.job1@example.test', 'Élève Job 1', 'Terminale B', 'terminale', '2026-2027'),
    ('00000000-0000-4000-d000-000000000002', 'eleve.job2@example.test', 'Élève Job 2', 'Terminale B', 'terminale', '2026-2027');
  insert into private.counselors (email) values ('conseillere.job@example.test');
  insert into private.config (allowed_domain, counselor_notify_email)
  select 'example.test', 'conseillere.job@example.test' where not exists (select 1 from private.config);
  update private.counselors set user_id = '00000000-0000-4000-d000-000000000000' where email = 'conseillere.job@example.test';
$q$);

-- --- 1. Two runs at once ----------------------------------------------------------------------

select pg_temp.scene();
select is(pg_temp.meet_up('late', pg_temp.tick(), 'late2', pg_temp.tick()), 'ok, waits, ok', 'race 1: two runs at once: the second waits');
select is(pg_temp.seen(), 'confirmed / 13:35 13:40 / 1 confirmed, 1 list', 'race 1: one confirmation, one list');

-- --- 2. She moves the cutoff hour, the job late -------------------------------------------------

select pg_temp.scene();
select is(pg_temp.meet_up('job', pg_temp.tick(), 'her', pg_temp.her($$update_settings(#, p_cutoff_time => '18:00')$$)), 'ok, waits, ok', 'race 2: the job first: her new hour waits');
select is(pg_temp.seen(), 'confirmed / 13:35 13:40 / 1 confirmed, 0 list', 'race 2: one confirmation, the list due at 13:40');
select pg_temp.scene();
select is(pg_temp.meet_up('her', pg_temp.her($$update_settings(#, p_cutoff_time => '18:00')$$), 'job', pg_temp.tick()), 'ok, waits, ok', 'race 2: her new hour first: the job waits');
select is(pg_temp.seen(), 'confirmed / 13:35 13:40 / 1 confirmed, 0 list', 'race 2: the same result');
select pg_temp.exec('late', 'do $d$ begin perform private.tick(); end $d$');
select is(pg_temp.seen(), 'confirmed / 13:35 13:40 / 1 confirmed, 1 list', 'race 2: her list goes at its first time, once');

select pg_temp.scene();
select is(pg_temp.meet_up('her_before', pg_temp.her($$update_settings(#, p_cutoff_time => '18:00')$$), 'job', pg_temp.tick()), 'ok, waits, ok', 'race 2: her new hour just in time: the job waits');
select is(pg_temp.seen(), 'pending / open / 0 confirmed, 0 list', 'race 2: then follows it: Wednesday stays open until 18:00');

-- --- 3. « Refuser » at the cutoff ------------------------------------------------------------------

select pg_temp.scene();
select is(pg_temp.meet_up('her_before', pg_temp.her($$answer_request('b4800000-0000-4000-8000-000000000001', 'refuse')$$), 'job', pg_temp.tick()),
  'ok:refused, waits, ok', 'race 3: she refuses just in time: the job waits');
select is(pg_temp.seen(), 'refused / 13:35 13:40 / 0 confirmed, 0 list + request_refused', 'race 3: refused, and no confirmation');
select pg_temp.scene();
select is(pg_temp.meet_up('job', pg_temp.tick(), 'her', pg_temp.her($$answer_request('b4800000-0000-4000-8000-000000000001', 'refuse')$$)),
  'ok, waits, request_expired', 'race 3: the job first: she is told it is too late');
select is(pg_temp.seen(), 'confirmed / 13:35 13:40 / 1 confirmed, 0 list', 'race 3: accepted, one confirmation');

-- --- 4. She cancels the day ----------------------------------------------------------------------------

select pg_temp.scene();
select is(pg_temp.meet_up('job', pg_temp.tick(), 'her', pg_temp.her($$cancel_day('2027-06-16', #)$$)), 'ok, waits, ok', 'race 4: the job first: the cancellation waits');
select is(pg_temp.seen(), 'cancelled by=counselor / 13:35 13:40 / 0 confirmed, 0 list + day_cancelled', 'race 4: the confirmation is taken back');
select pg_temp.scene();
select is(pg_temp.meet_up('her', pg_temp.her($$cancel_day('2027-06-16', #)$$), 'late', pg_temp.tick()), 'ok, waits, ok', 'race 4: she cancels first: the job waits');
select is(pg_temp.seen(), 'cancelled by=counselor / 13:35 13:40 / 0 confirmed, 1 list + day_cancelled', 'race 4: no confirmation, and her list goes');

-- --- 5. The school closes ------------------------------------------------------------------------------------

select pg_temp.scene();
select is(pg_temp.meet_up('job', pg_temp.tick(), 'job2', pg_temp.closure()), 'ok, waits, ok', 'race 5: the job first: the closure waits');
select is(pg_temp.seen(), 'cancelled by=school / 13:35 13:40 / 0 confirmed, 0 list + closure_cancelled closure_notice', 'race 5: the confirmation is taken back');
select pg_temp.scene();
select is(pg_temp.meet_up('job2', pg_temp.closure(), 'late', pg_temp.tick()), 'ok, waits, ok', 'race 5: the closure first: the job waits');
select is(pg_temp.seen(), 'cancelled by=school / 13:35 13:40 / 0 confirmed, 1 list + closure_cancelled closure_notice', 'race 5: no confirmation, and her list goes');

-- --- 6. A student books, or one appointment is cancelled ---------------------------------------------------------------------------

create function pg_temp.book() returns text language sql as $f$
  select 'select public.book_slot(''a4800000-0000-4000-8000-000000000002'', ''sat'', null, null, null, gen_random_uuid())::text'::text
$f$;
create function pg_temp.cancel() returns text language sql as $f$
  select 'select public.cancel_my_booking(''b4800000-0000-4000-8000-000000000001'', ''malade'')::text'::text
$f$;
select pg_temp.scene();
select is(pg_temp.meet_up('s2_before', pg_temp.book(), 'job', pg_temp.tick()), 'ok:pending, waits, ok', 'race 6: a request sent just in time: the job waits');
select is(pg_temp.seen(), 'confirmed + confirmed / 13:35 13:40 / 2 confirmed, 0 list', 'race 6: then accepts it with the other');
select pg_temp.scene();
select is(pg_temp.meet_up('job', pg_temp.tick(), 's2', pg_temp.book()), 'ok, waits, day_closed', 'race 6: the job first: the request waits, then is refused');
select pg_temp.scene();
select is(pg_temp.meet_up('s1', pg_temp.cancel(), 'job', pg_temp.tick()), 'ok:cancelled, waits, ok', 'race 6: a late cancellation first: the job waits');
select is(pg_temp.seen(), 'cancelled by=student / 13:35 13:40 / 0 confirmed, 0 list + late_cancellation', 'race 6: and confirms nothing');
select pg_temp.scene();
select is(pg_temp.meet_up('job', pg_temp.tick(), 's1', pg_temp.cancel()), 'ok, waits, ok:cancelled', 'race 6: the job first: the cancellation waits, then goes through');
select is(pg_temp.seen(), 'cancelled by=student / 13:35 13:40 / 0 confirmed, 0 list + late_cancellation', 'race 6: the confirmation is taken back, and she is told');
select pg_temp.scene();
select is(pg_temp.meet_up('s1', pg_temp.cancel(), 's1_tab', pg_temp.cancel()), 'ok:cancelled, waits, ok:cancelled', 'race 6: the same late cancellation from two tabs: the second waits');
select is(pg_temp.seen(), 'cancelled by=student / open / 0 confirmed, 0 list + late_cancellation', 'race 6: she is told once');
create function pg_temp.she_cancels() returns text language sql as $f$
  select 'select public.cancel_booking(''b4800000-0000-4000-8000-000000000001'', true)::text'::text
$f$;
select pg_temp.scene();
select is(pg_temp.meet_up('job', pg_temp.tick(), 'her', pg_temp.she_cancels()), 'ok, waits, ok:cancelled', 'race 6: the job first: her own cancellation waits');
select is(pg_temp.seen(), 'cancelled by=counselor / 13:35 13:40 / 0 confirmed, 0 list + booking_cancelled', 'race 6: the student reads « annulé », not « confirmé »');
select pg_temp.scene();
select is(pg_temp.meet_up('her', pg_temp.she_cancels(), 'job', pg_temp.tick()), 'ok:cancelled, waits, ok', 'race 6: she cancels first: the job waits');
select is(pg_temp.seen(), 'cancelled by=counselor / 13:35 13:40 / 0 confirmed, 0 list + booking_cancelled', 'race 6: the same result');

-- --- 7. She copies a week, which locks 14 days -------------------------------------------------------------------

select pg_temp.scene();
select is(pg_temp.meet_up('job', pg_temp.tick(), 'her', pg_temp.her($$copy_previous_week('2027-06-14', #)$$)), 'ok, waits, ok', 'race 7: the job first: the copy waits');
select pg_temp.scene();
select is(pg_temp.meet_up('her', pg_temp.her($$copy_previous_week('2027-06-14', #)$$), 'job', pg_temp.tick()), 'ok, waits, ok', 'race 7: the copy first: the job waits');
select is(pg_temp.seen(), 'confirmed / 13:35 13:40 / 1 confirmed, 0 list', 'race 7: then does its work');

-- --- 8. Someone holds one day for too long -----------------------------------------------------------------------------
-- (A transaction left open in the SQL editor.) The other days go on; that one is
-- left for the next run.

select pg_temp.scene();
select pg_temp.exec('late', 'set lock_timeout = 0');  -- its own limit (2 seconds) is what is tested
select pg_temp.exec('late', 'set statement_timeout = ''5s''');
select pg_temp.exec('setup', 'begin');
select pg_temp.exec('setup', 'do $d$ begin perform private.lock_day(''2027-06-16''); end $d$');
select extensions.dblink_send_query('late', pg_temp.tick());
select is(pg_temp.result('late'), 'ok', 'race 8: Wednesday is held: the job doesn''t wait for ever');
select is(pg_temp.seen() || ' / ' || (select string_agg(day::text, ' ') from private.lists_sent), 'pending / open / 0 confirmed, 0 list / 2027-06-14', 'race 8: Wednesday is left as it was, Monday is done');
select is((select concat_ws(' ', last_success is null, last_error, failed_days) from private.job_state), 't 55P03 {2027-06-16}', 'race 8: and the job says which day it couldn''t do');
select pg_temp.exec('setup', 'commit');
select pg_temp.exec('late', 'do $d$ begin perform private.tick(); end $d$');
select is(pg_temp.seen(), 'confirmed / 13:35 13:40 / 1 confirmed, 1 list', 'race 8: the next run does it');

-- Every day held: the job doesn't add the waits up (she waits behind it).
select pg_temp.scene();
select pg_temp.exec('late', 'set statement_timeout = ''3500ms''');
select pg_temp.exec('setup', 'begin');
select pg_temp.exec('setup', 'do $d$ begin perform private.lock_day(d::date) from generate_series(date ''2027-06-14'', date ''2027-06-17'', ''1 day'') d; end $d$');
select extensions.dblink_send_query('late', pg_temp.tick());
select is(pg_temp.result('late'), 'ok', 'race 8: every day is held: the job still ends within seconds');
select pg_temp.exec('setup', 'commit');
select is((select failed_days::text from private.job_state), '{2027-06-14,2027-06-15,2027-06-16,2027-06-17}', 'race 8: and names them all');

-- --- 9. The hour passes while the job waits (Codex 2026-12-26) -------------------------------------------------------------
-- It starts 0.7 second before `edge`, waits for Wednesday until just after it, and
-- must go by the time after the wait: a clock read before the locks turns this red.

create function pg_temp.crosses(edge time) returns text language plpgsql as $f$
declare
  pid_setup int;
  pid_job   int;
  starts    timestamptz;
  waited    boolean := false;
  answer    text;
begin
  select t.pid into pid_setup from extensions.dblink('setup', 'select pg_backend_pid()') as t(pid int);
  select t.pid into pid_job from extensions.dblink('job', 'select pg_backend_pid()') as t(pid int);
  perform pg_temp.exec('setup', 'begin');
  perform pg_temp.exec('setup', 'do $d$ begin perform private.lock_day(''2027-06-16''); end $d$');
  starts := clock_timestamp();
  perform pg_temp.exec('job', format('do $d$ begin perform set_config(''test.clock_offset'', %L, false); end $d$',
    (('2027-06-14'::date + edge) at time zone 'Asia/Beirut' - interval '0.7 seconds' - starts)::text));
  perform extensions.dblink_send_query('job', pg_temp.tick());
  while not waited and clock_timestamp() < starts + interval '0.6 seconds' loop
    waited := pid_setup = any (pg_blocking_pids(pid_job));
    perform pg_sleep(0.02);
  end loop;
  perform pg_sleep(greatest(0, extract(epoch from starts + interval '0.9 seconds' - clock_timestamp())));
  perform pg_temp.exec('setup', 'commit');
  answer := pg_temp.result('job');
  return concat_ws(', ', case when waited then 'waits before the hour' else 'DID NOT WAIT IN TIME' end, answer);
end
$f$;
select pg_temp.scene();
select is(pg_temp.crosses('13:35'), 'waits before the hour, ok', 'race 9: 13:35 passes while the job waits');
select is(pg_temp.seen(), 'confirmed / 13:35 13:40 / 1 confirmed, 0 list', 'race 9: Wednesday closes in that same run');
select is(pg_temp.crosses('13:40'), 'waits before the hour, ok', 'race 9: 13:40 passes while the job waits');
select is(pg_temp.seen(), 'confirmed / 13:35 13:40 / 1 confirmed, 1 list', 'race 9: her list goes in that same run');

-- --- Clean up, in one transaction too -------------------------------------------------------------------------------------

select extensions.dblink_disconnect(c) from unnest(extensions.dblink_get_connections()) c where c <> 'setup';
select pg_temp.exec('setup', pg_temp.wipe_sql() || format($q$
  update public.settings set slot_minutes = %L, cutoff_time = %L, approval_mode = %L, updated_at = %L;
  delete from private.config where counselor_notify_email = 'conseillere.job@example.test';
  delete from private.counselors where email = 'conseillere.job@example.test';
  delete from auth.users where id::text like '00000000-0000-4000-d000-%%';
$q$, :'real_minutes', :'real_cutoff', :'real_approval', :'real_updated_at') || :'real_now_moment');
-- (Asked on the connection that put it back: this session may still have the
-- test clock in its cache.)
select is((select t.d from extensions.dblink('setup', $q$ select pg_get_functiondef('private.now_moment()'::regprocedure) $q$) as t(d text)),
  :'real_now_moment', 'the real clock is back');
select is_empty($$
  select 'booking' from public.bookings
  union all select 'slot' from public.slots where date between '2027-06-07' and '2027-06-20'
  union all select 'outbox' from private.outbox
  union all select 'list' from private.lists_sent
  union all select 'job' from private.job_state
  union all select 'closed day' from private.days_closed
  union all select 'closure' from private.closures
  union all select 'click' from private.grid_requests where request_id::text like 'c4800000-%'
  union all select 'counselor' from private.counselors where email = 'conseillere.job@example.test'
  union all select 'account' from auth.users where id::text like '00000000-0000-4000-d000-%'
  union all select 'config' from private.config where counselor_notify_email = 'conseillere.job@example.test' $$,
  'nothing this file committed is left');
select extensions.dblink_disconnect('setup');

select * from finish();
rollback;
