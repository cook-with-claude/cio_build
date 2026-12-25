-- « 50 minutes » given on one of her devices while the other protects or closes
-- the next slot, both orders (docs/architecture.md 14): never a closed or
-- protected time under an appointment.
--
-- It works as 41_booking_races does (read its header first): real connections
-- (dblink), fake rows and a test clock COMMITTED for the length of the file,
-- then removed, each row by its exact id. Smaller, so that little can go wrong
-- between the two:
--   - everything is committed in one go, and removed in one go: a step that
--     fails leaves nothing half done;
--   - a race that raises is a failed test (meet_up catches it), so the clean-up
--     still runs. Only a run that is killed leaves rows and the clock behind:
--     then this file and 41 stop at once and ask for `npm run db:reset`;
--   - her settings aren't touched: on Monday 5 April at 10:00, Wednesday 7 to
--     Friday 9 are open whatever her cutoff hour (noon at the earliest).
--
-- What must happen, and why (20261222100000_counselor_actions.sql): both calls
-- take the day's lock (lock_booking, lock_grid_day) before they look at
-- anything, so the second one waits, then sees what the first one did.
--   - 50 minutes first: the next slot is held, so set_cell answers
--     cell_has_booking. close_day answers « ok » and leaves held slots alone:
--     it only removes free open times, and that is its documented answer.
--   - The next slot protected or closed first: drop_long_requests turns the
--     longer time into « dropped » in the same transaction, so accept_long
--     answers not_requested (long_not_available would mean that a request was
--     still waiting for a slot that is gone). The 25-minute request stays.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;
create extension if not exists dblink with schema extensions;

select plan(16);

select pg_get_functiondef('private.now_moment()'::regprocedure) as real_now_moment \gset

-- Stop here, before anything is committed, if this isn't a local test
-- database, or if something this file would commit or remove is already there.
do $$
begin
  if position('test.clock_offset' in pg_get_functiondef('private.now_moment()'::regprocedure)) > 0 then
    raise exception 'an earlier run of 41_booking_races or 46_long_time_races stopped half-way and left its test clock: run npm run db:reset';
  end if;
  if exists (select 1 from private.config where allowed_domain <> 'example.test')
     or exists (select 1 from auth.users where email not like '%.test') then
    raise exception '46_long_time_races commits fake rows: run it only on a local test database';
  end if;
  if exists (select 1 from public.slots where date between '2027-04-05' and '2027-04-09')
     or exists (select 1 from public.bookings where date between '2027-04-05' and '2027-04-09')
     or exists (select 1 from private.days_closed where day between '2027-04-05' and '2027-04-09')
     or exists (select 1 from public.slots where id::text like 'a4600000-%')
     or exists (select 1 from public.bookings where id::text like 'b4600000-%')
     or exists (select 1 from private.grid_requests where request_id::text like 'c4600000-%')
     or exists (select 1 from auth.users where id::text like '00000000-0000-4000-b000-%')
     or exists (select 1 from private.counselors where email = 'conseillere.long@example.test') then
    raise exception '46_long_time_races needs 5 to 9 April 2027 empty and its own ids unused, and won''t remove what it didn''t create: clear them, or run npm run db:reset';
  end if;
end
$$;

-- --- Helpers (this session only; 41's, shortened) ---------------------------------------

create function pg_temp.exec(name text, query text) returns text language sql as $f$
  select extensions.dblink_exec(name, query)
$f$;

-- A new connection, as the database owner.
create function pg_temp.open(name text) returns void language plpgsql as $f$
begin
  perform extensions.dblink_connect(name, format('host=%s port=%s dbname=%s user=postgres password=postgres',
                                                 host(inet_server_addr()), inet_server_port(), current_database()));
  perform pg_temp.exec(name, 'set lock_timeout = ''10s''');  -- a missing lock turns red, never hangs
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

-- One call on device d1, its transaction left open; the other on d2, seen
-- waiting for a lock that d1 holds (pg_blocking_pids: blocked, not merely
-- slow); then d1 commits. Both answers.
create function pg_temp.meet_up(first_call text, second_call text) returns text language plpgsql as $f$
declare
  pid1     int;
  pid2     int;
  answer   text;
  ended    text;
  waited   boolean;
  deadline timestamptz;
begin
  select t.pid into pid1 from extensions.dblink('d1', 'select pg_backend_pid()') as t(pid int);
  select t.pid into pid2 from extensions.dblink('d2', 'select pg_backend_pid()') as t(pid int);
  perform pg_temp.exec('d1', 'begin');
  perform extensions.dblink_send_query('d1', first_call);
  answer := pg_temp.result('d1');
  perform extensions.dblink_send_query('d2', second_call);
  deadline := clock_timestamp() + interval '5 seconds';
  loop
    waited := pid1 = any (pg_blocking_pids(pid2));
    exit when waited or extensions.dblink_is_busy('d2') = 0 or clock_timestamp() > deadline;
    perform pg_sleep(0.02);
  end loop;
  -- (« false »: a refusal of the commit-time checks is reported, not raised.)
  ended := extensions.dblink_exec('d1', 'commit', false);
  return concat_ws(', ', answer, case when ended is distinct from 'COMMIT' then 'NOT COMMITTED' end,
                   case when waited then 'waits' else 'DID NOT WAIT' end, pg_temp.result('d2'));
exception when others then
  perform extensions.dblink_exec('d1', 'rollback', false);
  return 'raised: ' || sqlerrm;
end
$f$;

-- Her calls, as text. Race n is about booking n; her click n carries id n.
create function pg_temp.fifty(n int) returns text language sql as $f$
  select format('select public.answer_request(%L, ''accept_long'')::text', 'b4600000-0000-4000-8000-' || lpad(n::text, 12, '0'))
$f$;
create function pg_temp.click(action text, n int) returns text language sql as $f$
  select format('select (public.%s)::text', replace(action, '#', quote_literal('c4600000-0000-4000-8000-' || lpad(n::text, 12, '0'))))
$f$;

-- Booking n, the slots it holds as they are now, and the slot 25 minutes after its start.
create function pg_temp.seen(n int) returns text language sql as $f$
  select concat_ws(' ', b.status, b.long_status, to_char(b.start_time, 'HH24:MI') || '-' || to_char(b.end_time, 'HH24:MI'))
         || ', holds ' || coalesce((select string_agg(to_char(s.start_time, 'HH24:MI') || ' ' || s.kind, ' + ' order by h.position)
                                      from public.slot_holds h join public.slots s on s.id = h.slot_id
                                     where h.booking_id = b.id), 'nothing')
         || ', next slot ' || coalesce((select s.kind from public.slots s
                                         where s.date = b.date and s.start_time = b.start_time + interval '25 minutes'), 'closed')
    from public.bookings b where b.id = ('b4600000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$f$;
create function pg_temp.day(d date) returns text language sql as $f$
  select coalesce(string_agg(to_char(start_time, 'HH24:MI') || ' ' || kind, ', ' order by start_time), 'empty') from public.slots where date = d
$f$;

-- --- Setup, committed -------------------------------------------------------------------

-- Every connection is opened before anything is committed.
select pg_temp.open(c) from unnest(array['setup', 'd1', 'd2']) c;

-- One race file at a time on one database: the same session lock as 41, which
-- replaces the same clock.
do $$
begin
  if not (select t.got from extensions.dblink('setup', 'select pg_try_advisory_lock(41, 1)') as t(got boolean)) then
    raise exception '41_booking_races or 46_long_time_races is already running on this database';
  end if;
end
$$;

-- Her account signed in on two devices, on Monday 5 April 2027 at 10:00 (Beirut).
select pg_temp.exec(c, format(
         $q$ do $d$ begin
               perform set_config('test.clock_offset', %L, false);
               perform set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-b000-000000000000", "role": "authenticated"}', false);
             end $d$ $q$,
         (timestamp '2027-04-05 10:00' at time zone 'Asia/Beirut' - clock_timestamp())::text))
  from unnest(array['d1', 'd2']) c;
select pg_temp.exec(c, 'set role authenticated') from unnest(array['d1', 'd2']) c;

-- One string is one transaction: the clock and the rows come together or not at
-- all. Ids: accounts 00000000-0000-4000-b000-… (0 her, 1-6 the students), slots
-- a4600000-… (booking n starts on slot 2n - 1, and slot 2n is the next one; 13
-- and 14 are free times nobody asked for), bookings b4600000-… (1-6), her clicks
-- c4600000-… (1-6). No slot is ever opened by the races.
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

  -- Accounts written past sign-in, its triggers switched off for this statement
  -- (50_sign_in tests them).
  set session_replication_role = replica;
  insert into auth.users (id, email)
  select ('00000000-0000-4000-b000-' || lpad(n::text, 12, '0'))::uuid,
         case when n = 0 then 'conseillere.long@example.test' else format('eleve.long%s@example.test', n) end
    from generate_series(0, 6) n;
  set session_replication_role = origin;
  insert into public.profiles (id, email, full_name)
  values ('00000000-0000-4000-b000-000000000000', 'conseillere.long@example.test', 'Conseillère Long');
  insert into public.profiles (id, email, full_name, class_name, level, class_year)
  select ('00000000-0000-4000-b000-' || lpad(n::text, 12, '0'))::uuid, format('eleve.long%s@example.test', n),
         format('Élève Long %s', n), 'Terminale B', 'terminale', '2026-2027'
    from generate_series(1, 6) n;
  -- The runbook's order: her address, the config row, then the link.
  insert into private.counselors (email) values ('conseillere.long@example.test');
  insert into private.config (allowed_domain, counselor_notify_email)
  select 'example.test', 'conseillere.long@example.test' where not exists (select 1 from private.config);
  update private.counselors set user_id = '00000000-0000-4000-b000-000000000000' where email = 'conseillere.long@example.test';

  insert into public.slots (id, date, start_time, end_time, kind)
  select ('a4600000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid, d::date, t::time, t::time + interval '25 minutes', 'open'
    from (values (1, '2027-04-08', '08:40'),  (2, '2027-04-08', '09:05'),
                 (3, '2027-04-08', '10:05'),  (4, '2027-04-08', '10:30'),
                 (5, '2027-04-08', '11:00'),  (6, '2027-04-08', '11:25'),
                 (7, '2027-04-08', '13:35'),  (8, '2027-04-08', '14:00'),
                 (9, '2027-04-09', '08:40'),  (10, '2027-04-09', '09:05'), (13, '2027-04-09', '10:05'),
                 (11, '2027-04-07', '08:40'), (12, '2027-04-07', '09:05'), (14, '2027-04-07', '10:05')) x (n, d, t);

  -- Six requests, each asking for 50 minutes.
  with b as (
    insert into public.bookings (id, student_id, slot_id, date, start_time, end_time, topic, status, long_status, long_reason, request_id)
    select ('b4600000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid, ('00000000-0000-4000-b000-' || lpad(n::text, 12, '0'))::uuid,
           s.id, s.date, s.start_time, s.end_time, 'sat', 'pending', 'requested', 'dossier', gen_random_uuid()
      from generate_series(1, 6) n
      join public.slots s on s.id = ('a4600000-0000-4000-8000-' || lpad((2 * n - 1)::text, 12, '0'))::uuid
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b;
$q$);

-- --- 1 and 2. « 50 min » and the next slot protected ------------------------------------

select is(pg_temp.meet_up(pg_temp.fifty(1), pg_temp.click($$set_cell('2027-04-08', '09:05', 'protected', #)$$, 1)),
  'ok:confirmed, waits, cell_has_booking', 'race 1: she gives 50 minutes; protecting the second half on her other device waits, then is refused');
select is(pg_temp.seen(1), 'confirmed granted 08:40-09:30, holds 08:40 open + 09:05 open, next slot open',
  'race 1: one appointment on two open slots');

select is(pg_temp.meet_up(pg_temp.click($$set_cell('2027-04-08', '10:30', 'protected', #)$$, 2), pg_temp.fifty(2)),
  'ok, waits, not_requested', 'race 2: she protects the next slot first: « 50 min » waits, then can''t be given');
select is(pg_temp.seen(2), 'pending dropped 10:05-10:30, holds 10:05 open, next slot protected',
  'race 2: her time stays protected, the request stays at 25 minutes');

-- --- 3 and 4. « 50 min » and the next slot closed ---------------------------------------

select is(pg_temp.meet_up(pg_temp.fifty(3), pg_temp.click($$set_cell('2027-04-08', '11:25', 'none', #)$$, 3)),
  'ok:confirmed, waits, cell_has_booking', 'race 3: she gives 50 minutes; closing the second half waits, then is refused');
select is(pg_temp.seen(3), 'confirmed granted 11:00-11:50, holds 11:00 open + 11:25 open, next slot open',
  'race 3: one appointment on two open slots');

select is(pg_temp.meet_up(pg_temp.click($$set_cell('2027-04-08', '14:00', 'none', #)$$, 4), pg_temp.fifty(4)),
  'ok, waits, not_requested', 'race 4: she closes the next slot first: « 50 min » waits, then can''t be given');
select is(pg_temp.seen(4), 'pending dropped 13:35-14:00, holds 13:35 open, next slot closed',
  'race 4: the time stays closed, the request stays at 25 minutes');

-- --- 5 and 6. « 50 min » and the whole day closed ---------------------------------------
-- 10:05 is free on both days: it shows that the day was really closed.

select is(pg_temp.meet_up(pg_temp.fifty(5), pg_temp.click($$close_day('2027-04-09', #)$$, 5)),
  'ok:confirmed, waits, ok', 'race 5: she gives 50 minutes; closing the day on her other device waits, then works');
select is(pg_temp.seen(5), 'confirmed granted 08:40-09:30, holds 08:40 open + 09:05 open, next slot open',
  'race 5: the appointment keeps its two slots');
select is(pg_temp.day('2027-04-09'), '08:40 open, 09:05 open', 'race 5: only the free time (10:05) is gone');

select is(pg_temp.meet_up(pg_temp.click($$close_day('2027-04-07', #)$$, 6), pg_temp.fifty(6)),
  'ok, waits, not_requested', 'race 6: she closes the day first: « 50 min » waits, then can''t be given');
select is(pg_temp.seen(6), 'pending dropped 08:40-09:05, holds 08:40 open, next slot closed',
  'race 6: the request stays at 25 minutes');
select is(pg_temp.day('2027-04-07'), '08:40 open', 'race 6: only the requested time is left');

-- --- Clean up, in one transaction too ---------------------------------------------------

select extensions.dblink_disconnect(c) from unnest(array['d1', 'd2']) c;
select pg_temp.exec('setup', $q$
  delete from public.bookings where id in (select ('b4600000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid from generate_series(1, 6) n);
  delete from public.slots where id in (select ('a4600000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid from generate_series(1, 14) n);
  delete from private.grid_requests where request_id in (select ('c4600000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid from generate_series(1, 6) n);
  delete from private.config where counselor_notify_email = 'conseillere.long@example.test';
  delete from private.counselors where email = 'conseillere.long@example.test';
  delete from auth.users where id in (select ('00000000-0000-4000-b000-' || lpad(n::text, 12, '0'))::uuid from generate_series(0, 6) n);
$q$ || :'real_now_moment');
-- (Asked on the connection that put it back: this session may still have the
-- test clock in its cache.)
select is((select t.d from extensions.dblink('setup', $q$ select pg_get_functiondef('private.now_moment()'::regprocedure) $q$) as t(d text)),
  :'real_now_moment', 'the real clock is back');
select is_empty($$
  select 'slot' from public.slots where id::text like 'a4600000-%' or date between '2027-04-05' and '2027-04-09'
  union all select 'booking' from public.bookings where id::text like 'b4600000-%'
  union all select 'click' from private.grid_requests where request_id::text like 'c4600000-%'
  union all select 'counselor' from private.counselors where email = 'conseillere.long@example.test'
  union all select 'config' from private.config where counselor_notify_email = 'conseillere.long@example.test'
  union all select 'account' from auth.users where id::text like '00000000-0000-4000-b000-%'
  union all select 'profile' from public.profiles where id::text like '00000000-0000-4000-b000-%' $$,
  'nothing this file committed is left');
select extensions.dblink_disconnect('setup');

select * from finish();
rollback;
