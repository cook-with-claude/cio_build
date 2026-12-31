-- The counselor's reads and first actions, called the way the browser will
-- call them: signed in (role authenticated, the id in the token), one rule at
-- a time (M1, Codex checkpoint #4; docs/architecture.md 6, 7.5, 8).
-- Two people at the same moment: 41_booking_races, races 20 and up.
--
-- The clock is replaced as in 40_book_slot (setting test.now, Beirut time),
-- inside this rolled-back transaction only.
--
-- Fake data only (rule 6). "Today" is Mon 2027-01-11 10:00: Wed 13 is still
-- open to students (cutoff Mon 13:35), Tue 12 closed on Sunday. Mon 2027-02-08
-- is made a closure below. Weeks have 25-minute slots, except Mon 25 January.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(194);

-- Commit-time checks run at the end of each statement.
set constraints all immediate;

create or replace function private.now_moment()
returns timestamptz
language sql
volatile
set search_path = ''
as $$
  select current_setting('test.now')::timestamp at time zone 'Asia/Beirut'
$$;
select set_config('test.now', '2027-01-11 10:00', true);

-- --- Helpers (this session only) ------------------------------------------------------

-- Signs in as the account whose id ends with `k`.
create function pg_temp.sign_in(k text) returns void language sql as $f$
  select set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-8000-0000000000' || k, 'role', 'authenticated')::text, true)
$f$;

-- The answer of a call: its text, 'done' for a function that returns nothing,
-- or the error's message. Anything more in the error (another code than ours,
-- a detail, which could hold a student's words) is added, so it fails the test.
create function pg_temp.call(query text) returns text language plpgsql as $f$
declare
  r text; msg text; det text; hint text; state text;
begin
  execute query into r;
  return coalesce(nullif(r, ''), 'done');
exception when others then
  get stacked diagnostics msg = message_text, det = pg_exception_detail, hint = pg_exception_hint,
                          state = returned_sqlstate;
  return msg || case when state <> 'P0001' then ' [' || state || ']' else '' end
             || case when det || hint <> '' then ' [detail]' else '' end;
end
$f$;

-- One day's slots and one booking, read as the owner whoever is signed in.
create function pg_temp.grid(d date) returns text language sql security definer as $f$
  select coalesce(string_agg(to_char(s.start_time, 'HH24:MI') || ' ' || s.kind, ', ' order by s.start_time), 'empty')
    from public.slots s where s.date = d
$f$;
create function pg_temp.bk(k text) returns text language sql security definer as $f$
  select concat_ws(' ', b.status, b.long_status, to_char(b.start_time, 'HH24:MI') || '-' || to_char(b.end_time, 'HH24:MI'),
                   'holds=' || (select count(*) from public.slot_holds h where h.booking_id = b.id),
                   'by=' || b.cancelled_by, case when b.auto_accepted then 'auto' end)
    from public.bookings b where b.id = ('b2000000-0000-4000-8000-0000000000' || k)::uuid
$f$;
create function pg_temp.answer(k text, answer text) returns text language sql as $f$
  select pg_temp.call(format('select (public.answer_request(%L, %L)) ->> ''status''',
                             'b2000000-0000-4000-8000-0000000000' || k, answer))
$f$;
create function pg_temp.cancel(k text, close_slot boolean) returns text language sql as $f$
  select pg_temp.call(format('select (public.cancel_booking(%L, %L)) ->> ''status''',
                             'b2000000-0000-4000-8000-0000000000' || k, close_slot))
$f$;

-- --- Fake people --------------------------------------------------------------------
-- e5: her linked account; e6: a second one; c4: a student whose address was
-- stored as a counselor's but who hasn't signed in since; 07: no profile;
-- 10-39: students in Terminale.
set local session_replication_role = replica;
insert into auth.users (id, email)
select ('00000000-0000-4000-8000-0000000000' || k)::uuid, 'compte.' || k || '@example.test'
  from (select unnest(array['e5', 'e6', 'c4', '07']) union all select n::text from generate_series(10, 39) n) x (k);
set local session_replication_role = origin;

insert into public.profiles (id, email, full_name)
select ('00000000-0000-4000-8000-0000000000' || k)::uuid, 'compte.' || k || '@example.test', 'Conseillère Test ' || k
  from unnest(array['e5', 'e6']) k;
insert into public.profiles (id, email, full_name, class_name, level, class_year)
select ('00000000-0000-4000-8000-0000000000' || k)::uuid, 'compte.' || k || '@example.test', 'Élève Test ' || k,
       'Terminale B', 'terminale', '2026-2027'
  from (select 'c4' union all select n::text from generate_series(10, 39) n) x (k);

insert into private.counselors (email)
values ('compte.e5@example.test'), ('compte.e6@example.test'), ('compte.c4@example.test');
insert into private.config (allowed_domain, counselor_notify_email) values ('example.test', 'compte.e5@example.test');
update private.counselors set user_id = '00000000-0000-4000-8000-0000000000e5' where email = 'compte.e5@example.test';
update private.counselors set user_id = '00000000-0000-4000-8000-0000000000e6' where email = 'compte.e6@example.test';

-- A booking written as book_slot writes it: student `k` (also the end of the
-- booking's id) on the slot of `d` at `t`.
create function pg_temp.fixture(k text, d date, t time, status text, long text default null) returns void
language sql as $f$
  with s as (select * from public.slots where date = d and start_time = t),
  b as (
    insert into public.bookings (id, student_id, slot_id, date, start_time, end_time, topic, topic_other, status,
                                 long_status, long_reason, long_reason_other, request_id)
    select ('b2000000-0000-4000-8000-0000000000' || k)::uuid, ('00000000-0000-4000-8000-0000000000' || k)::uuid,
           s.id, d, t, s.end_time, 'autre', 'Mot secret', status, long,
           case when long is not null then 'autre' end, case when long is not null then 'Raison secrète' end,
           gen_random_uuid()
      from s
    returning *)
  insert into public.slot_holds (slot_id, booking_id, position) select b.slot_id, b.id, 1 from b
$f$;

-- --- Who may call ------------------------------------------------------------------------

create temporary table calls (n int, query text);
insert into calls values
  (1, 'select public.counselor_slots()'),
  (2, 'select public.counselor_bookings()'),
  (4, $$ select public.set_cell('2027-01-13', '08:40', 'open', gen_random_uuid()) $$),
  (5, $$ select public.open_day('2027-01-13', gen_random_uuid()) $$),
  (6, $$ select public.close_day('2027-01-13', gen_random_uuid()) $$),
  (7, $$ select public.answer_request(gen_random_uuid(), 'accept') $$),
  (8, $$ select public.cancel_booking(gen_random_uuid(), true) $$);
grant select on calls to anon, authenticated;

set local role anon;
select is((select count(*)::int from calls where pg_temp.call(query) ~ '^permission denied for function .* \[42501\]$'), 7,
  'signed out (anon): none of the seven functions can even be called');
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"role": "authenticated"}', true);
select is((select string_agg(distinct pg_temp.call(query), ',') from calls), 'not_signed_in',
  'a token without a user: not_signed_in, everywhere');
select pg_temp.sign_in('10');
select is((select string_agg(distinct pg_temp.call(query), ',') from calls), 'not_counselor',
  'a student: not_counselor, everywhere');
select is(pg_temp.call($$ select public.set_cell(null, null, 'x', gen_random_uuid()) $$), 'not_counselor',
  'a student sending nonsense: still not_counselor (the caller is checked first)');
select pg_temp.sign_in('07');
select is((select string_agg(distinct pg_temp.call(query), ',') from calls), 'not_counselor',
  'an account with no profile: not_counselor, everywhere');
select pg_temp.sign_in('c4');
select is((select string_agg(distinct pg_temp.call(query), ',') from calls), 'not_counselor',
  'an address stored as hers but not linked by a sign-in yet: not_counselor, everywhere');
reset role;
select is(pg_temp.grid('2027-01-13'), 'empty', 'and nothing was opened');

-- --- set_cell -------------------------------------------------------------------------------

set local role authenticated;
select pg_temp.sign_in('e5');
select throws_ok($$ select * from public.slots $$, '42501', null, 'she has no direct read on the slots either (only counselor_slots())');
select throws_ok($$ select * from public.bookings $$, '42501', null, 'nor on the bookings');

select is(pg_temp.call(q), 'bad_request', 'set_cell, ' || what || ': bad_request')
  from (values ('no date', $$ select public.set_cell(null, '08:40', 'open', gen_random_uuid()) $$),
               ('a date with no end', $$ select public.set_cell('infinity', '08:40', 'open', gen_random_uuid()) $$),
               ('no time', $$ select public.set_cell('2027-01-13', null, 'open', gen_random_uuid()) $$),
               ('no kind', $$ select public.set_cell('2027-01-13', '08:40', null, gen_random_uuid()) $$),
               ('no request id', $$ select public.set_cell('2027-01-13', '08:40', 'open', null) $$),
               ('an unknown kind', $$ select public.set_cell('2027-01-13', '08:40', 'closed', gen_random_uuid()) $$)) x (what, q);
select is(pg_temp.call(q), 'bad_request', what || ': bad_request')
  from (values ('open_day with no date', $$ select public.open_day(null, gen_random_uuid()) $$),
               ('open_day, a date with no end', $$ select public.open_day('-infinity', gen_random_uuid()) $$),
               ('open_day with no request id', $$ select public.open_day('2027-01-13', null) $$),
               ('close_day with no request id', $$ select public.close_day('2027-01-13', null) $$),
               ('close_day with no date', $$ select public.close_day(null, gen_random_uuid()) $$),
               ('close_day, a date with no end', $$ select public.close_day('infinity', gen_random_uuid()) $$),
               ('answer_request with no booking', $$ select public.answer_request(null, 'accept') $$),
               ('answer_request with no answer', $$ select public.answer_request(gen_random_uuid(), null) $$),
               ('answer_request, an unknown answer', $$ select public.answer_request(gen_random_uuid(), 'yes') $$),
               ('cancel_booking with no booking', $$ select public.cancel_booking(null, true) $$),
               ('cancel_booking without saying if the slot closes', $$ select public.cancel_booking(gen_random_uuid(), null) $$)) x (what, q);

select is(pg_temp.call($$ select public.set_cell('2027-01-13', '08:40', 'open', gen_random_uuid()) $$), 'done', 'she opens Wednesday 08:40');
select is(pg_temp.call($$ select public.set_cell('2027-01-13', '08:40', 'open', gen_random_uuid()) $$), 'done', 'sent again: the same');
select is(pg_temp.grid('2027-01-13'), '08:40 open', 'one slot, still open (a state, not a toggle)');
select is(pg_temp.call($$ select public.set_cell('2027-01-13', '08:40', 'protected', gen_random_uuid()) $$), 'done', 'she protects it');
select is(pg_temp.grid('2027-01-13'), '08:40 protected', 'it is protected');
select is(pg_temp.call($$ select public.set_cell('2027-01-13', '08:40', 'none', gen_random_uuid()) $$), 'done', 'she closes it');
select is(pg_temp.call($$ select public.set_cell('2027-01-13', '08:40', 'none', gen_random_uuid()) $$), 'done', 'closing a closed time: nothing to do');
select is(pg_temp.grid('2027-01-13'), 'empty', 'it is closed');
select is(pg_temp.call($$ select public.set_cell('2027-01-13', '07:45', 'open', gen_random_uuid()) $$), 'done', 'she can open 7:45 herself');
select is(pg_temp.grid('2027-01-13'), '07:45 open', 'and it is open');

select is(pg_temp.call(format('select public.set_cell(%L, %L, ''open'', gen_random_uuid())', d, t)), e, what)
  from (values ('2027-01-13', '11:55', 'bad_slot_time', 'lunch (11:55) can''t be opened'),
               ('2027-01-13', '12:00', 'bad_slot_time', 'nor 12:00'),
               ('2027-01-13', '08:45', 'bad_slot_time', 'a time off the bell grid'),
               ('2027-01-13', '09:30', 'bad_slot_time', 'a time whose slot would cross a bell (9:35)'),
               ('2027-01-13', '15:00', 'bad_slot_time', 'the end of the day (15:00)'),
               ('2027-01-13', '08:40:30', 'bad_slot_time', 'a time with seconds'),
               ('2027-01-16', '08:40', 'not_school_day', 'a Saturday'),
               ('2026-12-25', '08:40', 'day_past', 'a day gone by'),
               ('2027-01-10', '08:40', 'day_past', 'yesterday'),
               ('2030-01-14', '08:40', 'not_school_day', 'a day outside every listed school year')) x (d, t, e, what);
select is(pg_temp.call($$ select public.set_cell('2027-01-10', '08:40', 'none', gen_random_uuid()) $$), 'day_past', 'yesterday can''t be closed either');
select is(pg_temp.call($$ select public.set_cell('2027-01-11', '14:30', 'protected', gen_random_uuid()) $$), 'done', 'today can still be changed');

-- Midnight in Beirut (22:00 UTC the day before).
select set_config('test.now', '2027-01-11 23:59:59', true);
select is(pg_temp.call($$ select public.set_cell('2027-01-11', '14:30', 'none', gen_random_uuid()) $$), 'done', '23:59:59: Monday is still today');
select set_config('test.now', '2027-01-12 00:00', true);
select is(pg_temp.call($$ select public.set_cell('2027-01-11', '14:30', 'open', gen_random_uuid()) $$), 'day_past', 'midnight in Beirut: Monday is over');
select set_config('test.now', '2027-01-11 10:00', true);

-- A retry of a click whose reply was lost, after she changed her mind on
-- another device (Codex #4 B1): the newer choice stays. Tuesday 12.
create function pg_temp.click(call text, id int) returns text language sql as $f$
  select pg_temp.call(format('select public.%s, %L)', call, 'c2000000-0000-4000-8000-00000000000' || id))
$f$;
select is(pg_temp.click($$set_cell('2027-01-12', '10:05', 'open'$$, 1), 'done', 'click 1: she opens Tuesday 10:05');
select is(pg_temp.click($$set_cell('2027-01-12', '10:05', 'protected'$$, 2), 'done', 'click 2, on her phone: she protects it');
select is(pg_temp.click($$set_cell('2027-01-12', '10:05', 'open'$$, 1), 'done', 'click 1 is sent again: success');
select is(pg_temp.grid('2027-01-12'), '10:05 protected', 'and her protected time stays protected');
select is(pg_temp.click($$set_cell('2027-01-12', '10:05', 'protected'$$, 3), 'done', 'click 3 changes nothing (already protected)');
select is(pg_temp.click($$set_cell('2027-01-12', '10:05', 'none'$$, 4), 'done', 'click 4: she closes it');
select is(pg_temp.click($$set_cell('2027-01-12', '10:05', 'protected'$$, 3), 'done', 'click 3 is sent again');
select is(pg_temp.grid('2027-01-12'), 'empty', 'a click that had changed nothing is remembered too: it stays closed');
select is(pg_temp.click($$open_day('2027-01-12'$$, 5), 'done', 'click 5: she opens the whole day');
select is(pg_temp.click($$set_cell('2027-01-12', '08:40', 'none'$$, 6), 'done', 'click 6: then closes 08:40');
select is(pg_temp.click($$open_day('2027-01-12'$$, 5), 'done', 'click 5 is sent again');
select doesnt_match(pg_temp.grid('2027-01-12'), '08:40', '08:40 stays closed');
select is(pg_temp.click($$close_day('2027-01-12'$$, 7), 'done', 'click 7: she closes the whole day');
select is(pg_temp.click($$set_cell('2027-01-12', '09:05', 'open'$$, 8), 'done', 'click 8: then opens 09:05');
select is(pg_temp.click($$close_day('2027-01-12'$$, 7), 'done', 'click 7 is sent again');
select is(pg_temp.grid('2027-01-12'), '07:45 protected, 09:05 open', '09:05 stays open');
select is(pg_temp.click($$set_cell('2027-01-12', '11:55', 'open'$$, 9), 'bad_slot_time', 'click 9 is refused');
select is(pg_temp.click($$set_cell('2027-01-12', '11:25', 'open'$$, 9), 'done', 'a refused click isn''t remembered: its id still works');
select matches(pg_temp.grid('2027-01-12'), '11:25 open', 'and the time is opened');

select is(pg_temp.click($$set_cell('2027-01-13', '11:25', 'open'$$, 9), 'bad_request', 'an id already used for another day: bad_request, never a false success');
select is(pg_temp.click($$set_cell('2027-01-12', '11:00', 'open'$$, 9), 'bad_request', 'nor for another time');
select is(pg_temp.click($$close_day('2027-01-12'$$, 9), 'bad_request', 'nor for another action');
select matches(pg_temp.grid('2027-01-12'), '09:05 open.*11:25 open', 'and nothing was changed');

-- A week keeps its slot length; an empty week takes her setting.
reset role;
update public.settings set slot_minutes = 30;
set local role authenticated;
select is(pg_temp.call($$ select public.set_cell('2027-01-14', '08:40', 'open', gen_random_uuid()) $$), 'done', 'her setting is now 30 minutes; she opens Thursday of a 25-minute week');
select is(pg_temp.call($$ select public.set_cell('2027-01-25', '08:40', 'open', gen_random_uuid()) $$), 'done', 'and a Monday in an empty week');
reset role;
select results_eq(
  $$ select date, end_time from public.slots where start_time = '08:40' order by date $$,
  $$ values (date '2027-01-14', time '09:05'), (date '2027-01-25', time '09:10') $$,
  'the prepared week stays at 25 minutes, the empty one gets 30');
set local role authenticated;
select is(pg_temp.call($$ select public.set_cell('2027-01-26', '09:05', 'open', gen_random_uuid()) $$), 'bad_slot_time',
  'a start of the 25-minute grid in a 30-minute week: bad_slot_time');
reset role;
update public.settings set slot_minutes = 25;

-- A day that became a closure: what is left can be cleared, nothing opened.
insert into public.slots (date, start_time, end_time, kind) values
  ('2027-02-08', '08:40', '09:05', 'open'), ('2027-02-08', '09:05', '09:30', 'protected');
insert into private.days_off (day, label, source) values ('2027-02-08', 'Fermeture exceptionnelle', 'closure')
  on conflict (day) do nothing;
set local role authenticated;
select is(pg_temp.call($$ select public.set_cell('2027-02-08', '09:05', 'open', gen_random_uuid()) $$), 'not_school_day',
  'a closure: protected time left there can''t be turned into an open slot');
select is(pg_temp.call($$ select public.open_day('2027-02-08', gen_random_uuid()) $$), 'not_school_day', 'nor the day opened');
select is(pg_temp.call($$ select public.set_cell('2027-02-08', '09:05', 'none', gen_random_uuid()) $$), 'done', 'but it can be cleared');
select is(pg_temp.call($$ select public.close_day('2027-02-08', gen_random_uuid()) $$), 'done', 'and so can the day');
select is(pg_temp.grid('2027-02-08'), 'empty', 'nothing is left on it');

-- --- open_day, close_day ------------------------------------------------------------------------

select is(pg_temp.call($$ select public.open_day('2027-01-15', gen_random_uuid()) $$), 'done', 'she opens Friday');
select is(pg_temp.grid('2027-01-15'),
  '07:45 protected, 08:10 open, 08:40 open, 09:05 open, 09:35 open, 10:05 open, 10:30 open, 11:00 open, 11:25 open, '
  '12:25 open, 12:50 open, 13:35 open, 14:00 open, 14:30 open',
  'every time of the bell grid is open, lunch left out, and 7:45 is protected');
select is(pg_temp.call($$ select public.set_cell('2027-01-15', '07:45', 'open', gen_random_uuid()) $$), 'done', 'setup: she opens 7:45');
select is(pg_temp.call($$ select public.set_cell('2027-01-15', '08:10', 'protected', gen_random_uuid()) $$), 'done', 'setup: she protects 08:10');
select is(pg_temp.call($$ select public.set_cell('2027-01-15', '08:40', 'none', gen_random_uuid()) $$), 'done', 'setup: she closes 08:40');
select is(pg_temp.call($$ select public.open_day('2027-01-15', gen_random_uuid()) $$), 'done', 'she opens Friday again, after three changes');
select matches(pg_temp.grid('2027-01-15'), '^07:45 open, 08:10 protected, 08:40 open, 09:05 open',
  'the 7:45 she opened stays open, her protected time stays, only the empty time is filled');
select is(pg_temp.call($$ select public.open_day('2027-01-16', gen_random_uuid()) $$), 'not_school_day', 'a Saturday can''t be opened');
select is(pg_temp.call($$ select public.open_day('2027-01-08', gen_random_uuid()) $$), 'day_past', 'nor a past day');
select is(pg_temp.call($$ select public.close_day('2027-01-08', gen_random_uuid()) $$), 'day_past', 'a past day can''t be closed');

reset role;
select pg_temp.fixture('10', '2027-01-15', '10:05', 'pending', 'requested');  -- could get 10:30 too
select pg_temp.fixture('11', '2027-01-15', '11:00', 'confirmed');
set local role authenticated;
select is(pg_temp.call($$ select public.set_cell('2027-01-15', '11:00', 'none', gen_random_uuid()) $$), 'cell_has_booking', 'a booked time can''t be closed');
select is(pg_temp.call($$ select public.set_cell('2027-01-15', '11:00', 'protected', gen_random_uuid()) $$), 'cell_has_booking', 'nor protected');
select is(pg_temp.call($$ select public.set_cell('2027-01-15', '10:05', 'none', gen_random_uuid()) $$), 'cell_has_booking', 'nor a requested one');
select is(pg_temp.call($$ select public.set_cell('2027-01-15', '11:00', 'open', gen_random_uuid()) $$), 'done', 'asking for « open » on it: it is already');
select is(pg_temp.bk('10'), 'pending requested 10:05-10:30 holds=1', 'the longer request still waits');
select is(pg_temp.call($$ select public.set_cell('2027-01-15', '11:25', 'none', gen_random_uuid()) $$), 'done', 'closing another time');
select is(pg_temp.bk('10'), 'pending requested 10:05-10:30 holds=1', 'doesn''t touch it');
select is(pg_temp.call($$ select public.close_day('2027-01-15', gen_random_uuid()) $$), 'done', 'she closes Friday');
select is(pg_temp.grid('2027-01-15'), '08:10 protected, 10:05 open, 11:00 open', 'the two appointments and her protected time stay');
select is(pg_temp.bk('10'), 'pending dropped 10:05-10:30 holds=1', 'the next slot is gone: the longer time is dropped, the request stays');
select is(pg_temp.call($$ select public.set_cell('2027-01-15', '10:30', 'open', gen_random_uuid()) $$), 'done', 'setup: she opens 10:30 again');
select matches(pg_temp.grid('2027-01-15'), '10:30 open', 'that slot is open again');
select is(pg_temp.bk('10'), 'pending dropped 10:05-10:30 holds=1', 'the longer time stays dropped, for good');
select is(pg_temp.answer('10', 'accept_long'), 'not_requested', 'and she can''t give it any more');

-- One cell closed or protected drops the longer time as well.
reset role;
insert into public.slots (date, start_time, end_time, kind, copy_batch)
select d, t::time, t::time + interval '25 minutes', 'open', 'cb000000-0000-4000-8000-000000000001'
  from unnest(array['2027-01-18', '2027-01-19', '2027-01-20', '2027-01-21', '2027-01-22']::date[]) d,
       unnest(array['08:40', '09:05', '10:05', '10:30', '11:00', '11:25', '13:35', '14:00']) t;
select pg_temp.fixture('12', '2027-01-18', '08:40', 'confirmed', 'requested');
select pg_temp.fixture('13', '2027-01-18', '10:05', 'pending', 'requested');
set local role authenticated;
select is(pg_temp.call($$ select public.set_cell('2027-01-18', '09:05', 'none', gen_random_uuid()) $$), 'done', 'setup: she closes Monday 09:05');
select is(pg_temp.bk('12'), 'confirmed dropped 08:40-09:05 holds=1', 'closing the next slot drops the longer time of a confirmed booking');
select is(pg_temp.bk('13'), 'pending requested 10:05-10:30 holds=1', 'the other one still waits');
select is(pg_temp.call($$ select public.set_cell('2027-01-18', '10:30', 'protected', gen_random_uuid()) $$), 'done', 'setup: she protects Monday 10:30');
select is(pg_temp.bk('13'), 'pending dropped 10:05-10:30 holds=1', 'protecting the next slot drops it too');
reset role;
select is((select copy_batch from public.slots where date = '2027-01-18' and start_time = '10:30'), null,
  'a copied time she changed is hers: « Annuler » of the copy will leave it');
select is((select count(*)::int from public.slots where date = '2027-01-18' and copy_batch is not null), 6,
  'the untouched ones stay in the copy');

-- --- answer_request: every answer in every state ---------------------------------------------------
-- Tuesday 19 to Friday 22: ordinary requests (20-23), longer requests
-- (24-27), confirmed with a longer time waiting (28-30: approval mode off).

select pg_temp.fixture('20', '2027-01-19', '08:40', 'pending');
select pg_temp.fixture('21', '2027-01-19', '09:05', 'pending');
select pg_temp.fixture('24', '2027-01-19', '10:05', 'pending', 'requested');
select pg_temp.fixture('25', '2027-01-19', '11:00', 'pending', 'requested');
select pg_temp.fixture('26', '2027-01-19', '13:35', 'pending', 'requested');
select pg_temp.fixture('28', '2027-01-20', '08:40', 'confirmed', 'requested');
select pg_temp.fixture('29', '2027-01-20', '10:05', 'confirmed', 'requested');
select pg_temp.fixture('30', '2027-01-20', '11:00', 'confirmed', 'requested');
set local role authenticated;

select is(pg_temp.answer('99', 'accept'), 'booking_not_found', 'an unknown booking: booking_not_found');

select is(pg_temp.answer('20', 'accept_long'), 'not_requested', '« 50 min » on an ordinary request: not_requested');
select is(pg_temp.answer('20', 'accept'), 'confirmed', 'she accepts an ordinary request');
select is(pg_temp.answer('20', 'accept'), 'confirmed', 'sent again: the same');
select is(pg_temp.bk('20'), 'confirmed 08:40-09:05 holds=1', 'one confirmed appointment on its slot');
select is(pg_temp.answer('20', 'refuse'), 'already_answered',
  '« Refuser » from an old tab once it is accepted: already_answered, never a false success');
select is(pg_temp.answer('20', 'accept_long'), 'not_requested', '« 50 min » on an ordinary appointment: not_requested');

select is(pg_temp.answer('21', 'refuse'), 'refused', 'she refuses an ordinary request');
select is(pg_temp.answer('21', 'refuse'), 'refused', 'sent again: the same');
select is(pg_temp.bk('21'), 'refused 09:05-09:30 holds=0', 'its slot is free again');
select matches(pg_temp.grid('2027-01-19'), '09:05 open', 'and still open');
select is(pg_temp.answer('21', 'accept'), 'already_answered', '« Accepter » on a refused request: already_answered');

select is(pg_temp.answer('24', 'accept_long'), 'confirmed', 'she accepts a request at 50 minutes');
select is(pg_temp.bk('24'), 'confirmed granted 10:05-10:55 holds=2', 'it holds both slots, as one appointment');
select is(pg_temp.answer('24', 'accept_long'), 'confirmed', 'sent again: the same');
select is(pg_temp.bk('24'), 'confirmed granted 10:05-10:55 holds=2', 'still two slots');
select is(pg_temp.answer('24', 'accept'), 'already_answered', '« 25 min » once 50 are granted: already_answered');
select is(pg_temp.answer('24', 'refuse'), 'already_answered', '« Refuser » once 50 are granted: already_answered');
select is(pg_temp.call($$ select public.set_cell('2027-01-19', '10:30', 'none', gen_random_uuid()) $$), 'cell_has_booking',
  'the second slot of a 50-minute appointment can''t be closed');
select is(pg_temp.call($$ select public.set_cell('2027-01-19', '10:30', 'protected', gen_random_uuid()) $$), 'cell_has_booking', 'nor protected');

select is(pg_temp.answer('25', 'accept'), 'confirmed', 'she accepts a longer request at 25 minutes');
select is(pg_temp.bk('25'), 'confirmed dropped 11:00-11:25 holds=1', 'the normal length, the longer time declined');
select is(pg_temp.answer('25', 'accept_long'), 'not_requested', '« 50 min » afterwards: not_requested, though the next slot is free');
select is(pg_temp.answer('26', 'refuse'), 'refused', 'she refuses a longer request: the whole request');
select is(pg_temp.bk('26'), 'refused dropped 13:35-14:00 holds=0', 'nothing is left waiting');

select is(pg_temp.answer('28', 'refuse'), 'confirmed', 'already confirmed, longer time waiting: « Refuser » declines only the longer time');
select is(pg_temp.bk('28'), 'confirmed dropped 08:40-09:05 holds=1', 'the 25-minute appointment stays');
select is(pg_temp.answer('28', 'refuse'), 'already_answered', 'a second « Refuser » doesn''t claim to refuse the appointment');
select is(pg_temp.answer('29', 'accept'), 'confirmed', '« 25 min » on it');
select is(pg_temp.bk('29'), 'confirmed dropped 10:05-10:30 holds=1', 'declines the longer time too');
select is(pg_temp.answer('30', 'accept_long'), 'confirmed', '« 50 min » on it');
select is(pg_temp.bk('30'), 'confirmed granted 11:00-11:50 holds=2', 'makes it 50 minutes');

-- The next slot taken without the request having been dropped (a row written
-- by hand): refused, nothing changes.
reset role;
select pg_temp.fixture('27', '2027-01-21', '08:40', 'pending', 'requested');
select pg_temp.fixture('31', '2027-01-21', '09:05', 'confirmed');
set local role authenticated;
select is(pg_temp.answer('27', 'accept_long'), 'long_not_available', 'the next slot is taken: long_not_available');
select is(pg_temp.bk('27'), 'pending requested 08:40-09:05 holds=1', 'and the request is as it was');

select is(
  (select string_agg(concat_ws(' ', b ->> 'long_status', b ->> 'long_reason', b ->> 'long_reason_other'), ', ' order by b ->> 'id')
     from jsonb_array_elements(public.counselor_bookings()) b
    where b ->> 'id' in ('b2000000-0000-4000-8000-000000000024', 'b2000000-0000-4000-8000-000000000025',
                         'b2000000-0000-4000-8000-000000000027')),
  'granted autre Raison secrète, dropped, requested autre Raison secrète',
  'she reads why a longer time was asked while it waits or once she gave it, not once it was declined');

-- A day that became a closure with a request still waiting (a closure cancels
-- it itself: this is the second guard, Codex #4 S3; the first, calendar_guard,
-- is switched off here to get there).
reset role;
insert into public.slots (date, start_time, end_time, kind) values
  ('2027-02-10', '08:40', '09:05', 'open'), ('2027-02-10', '09:05', '09:30', 'open');
select pg_temp.fixture('14', '2027-02-10', '08:40', 'pending', 'requested');
set local session_replication_role = replica;
insert into private.days_off (day, label, source) values ('2027-02-10', 'Fermeture exceptionnelle', 'closure');
set local session_replication_role = origin;
set local role authenticated;
select is(pg_temp.answer('14', 'accept'), 'not_school_day', 'a closure: a request there can''t be accepted');
select is(pg_temp.answer('14', 'accept_long'), 'not_school_day', 'nor at 50 minutes');
select is(pg_temp.bk('14'), 'pending requested 08:40-09:05 holds=1', 'nothing changed');
select is(pg_temp.answer('14', 'refuse'), 'refused', 'only refused');

-- Another cutoff hour, and a day already closed before she moved it later.
reset role;
insert into public.slots (date, start_time, end_time, kind)
select d, t::time, t::time + interval '25 minutes', 'open'
  from unnest(array['2027-02-02', '2027-02-03']::date[]) d, unnest(array['08:40', '09:05', '10:05', '10:30']) t;
select pg_temp.fixture('15', '2027-02-02', '08:40', 'pending', 'requested');
select pg_temp.fixture('16', '2027-02-03', '08:40', 'pending', 'requested');
select pg_temp.fixture('17', '2027-02-03', '10:05', 'confirmed', 'requested');  -- approval mode off
update public.settings set cutoff_time = '18:00';
insert into private.days_closed (day, closed_at, list_due_at)
values ('2027-02-02', '2027-01-31 13:35+02', '2027-01-31 13:40+02');
set local role authenticated;
select set_config('test.now', '2027-01-31 15:00', true);
select is(pg_temp.answer('15', 'accept_long'), 'request_expired', 'a day closed at 13:35 stays closed though the hour is now 18:00: no 50 minutes');
select is(pg_temp.answer('15', 'refuse'), 'request_expired', 'and no refusal');
select set_config('test.now', '2027-02-01 17:59:59', true);
select is(pg_temp.answer('16', 'accept_long'), 'confirmed', 'another day, one second before 18:00: 50 minutes can be given');
select set_config('test.now', '2027-02-01 18:00', true);
select is(pg_temp.answer('17', 'accept_long'), 'request_expired', 'at 18:00, a confirmed appointment can''t become 50 minutes');
select is(
  (select concat_ws(' ', b ->> 'status', b ->> 'long_status', b ->> 'end_time', b ->> 'long_reason')
     from jsonb_array_elements(public.counselor_bookings()) b where b ->> 'id' = 'b2000000-0000-4000-8000-000000000017'),
  'confirmed dropped 10:30', 'it reads as confirmed at 25 minutes, the longer time declined');
reset role;
update public.settings set cutoff_time = '13:35';
set local role authenticated;
select set_config('test.now', '2027-01-11 10:00', true);

-- The cutoff: Thursday 21 closes on Tuesday 19 at 13:35.
reset role;
select pg_temp.fixture('32', '2027-01-21', '10:05', 'pending', 'requested');
select pg_temp.fixture('33', '2027-01-21', '11:00', 'pending');
select pg_temp.fixture('34', '2027-01-21', '13:35', 'pending');
set local role authenticated;
select set_config('test.now', '2027-01-19 13:34:59', true);
select is(pg_temp.answer('33', 'refuse'), 'refused', 'one second before the cutoff she can still refuse');
select set_config('test.now', '2027-01-19 13:35', true);
select is(pg_temp.answer('34', 'refuse'), 'request_expired', 'at the cutoff the request is already accepted: request_expired');
select is(pg_temp.answer('32', 'accept_long'), 'request_expired', 'and 50 minutes can no longer be given');
select is(pg_temp.answer('32', 'accept'), 'confirmed', '« Accepter » is what the cutoff did: success');
select is(pg_temp.bk('32'), 'pending requested 10:05-10:30 holds=1', 'with nothing written (the timed job settles it)');
select set_config('test.now', '2027-01-18 13:35', true);
select is(pg_temp.answer('30', 'accept'), 'already_answered', '« 25 min » past the cutoff on 50 minutes she gave before it: already_answered');
select is(pg_temp.answer('29', 'refuse'), 'request_expired', '« Refuser » past the cutoff on an accepted appointment: request_expired');
select set_config('test.now', '2027-01-19 13:35', true);

-- --- cancel_booking ------------------------------------------------------------------------------------

select is(pg_temp.cancel('99', false), 'booking_not_found', 'cancelling an unknown booking: booking_not_found');
select is(pg_temp.cancel('34', false), 'cancelled', 'after the cutoff she refuses by cancelling');
select is(pg_temp.bk('34'), 'cancelled 13:35-14:00 holds=0 by=counselor auto', 'kept as the accepted request it was');
select is(pg_temp.cancel('32', true), 'cancelled', 'she cancels an expired longer request and closes its slot');
select is(pg_temp.bk('32'), 'cancelled dropped 10:05-10:30 holds=0 by=counselor auto', 'the longer time isn''t left waiting');
select is(pg_temp.grid('2027-01-21'),
  '08:40 open, 09:05 open, 10:30 open, 11:00 open, 11:25 open, 13:35 open, 14:00 open',
  'only that slot is closed; the one she left open stays');
select is(pg_temp.cancel('24', true), 'session_started', 'a session gone by (Tuesday 10:05) can''t be cancelled');

select is(pg_temp.cancel('30', true), 'cancelled', 'she cancels a 50-minute appointment and closes it');
select is(pg_temp.bk('30'), 'cancelled granted 11:00-11:50 holds=0 by=counselor', 'cancelled whole');
select doesnt_match(pg_temp.grid('2027-01-20'), '11:', 'both its slots are closed');
select set_config('test.now', '2027-01-20 08:39:59', true);
select is(pg_temp.cancel('28', false), 'cancelled', 'one second before the session she can still cancel');
select is(pg_temp.cancel('28', true), 'cancelled', 'sent again, now asking to close: returned as it is');
select matches(pg_temp.grid('2027-01-20'), '^08:40 open', 'and the slot is not closed behind her back');
select set_config('test.now', '2027-01-20 10:05', true);
select is(pg_temp.cancel('29', false), 'session_started', 'at the session''s start: session_started');
select is(pg_temp.answer('28', 'accept'), 'already_answered', 'answering a cancelled booking: already_answered');

-- --- What she reads ---------------------------------------------------------------------------------------

-- Student 11 cancels late; student 36 cancelled in time; a walk-in; a request
-- past its cutoff that nothing has settled yet.
reset role;
select set_config('test.now', '2027-01-14 09:00', true);
delete from public.bookings;
delete from public.slots;
insert into public.slots (date, start_time, end_time, kind)
select '2027-01-15', t::time, t::time + interval '25 minutes', 'open'
  from unnest(array['08:40', '09:05', '10:05', '10:30', '11:00', '11:25']) t;
insert into public.slots (date, start_time, end_time, kind) values
  ('2027-01-13', '08:40', '09:05', 'open'), ('2027-01-18', '08:40', '09:05', 'protected');
select pg_temp.fixture('10', '2027-01-15', '08:40', 'pending', 'requested');
select pg_temp.fixture('11', '2027-01-15', '10:05', 'confirmed');
select pg_temp.fixture('35', '2027-01-15', '10:30', 'confirmed');
select pg_temp.fixture('36', '2027-01-15', '11:00', 'confirmed');
select pg_temp.fixture('37', '2027-01-13', '08:40', 'confirmed');
update public.bookings set status = 'cancelled', cancelled_by = 'student'
 where student_id = '00000000-0000-4000-8000-000000000036';
update public.bookings set status = 'refused' where student_id = '00000000-0000-4000-8000-000000000035';
with b as (
  insert into public.bookings (id, source, in_person_name, slot_id, date, start_time, end_time, status, request_id)
  select 'b2000000-0000-4000-8000-0000000000ff', 'in_person', 'Élève Test 99', s.id, s.date, s.start_time, s.end_time,
         'confirmed', gen_random_uuid()
    from public.slots s where s.start_time = '11:25'
  returning id, slot_id)
insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b;

set local role authenticated;
select pg_temp.sign_in('11');
select is((public.cancel_my_booking('b2000000-0000-4000-8000-000000000011', 'malade')) ->> 'status', 'cancelled',
  'student 11 cancels late, with a reason');
select pg_temp.sign_in('e6');

select is(
  (select string_agg(concat_ws(' ', b ->> 'start_time', coalesce(b ->> 'in_person_name', right(b ->> 'student_name', 2)),
                               b ->> 'status', b ->> 'auto_accepted', b ->> 'long_status', b ->> 'late_reason'), ', ')
     from jsonb_array_elements(public.counselor_bookings()) b),
  '08:40 10 confirmed true dropped, 10:05 11 cancelled false malade, 11:25 Élève Test 99 confirmed false',
  'from today on: the request past its cutoff reads as accepted (25 minutes), the late cancellation and the walk-in are there; '
  'not the refused one, nor the one cancelled in time');
select is(
  (select b - 'id' - 'slot_id' - 'cancelled_at' from jsonb_array_elements(public.counselor_bookings()) b limit 1),
  '{"source": "online", "student_name": "Élève Test 10",
    "class_name": "Terminale B", "in_person_name": null,
    "date": "2027-01-15", "start_time": "08:40", "end_time": "09:05", "topic": "autre", "topic_other": "Mot secret",
    "status": "confirmed", "auto_accepted": true, "long_status": "dropped", "long_reason": null,
    "long_reason_other": null, "cancelled_by": null, "late_reason": null}'::jsonb,
  'a booking holds exactly these fields (no address, no account id, no request id), her other account sees it too');
select is(
  (select b - 'id' - 'date' - 'end_time' - 'auto_accepted' - 'source' - 'in_person_name'
     from jsonb_array_elements(public.counselor_bookings()) b where b ->> 'late_reason' = 'malade'),
  '{"student_name": "Élève Test 11", "class_name": "Terminale B", "slot_id": null, "start_time": "10:05",
    "status": "cancelled", "cancelled_by": "student", "late_reason": "malade", "cancelled_at": "2027-01-14T07:00:00+00:00",
    "topic": null, "topic_other": null, "long_status": null, "long_reason": null, "long_reason_other": null}'::jsonb,
  'a late cancellation: who, when and why, but no longer the topic nor the student''s words; its slot is closed');
select is(
  (select (b ->> 'student_name') is null and (b ->> 'class_name') is null and b ->> 'in_person_name' = 'Élève Test 99'
     from jsonb_array_elements(public.counselor_bookings()) b where b ->> 'source' = 'in_person'),
  true, 'a meeting given in person: only the name she typed');
select is((public.cancel_booking('b2000000-0000-4000-8000-000000000036', false)) ->> 'topic_other', null,
  'nor do an action''s answers give back the words of a booking cancelled in time');
select is(
  (select string_agg((s ->> 'date') || ' ' || (s ->> 'start_time') || ' ' || (s ->> 'kind'), ', ')
     from jsonb_array_elements(public.counselor_slots()) s),
  '2027-01-15 08:40 open, 2027-01-15 09:05 open, 2027-01-15 10:30 open, 2027-01-15 11:00 open, 2027-01-15 11:25 open, '
  '2027-01-18 08:40 protected',
  'her slots from today on, protected time included');
select is((select array_agg(k order by k) from jsonb_object_keys(public.counselor_slots() -> 0) k),
  array['date', 'end_time', 'id', 'kind', 'start_time'], 'a slot holds exactly these fields');
select is(
  array[jsonb_array_length(public.counselor_slots('2027-01-13')), jsonb_array_length(public.counselor_bookings('2027-01-13'))],
  array[7, 4], 'from yesterday on: yesterday''s slot and booking too');
select is(
  array[public.counselor_slots(null), public.counselor_bookings(null)],
  array[public.counselor_slots(), public.counselor_bookings()],
  'an empty start means today');
select is(array[public.counselor_slots('2027-06-01'), public.counselor_bookings('2027-06-01')],
  array['[]', '[]']::jsonb[], 'nothing yet: empty lists');

-- Midnight falls during a read: the first day is worked out once, so she gets
-- both of that day's slots or none, never a part (Codex #4 S4). This clock says
-- 23:59 the first time it is read, then the next day.
reset role;
create temporary sequence clock_reads;
create or replace function private.now_moment() returns timestamptz language sql volatile set search_path = '' as $$
  select case when nextval('pg_temp.clock_reads') = 1 then timestamptz '2027-01-15 23:59+02' else timestamptz '2027-01-16 00:01+02' end
$$;
set local role authenticated;
select is(
  (select string_agg(s ->> 'date', ' ') from jsonb_array_elements(public.counselor_slots()) s),
  '2027-01-15 2027-01-15 2027-01-15 2027-01-15 2027-01-15 2027-01-18', 'a read that spans midnight gives the whole day');
reset role;
create or replace function private.now_moment() returns timestamptz language sql volatile set search_path = '' as $$
  select current_setting('test.now')::timestamp at time zone 'Asia/Beirut'
$$;

-- An account taken off the list loses its access at once, session still open.
delete from private.counselors where email = 'compte.e6@example.test';
set local role authenticated;
select is((select string_agg(distinct pg_temp.call(query), ',') from calls), 'not_counselor',
  'an account removed from the list, still signed in: not_counselor, everywhere');
-- And so does a linked account whose domain is no longer the school's.
select pg_temp.sign_in('e5');
select is(pg_temp.call('select public.counselor_slots(''2027-06-01'')'), '[]', 'her first account still works');
reset role;
insert into private.counselors (email) values ('bureau@autre.test');
update private.config set allowed_domain = 'autre.test', counselor_notify_email = 'bureau@autre.test';
set local role authenticated;
select is((select string_agg(distinct pg_temp.call(query), ',') from calls), 'not_counselor',
  'a linked account whose domain isn''t allowed any more: not_counselor, everywhere');
reset role;

select * from finish();
rollback;
