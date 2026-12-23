-- The rest of her actions, called the way the browser will call them: a meeting
-- given in person, the week copied and undone, her settings, a whole day
-- cancelled (M1, Codex checkpoint #4; docs/architecture.md 7.3, 8, 8.2).
-- Two people at the same moment: 41_booking_races, races 33 and up.
--
-- The clock is replaced as in 42_counselor (setting test.now, Beirut time),
-- inside this rolled-back transaction only.
--
-- Fake data only (rule 6). "Today" is Mon 2027-01-11 10:00, cutoff 13:35, unless
-- a test says otherwise. Each part starts from an empty calendar.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(277);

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

create function pg_temp.sign_in(k text) returns void language sql as $f$
  select set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-8000-0000000000' || k, 'role', 'authenticated')::text, true)
$f$;

-- The answer of a call, as in 42_counselor: anything more than our own code in
-- an error (another code, a detail, a hint) is added, so it fails the test.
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

-- What the calendar holds, read as the owner whoever is signed in.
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
create function pg_temp.closures() returns text language sql security definer as $f$
  select coalesce(string_agg(format('%s closed %s list %s', to_char(c.day, 'Dy DD'),
                                    to_char(c.closed_at at time zone 'Asia/Beirut', 'Dy DD HH24:MI'),
                                    to_char(c.list_due_at at time zone 'Asia/Beirut', 'Dy DD HH24:MI')), ', ' order by c.day), 'none')
    from private.days_closed c
$f$;
create function pg_temp.days_closed() returns setof private.days_closed language sql security definer as $f$
  select * from private.days_closed
$f$;
create function pg_temp.slot_of(d date, t time) returns uuid language sql security definer as $f$
  select id from public.slots where date = d and start_time = t
$f$;
create function pg_temp.old_hour(t time) returns void language sql security definer as $f$
  update public.settings set cutoff_time = t
$f$;
create function pg_temp.settings() returns text language sql security definer as $f$
  select concat_ws(' ', slot_minutes, to_char(cutoff_time, 'HH24:MI'), approval_mode, booking_horizon_weeks) from public.settings
$f$;

-- Each action, with the click's number as its request id.
create function pg_temp.id(n int) returns uuid language sql immutable as $f$
  select ('c3000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$f$;
create function pg_temp.meet(n int, d date, t time, person text default null, topic text default null) returns text language sql as $f$
  select pg_temp.call(format('select (public.add_in_person_booking(%L, %L, %L, %L, %L)) ->> ''status''', d, t, person, topic, pg_temp.id(n)))
$f$;
create function pg_temp.copy(n int, d date) returns text language sql as $f$
  select pg_temp.call(format('select public.copy_previous_week(%L, %L)', d, pg_temp.id(n)))
$f$;
create function pg_temp.undo(n int) returns text language sql as $f$
  select pg_temp.call(format('select public.undo_copy(%L)', pg_temp.id(n)))
$f$;
create function pg_temp.hour(n int, t time) returns text language sql as $f$
  select pg_temp.call(format('select public.update_settings(%L, p_cutoff_time => %L)', pg_temp.id(n), t))
$f$;
create function pg_temp.cancel_day(n int, d date) returns text language sql as $f$
  select pg_temp.call(format('select public.cancel_day(%L, %L)', d, pg_temp.id(n)))
$f$;
create function pg_temp.at(t text) returns text language sql as $f$ select set_config('test.now', t, true) $f$;

-- Cancels the appointment at that time, as she would from her screen.
create function pg_temp.cancel_at(d date, t text, close boolean) returns text language sql as $f$
  select pg_temp.call(format('select (public.cancel_booking(%L, %L)) ->> ''status''',
    (select b ->> 'id' from jsonb_array_elements(public.counselor_bookings(d)) b where b ->> 'date' = d::text and b ->> 'start_time' = t), close))
$f$;

-- Between two parts: an empty calendar and her usual settings.
create function pg_temp.reset() returns void language sql security definer as $f$
  delete from public.bookings;
  delete from public.slots;
  delete from private.days_closed;
  update public.settings set slot_minutes = 25, cutoff_time = '13:35', approval_mode = true;
  select set_config('test.now', '2027-01-11 10:00', true);
$f$;

-- --- Fake people --------------------------------------------------------------------
-- e5: her linked account; 07: no profile; 10-29: students in Terminale.
set local session_replication_role = replica;
insert into auth.users (id, email)
select ('00000000-0000-4000-8000-0000000000' || k)::uuid, 'compte.' || k || '@example.test'
  from (select unnest(array['e5', '07']) union all select n::text from generate_series(10, 29) n) x (k);
set local session_replication_role = origin;
insert into public.profiles (id, email, full_name)
values ('00000000-0000-4000-8000-0000000000e5', 'compte.e5@example.test', 'Conseillère Test');
insert into public.profiles (id, email, full_name, class_name, level, class_year)
select ('00000000-0000-4000-8000-0000000000' || n)::uuid, 'compte.' || n || '@example.test', 'Élève Test ' || n,
       'Terminale B', 'terminale', '2026-2027'
  from generate_series(10, 29) n;
insert into private.counselors (email) values ('compte.e5@example.test');
insert into private.config (allowed_domain, counselor_notify_email) values ('example.test', 'compte.e5@example.test');
update private.counselors set user_id = '00000000-0000-4000-8000-0000000000e5' where email = 'compte.e5@example.test';

-- Slots of one length on one day, and a booking as book_slot writes it.
create function pg_temp.slots(d date, kind text, variadic starts time[]) returns void language sql security definer as $f$
  insert into public.slots (date, start_time, end_time, kind)
  select d, t, t + interval '25 minutes', kind from unnest(starts) t
$f$;
create function pg_temp.fixture(k text, d date, t time, status text, long text default null) returns void
language sql security definer as $f$
  with s as (select * from public.slots where date = d and start_time = t),
  b as (
    insert into public.bookings (id, student_id, slot_id, date, start_time, end_time, topic, topic_other, status,
                                 long_status, long_reason, request_id)
    select ('b2000000-0000-4000-8000-0000000000' || k)::uuid, ('00000000-0000-4000-8000-0000000000' || k)::uuid,
           s.id, d, t, s.end_time, 'autre', 'Mot secret', status, long,
           case when long is not null then 'dossier' end, gen_random_uuid()
      from s
    returning *)
  insert into public.slot_holds (slot_id, booking_id, position) select b.slot_id, b.id, 1 from b
$f$;

-- --- Who may call ------------------------------------------------------------------------

create temporary table calls (n int, query text);
insert into calls values
  (1, $$ select public.add_in_person_booking('2027-01-13', '08:40', 'Élève Test 1', null, gen_random_uuid()) $$),
  (2, $$ select public.copy_previous_week('2027-01-18', gen_random_uuid()) $$),
  (3, $$ select public.undo_copy(gen_random_uuid()) $$),
  (4, $$ select public.update_settings(gen_random_uuid(), 30, '18:00', false) $$),
  (5, $$ select public.cancel_day('2027-01-13', gen_random_uuid()) $$),
  -- nonsense: still the same answer, the caller is checked first
  (6, $$ select public.add_in_person_booking(null, null, repeat('x', 99), 'x', null) $$),
  (7, $$ select public.copy_previous_week(null, null) $$),
  (8, $$ select public.undo_copy(null) $$),
  (9, $$ select public.update_settings(null) $$),
  (10, $$ select public.cancel_day(null, null) $$);
grant select on calls to anon, authenticated;
select pg_temp.slots('2027-01-11', 'open', '08:40', '09:05');
select pg_temp.slots('2027-01-13', 'open', '10:05');
select pg_temp.fixture('10', '2027-01-13', '10:05', 'pending');

set local role anon;
select is((select count(*)::int from calls where pg_temp.call(query) ~ '^permission denied for function .* \[42501\]$'), 10,
  'signed out (anon): none of the five functions can even be called');
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"role": "authenticated"}', true);
select is((select string_agg(distinct pg_temp.call(query), ',') from calls), 'not_signed_in',
  'a token without a user: not_signed_in, everywhere');
select pg_temp.sign_in('10');
select is((select string_agg(distinct pg_temp.call(query), ',') from calls), 'not_counselor',
  'a student: not_counselor, everywhere, nonsense included');
select pg_temp.sign_in('07');
select is((select string_agg(distinct pg_temp.call(query), ',') from calls), 'not_counselor',
  'an account with no profile: not_counselor, everywhere');
reset role;
select is(pg_temp.settings() || ' / ' || pg_temp.grid('2027-01-13') || ' / ' || pg_temp.grid('2027-01-18') || ' / ' || pg_temp.bk('10'),
  '25 13:35 t 2 / 10:05 open / empty / pending 10:05-10:30 holds=1', 'and nothing changed');
select pg_temp.reset();

-- --- « Ajouter un rendez-vous » ---------------------------------------------------------------

set local role authenticated;
select pg_temp.sign_in('e5');
select is(pg_temp.call(q), e, 'add_in_person_booking, ' || what || ': ' || e)
  from (values
    ('no date', 'bad_request', $$ select public.add_in_person_booking(null, '08:40', null, null, gen_random_uuid()) $$),
    ('a date with no end', 'bad_request', $$ select public.add_in_person_booking('infinity', '08:40', null, null, gen_random_uuid()) $$),
    ('a date past every calendar', 'bad_request', $$ select public.add_in_person_booking('300000-01-03', '08:40', null, null, gen_random_uuid()) $$),
    ('no time', 'bad_request', $$ select public.add_in_person_booking('2027-01-13', null, null, null, gen_random_uuid()) $$),
    ('no request id', 'bad_request', $$ select public.add_in_person_booking('2027-01-13', '08:40', null, null, null) $$)) x (what, e, q);

-- The name and the topic: refused by the function, never by the table (whose
-- error would hold the row).
select is(pg_temp.meet(1, '2027-01-13', '08:40', name, topic), e, what)
  from (values (repeat('é', 41), null, 'name_invalid', 'a name of 41 characters: name_invalid'),
               (E'Élève\nTest', null, 'name_invalid', 'with a line break'),
               (U&'\00C9l\00E8ve\200B Test', null, 'name_invalid', 'with an invisible character'),
               ('Élève Test 1', 'autre', 'topic_invalid', '« Autre » needs words, so not here: topic_invalid'),
               ('Élève Test 1', 'football', 'topic_invalid', 'an unknown topic'),
               ('Élève Test 1', '', 'topic_invalid', 'an empty topic (none is null)')) x (name, topic, e, what);
select is(pg_temp.meet(1, d::date, t::time, 'Élève Test 1'), e, what)
  from (values ('2027-01-08', '08:40', 'day_past', 'last Friday: day_past'),
               ('2027-01-11', '09:35', 'session_started', 'today at 09:35, already begun: session_started'),
               ('2027-01-16', '08:40', 'not_school_day', 'a Saturday: not_school_day'),
               ('2030-01-14', '08:40', 'not_school_day', 'a day outside every listed school year: not_school_day'),
               ('2027-01-13', '11:55', 'bad_slot_time', 'lunch: bad_slot_time'),
               ('2027-01-13', '08:45', 'bad_slot_time', 'a time off the bell grid: bad_slot_time')) x (d, t, e, what);
select pg_temp.at('2027-01-11 10:05');
select is(pg_temp.meet(1, '2027-01-11', '10:05'), 'session_started', 'at the very minute it begins: session_started');
select pg_temp.at('2027-01-11 10:04:59');
select is(pg_temp.meet(1, '2027-01-11', '10:05'), 'confirmed', 'one second before, today: recorded (and a refused click''s id still works)');
select pg_temp.at('2027-01-11 10:00');
select is(pg_temp.grid('2027-01-11'), '10:05 open', 'on a closed time: it gets a slot');

-- What it writes, and a retry.
select is(
  (select public.add_in_person_booking('2027-01-13', '08:40', '  Élève Test 1 – TD ', 'sat', pg_temp.id(2)) - 'id' - 'slot_id'),
  '{"source": "in_person", "in_person_name": "Élève Test 1 – TD", "student_name": null, "class_name": null,
    "date": "2027-01-13", "start_time": "08:40", "end_time": "09:05", "topic": "sat", "topic_other": null,
    "status": "confirmed", "auto_accepted": false, "long_status": null, "long_reason": null, "long_reason_other": null,
    "cancelled_by": null, "cancelled_at": null, "late_reason": null}'::jsonb,
  'she records a meeting (approval mode on): confirmed at once, the name trimmed');
select is(pg_temp.meet(2, '2027-01-13', '08:40', 'Élève Test 1 – TD', 'sat'), 'confirmed', 'the same click sent again: the meeting');
select is(pg_temp.meet(2, '2027-01-13', '08:40', 'Élève Test 2', 'sat'), 'bad_request', 'the same id with another name: bad_request, never a false success');
select is(pg_temp.meet(2, '2027-01-13', '08:40', 'Élève Test 1 – TD', null), 'bad_request', 'or another topic');
select is(pg_temp.meet(2, '2027-01-13', '09:05', 'Élève Test 1 – TD', 'sat'), 'bad_request', 'or another time');
select is(pg_temp.meet(3, '2027-01-13', '08:40', 'Élève Test 2'), 'slot_not_available', 'another click on that time: slot_not_available');
select is(pg_temp.call($$ select public.set_cell('2027-01-13', '08:40', 'none', gen_random_uuid()) $$), 'cell_has_booking', 'the time can''t be closed under it');
reset role;
select is((select count(*)::int from public.bookings where date = '2027-01-13'), 1, 'one meeting');
select is((select string_agg(action, ', ') from private.grid_requests where request_id = pg_temp.id(2)),
  'add_in_person_booking 08:40:00', 'the click is kept without the name');
select is(
  (select array[request_id::text, student_id::text, created_at::text] from public.bookings where date = '2027-01-13'),
  array[pg_temp.id(2)::text, null, (timestamptz '2027-01-11 10:00+02')::text], 'no account, the click''s id, the moment read once');

-- Nobody can book that time online any more.
set local role authenticated;
select pg_temp.sign_in('11');
select is(pg_temp.call(format('select public.book_slot(%L, ''sat'', null, null, null, gen_random_uuid())',
    pg_temp.slot_of('2027-01-13', '08:40'))), 'slot_not_available', 'a student booking it: slot_not_available');
select pg_temp.sign_in('e5');

-- The students' rules don't bind her.
reset role;
select pg_temp.at('2027-01-11 21:00');
set local role authenticated;
select is(pg_temp.meet(4, '2027-01-12', '10:05'), 'confirmed', 'tomorrow, past its cutoff: allowed; no name, no topic');
select is(pg_temp.meet(5, '2027-01-15', '14:30', '   '), 'confirmed', 'this week, after 13:35: allowed; a name of spaces is no name');
select is(pg_temp.meet(6, '2027-03-02', '08:40', repeat('é', 40), 'metiers'), 'confirmed', 'far beyond the students'' horizon, 40 characters');
select is((select count(*)::int from jsonb_array_elements(public.counselor_bookings()) b
            where b ->> 'source' = 'in_person' and b ->> 'in_person_name' is null), 3, 'without a name it is stored empty');
select pg_temp.at('2027-01-11 10:00');

-- On a protected time, on an open one, on a booked one.
select pg_temp.slots('2027-01-14', 'protected', '08:40');
select pg_temp.slots('2027-01-14', 'open', '10:05', '10:30', '11:00', '11:25', '13:35');
select pg_temp.fixture('12', '2027-01-14', '10:05', 'pending', 'requested');
select pg_temp.fixture('13', '2027-01-14', '11:00', 'confirmed', 'requested');
select is(pg_temp.meet(7, '2027-01-14', '08:40'), 'confirmed', 'on her protected time');
select is(pg_temp.meet(8, '2027-01-14', '13:35'), 'confirmed', 'on an open time');
select is(pg_temp.meet(9, '2027-01-14', '10:05'), 'slot_not_available', 'on a student''s request: slot_not_available');
select is(pg_temp.grid('2027-01-14'), '08:40 open, 10:05 open, 10:30 open, 11:00 open, 11:25 open, 13:35 open', 'one slot each');
select is(pg_temp.bk('12') || ' / ' || pg_temp.bk('13'),
  'pending requested 10:05-10:30 holds=1 / confirmed requested 11:00-11:25 holds=1', 'the two longer requests still wait');
select is(pg_temp.meet(10, '2027-01-14', '10:30'), 'confirmed', 'on the time one of them asked for');
select is(pg_temp.bk('12') || ' / ' || pg_temp.bk('13'),
  'pending dropped 10:05-10:30 holds=1 / confirmed requested 11:00-11:25 holds=1', 'that longer time is dropped, the other one waits');

-- A retry long after: the session has begun, or she cancelled it since.
select is(pg_temp.call(format('select (public.cancel_booking(%L, true)) ->> ''status''',
    (select b ->> 'id' from jsonb_array_elements(public.counselor_bookings()) b where b ->> 'date' = '2027-01-13'))), 'cancelled',
  'she cancels Wednesday''s meeting');
select is(pg_temp.meet(2, '2027-01-13', '08:40', 'Élève Test 1 – TD', 'sat'), 'cancelled', 'its click sent again: cancelled, not recorded twice');
select is(pg_temp.grid('2027-01-13'), 'empty', 'and the time stays closed');
select pg_temp.at('2027-01-14 09:00');
select is(pg_temp.meet(7, '2027-01-14', '08:40'), 'confirmed', 'sent again once the session has begun: the meeting, not session_started');
select pg_temp.at('2027-01-15 09:00');
select is(pg_temp.meet(7, '2027-01-14', '08:40'), 'confirmed', 'or the next day');
select pg_temp.at('2027-01-11 10:00');
select is(pg_temp.call(format('select public.set_cell(''2027-01-20'', ''08:40'', ''open'', %L)', pg_temp.id(20))), 'done', 'setup: a click on her grid');
select is(pg_temp.meet(20, '2027-01-20', '08:40'), 'bad_request', 'its id can''t record a meeting');

-- The week's own length.
reset role;
select pg_temp.reset();
insert into public.slots (date, start_time, end_time, kind) values ('2027-01-25', '08:40', '09:10', 'open');
set local role authenticated;
select is(pg_temp.meet(21, '2027-01-26', '09:05'), 'bad_slot_time', 'a 25-minute start in a 30-minute week: bad_slot_time');
select is(pg_temp.meet(21, '2027-01-26', '08:40'), 'confirmed', 'on the week''s grid');
reset role;
select is((select end_time from public.bookings where date = '2027-01-26'), time '09:10', 'it lasts 30 minutes, like the week');

-- --- « Copier la semaine précédente », « Annuler » ----------------------------------------------------

select pg_temp.reset();
set local role authenticated;
select is(pg_temp.call(q), 'bad_request', what || ': bad_request')
  from (values ('copying to a Tuesday', $$ select public.copy_previous_week('2027-01-19', gen_random_uuid()) $$),
               ('copying with no week', $$ select public.copy_previous_week(null, gen_random_uuid()) $$),
               ('copying, a date with no end', $$ select public.copy_previous_week('infinity', gen_random_uuid()) $$),
               ('copying, a date past every calendar', $$ select public.copy_previous_week('5874897-12-30', gen_random_uuid()) $$),
               ('copying with no id', $$ select public.copy_previous_week('2027-01-18', null) $$),
               ('undoing nothing', $$ select public.undo_copy(null) $$),
               ('undoing an unknown copy', $$ select public.undo_copy(gen_random_uuid()) $$),
               ('undoing a click on her grid', format('select public.undo_copy(%L)', pg_temp.id(20)))) x (what, q);
select is(pg_temp.copy(30, '2027-01-18'), '0', 'nothing last week: nothing copied');
select pg_temp.slots('2027-01-11', 'open', '08:40');
select is(pg_temp.copy(30, '2027-01-18'), '0', 'that click sent again once there is something to copy: still nothing (it was answered)');
select is(pg_temp.grid('2027-01-18'), 'empty', 'and the week is as it was');

-- Week of 11 January, copied into the week of the 18th, which already has a
-- protected time, an open one and a closure on Wednesday.
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-11', 'open', '07:45', '08:40', '09:05', '10:05');
select pg_temp.slots('2027-01-11', 'protected', '08:10');
select pg_temp.slots('2027-01-12', 'open', '08:40', '09:05', '10:05', '10:30');
select pg_temp.slots('2027-01-13', 'open', '08:40');
select pg_temp.slots('2027-01-15', 'open', '14:30');
select pg_temp.fixture('14', '2027-01-12', '08:40', 'confirmed');
select pg_temp.slots('2027-01-18', 'protected', '08:40');
select pg_temp.slots('2027-01-18', 'open', '08:10');
insert into private.days_off (day, label, source) values ('2027-01-20', 'Fermeture exceptionnelle', 'closure');
set local role authenticated;
select is(pg_temp.meet(31, '2027-01-12', '10:30'), 'confirmed', 'setup: a meeting given in person on Tuesday 10:30');
select is(pg_temp.meet(32, '2027-01-14', '11:00'), 'confirmed', 'setup: and one on Thursday 11:00, a time she keeps closed');
select is(pg_temp.copy(33, '2027-01-18'), '8', 'she copies last week: 8 times');
select is(pg_temp.grid('2027-01-18'), '07:45 open, 08:10 open, 08:40 protected, 09:05 open, 10:05 open',
  'only the empty times are filled; what was set stays; the 7:45 she had opened is copied open');
select is(pg_temp.grid('2027-01-19'), '08:40 open, 09:05 open, 10:05 open, 10:30 open', 'a booked time is copied as open, by a student or given in person');
select is(pg_temp.grid('2027-01-20'), 'empty', 'nothing on the closure');
select is(pg_temp.grid('2027-01-21'), 'empty', 'the closed time where she gave a meeting is not offered online the week after');
select is(pg_temp.grid('2027-01-22'), '14:30 open', 'Friday');
select is(pg_temp.copy(33, '2027-01-18'), '8', 'sent again: the same copy');
select is(pg_temp.copy(33, '2027-01-25'), 'bad_request', 'the same id for another week: bad_request');
select is(pg_temp.copy(34, '2027-01-18'), '0', 'a second click: nothing is left to fill');
select is((select count(*)::int from jsonb_array_elements(public.counselor_bookings('2027-01-18')) b), 0, 'no booking is ever copied');

-- Since then a student booked one, asked for 50 minutes on another; she
-- protected one herself and gave a meeting on one.
select pg_temp.fixture('15', '2027-01-19', '08:40', 'pending', 'requested');
select is(pg_temp.call($$ select public.set_cell('2027-01-18', '09:05', 'protected', gen_random_uuid()) $$), 'done', 'setup: she protects a copied time');
select is(pg_temp.meet(35, '2027-01-22', '14:30'), 'confirmed', 'setup: and gives a meeting on another');
select is(pg_temp.undo(33), 'done', 'she undoes the copy');
select is(pg_temp.grid('2027-01-18'), '08:10 open, 08:40 protected, 09:05 protected', 'the copied times are gone, not hers nor the one she changed');
select is(pg_temp.grid('2027-01-19'), '08:40 open', 'the booked one stays');
select is(pg_temp.grid('2027-01-22'), '14:30 open', 'and so does the one with her meeting');
select is(pg_temp.bk('15'), 'pending dropped 08:40-09:05 holds=1', 'the 50 minutes asked on a removed time are dropped');
select is(pg_temp.call($$ select (public.cancel_booking('b2000000-0000-4000-8000-000000000015', false)) ->> 'status' $$), 'cancelled',
  'then she cancels that request and leaves the time open');
select is(pg_temp.undo(33), 'done', 'the undo sent again');
select is(pg_temp.grid('2027-01-19'), '08:40 open', 'doesn''t remove the time freed since');
select is(pg_temp.copy(33, '2027-01-18'), '0', 'the copy sent again after its undo: nothing comes back');
select is(pg_temp.grid('2027-01-22') || ' / ' || pg_temp.grid('2027-01-18'), '14:30 open / 08:10 open, 08:40 protected, 09:05 protected', 'the week is as she left it');

-- A time that a meeting in person opened is copied as it was before, even once
-- the meeting is cancelled; as she wants it since, if she changed it.
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'protected', '08:40', '09:05', '10:05');
select pg_temp.slots('2027-01-14', 'open', '10:30');
set local role authenticated;
select is(pg_temp.meet(80 + n, '2027-01-14', t::time), 'confirmed', 'setup: a meeting on Thursday at ' || t)
  from (values (1, '08:40'), (2, '09:05'), (3, '10:05'), (4, '10:30'), (5, '11:00'), (6, '11:25')) x (n, t);
select is(pg_temp.call(format('select (public.cancel_booking(%L, false)) ->> ''status''', b ->> 'id')), 'cancelled',
  'setup: cancelled, the time left open, at ' || (b ->> 'start_time'))
  from jsonb_array_elements(public.counselor_bookings()) b where b ->> 'start_time' in ('09:05', '10:05', '11:25') order by b ->> 'start_time';
select is(pg_temp.call(format('select public.set_cell(''2027-01-14'', ''10:05'', %L, gen_random_uuid())', k)), 'done', 'setup: 10:05 set to ' || k)
  from unnest(array['protected', 'open']) k;
select is(pg_temp.grid('2027-01-14'), '08:40 open, 09:05 open, 10:05 open, 10:30 open, 11:00 open, 11:25 open', 'all six are open that week');
select is(pg_temp.copy(87, '2027-01-18'), '4', 'the copy');
select is(pg_temp.grid('2027-01-21'), '08:40 protected, 09:05 protected, 10:05 open, 10:30 open',
  'protected again, open where she opened it, and nothing on the two times she kept closed');
select is(pg_temp.call($$ select public.set_cell('2027-01-14', '08:40', 'protected', gen_random_uuid()) $$), 'cell_has_booking', 'under a meeting, still refused');
select is(pg_temp.call($$ select public.set_cell('2027-01-14', '11:25', 'protected', gen_random_uuid()) $$), 'done', 'she protects 11:25, freed since');
reset role;
select is((select string_agg(coalesce(before_meeting, '-'), ' ' order by start_time) from public.slots where date = '2027-01-14'),
  'protected protected - - closed -', 'what each time was before is kept until she changes it');
set local role authenticated;

-- Meetings recorded before the week is copied: each time then counts as what
-- she had last week, so the next copy doesn't lose it.
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'open', '08:40', '09:05');
select pg_temp.slots('2027-01-14', 'protected', '10:05');
set local role authenticated;
select is(pg_temp.meet(90 + n, '2027-01-21', t::time), 'confirmed', 'setup: a meeting the week after, not prepared yet, at ' || t)
  from (values (1, '08:40'), (2, '10:05'), (3, '11:00')) x (n, t);
select is(pg_temp.copy(94, '2027-01-18'), '1', 'she copies into that week: the one time still empty');
select is(pg_temp.grid('2027-01-21'), '08:40 open, 09:05 open, 10:05 open, 11:00 open', 'the times with her meetings stay');
select is(pg_temp.copy(95, '2027-01-25'), '3', 'then the week after that');
select is(pg_temp.grid('2027-01-28'), '08:40 open, 09:05 open, 10:05 protected', 'nothing is lost, and nothing she never opened is offered');

-- An undo takes back everything its copy changed (Codex #4 B2). 7:45 was open
-- last week and is closed this week, but for a meeting she records there.
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'open', '07:45');
select pg_temp.slots('2027-01-14', 'protected', '08:10');
set local role authenticated;
select is(pg_temp.meet(110 + n, '2027-01-21', t::time), 'confirmed', 'setup: a meeting the week after, on a closed time, at ' || t)
  from (values (1, '07:45'), (2, '08:10')) x (n, t);
select is(pg_temp.copy(113, '2027-01-18'), '0', 'she copies last week: no time is filled');
select is(pg_temp.undo(113), 'done', 'and undoes it');
select is(pg_temp.grid('2027-01-21'), '07:45 open, 08:10 open', 'the meetings stay');
select is(pg_temp.copy(114, '2027-01-25'), '0', 'the week after: the two times count as closed again');
select is(pg_temp.grid('2027-01-28'), 'empty', 'so 7:45 is never offered online by a copy she undid');
select is(pg_temp.copy(115, '2027-01-18'), '0', 'she copies again and keeps it');
select is(pg_temp.undo(113), 'done', 'the first undo sent again');
select is(pg_temp.copy(116, '2027-01-25'), '2', 'changes nothing: the times count as what she had');
select is(pg_temp.grid('2027-01-28'), '07:45 open, 08:10 protected', 'open and protected, as two weeks before');
select is(pg_temp.undo(116), 'done', 'setup: that week emptied');
select pg_temp.at('2027-01-22 09:00');
select is(pg_temp.undo(115), 'done', 'undone once the day is over');
select is(pg_temp.copy(117, '2027-01-25'), '2', 'a day gone by isn''t changed, like its times');

-- The same once the meeting is cancelled: a time that only the copy made count
-- as protected goes with the copy.
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'protected', '08:10', '08:40');
select pg_temp.slots('2027-01-15', 'protected', '08:10');
set local role authenticated;
select is(pg_temp.meet(130, '2027-01-21', '08:10') || ' ' || pg_temp.meet(131, '2027-01-22', '08:10'), 'confirmed confirmed', 'setup: two meetings on closed times, protected last week');
select is(pg_temp.copy(132, '2027-01-18'), '1', 'setup: she copies last week');
select is(pg_temp.cancel_at('2027-01-21', '08:10', true) || ' ' || pg_temp.cancel_day(133, '2027-01-22'), 'cancelled done', 'she cancels one meeting, and the other one''s whole day');
select is(pg_temp.grid('2027-01-21') || ' / ' || pg_temp.grid('2027-01-22'), '08:10 protected, 08:40 protected / 08:10 protected', 'both times are protected');
select is(pg_temp.undo(132), 'done', 'she undoes the copy');
select is(pg_temp.grid('2027-01-21') || ' / ' || pg_temp.grid('2027-01-22'), 'empty / empty', 'nothing of it is left');

-- A copied time she recorded a meeting on, or left open when cancelling, is
-- her own choice: undoing the copy leaves it, in either order (Codex #4 S4).
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'open', '08:40', '09:05', '10:05', '10:30', '11:00');
set local role authenticated;
select is(pg_temp.copy(120, '2027-01-18'), '5', 'setup: a copied week');
select is(pg_temp.meet(121, '2027-01-21', '08:40') || ' ' || pg_temp.meet(122, '2027-01-21', '09:05'), 'confirmed confirmed', 'setup: two meetings on copied times');
select pg_temp.fixture('28', '2027-01-21', '10:05', 'confirmed');
select pg_temp.fixture('29', '2027-01-21', '10:30', 'confirmed');
select is(pg_temp.cancel_at('2027-01-21', '08:40', false), 'cancelled', 'one is cancelled before the undo, the time left open');
select is(pg_temp.cancel_at('2027-01-21', '10:05', false), 'cancelled', 'so is a student''s appointment');
select is(pg_temp.undo(120), 'done', 'she undoes the copy');
select is(pg_temp.cancel_at('2027-01-21', '09:05', false) || ' ' || pg_temp.cancel_at('2027-01-21', '10:30', false), 'cancelled cancelled',
  'the two others are cancelled after it');
select is(pg_temp.undo(120), 'done', 'and an old tab sends the undo again');
select is(pg_temp.grid('2027-01-21'), '08:40 open, 09:05 open, 10:05 open, 10:30 open', 'all four times stay open; only the untouched one went');

-- Cancelling a meeting and closing its time: a time she had protected is
-- protected again, so « Ouvrir toute la journée » doesn't offer it (Codex #4 Q2).
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'protected', '08:40');
select pg_temp.slots('2027-01-14', 'open', '09:05');
set local role authenticated;
select is(pg_temp.meet(123, '2027-01-14', '08:40') || ' ' || pg_temp.meet(124, '2027-01-14', '09:05') || ' ' || pg_temp.meet(125, '2027-01-14', '10:05'),
  'confirmed confirmed confirmed', 'setup: meetings on a protected, an open and a closed time');
select is(pg_temp.cancel_at('2027-01-14', t, true), 'cancelled', 'she cancels and closes ' || t) from unnest(array['08:40', '09:05', '10:05']) t;
select is(pg_temp.grid('2027-01-14'), '08:40 protected', 'the protected time is protected again, the two others are closed');
select is(pg_temp.call($$ select public.open_day('2027-01-14', gen_random_uuid()) $$), 'done', 'then she opens the whole day');
select matches(pg_temp.grid('2027-01-14'), '08:40 protected, 09:05 open', 'her protected time isn''t offered');

-- On a 50-minute appointment, neither of its two times can take a meeting.
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'open', '10:05', '10:30');
select pg_temp.fixture('10', '2027-01-14', '10:05', 'pending', 'requested');
set local role authenticated;
select is(pg_temp.call($$ select (public.answer_request('b2000000-0000-4000-8000-000000000010', 'accept_long')) ->> 'status' $$), 'confirmed', 'setup: 50 minutes given');
select is(pg_temp.meet(126, '2027-01-14', '10:30'), 'slot_not_available', 'a meeting on its second half: slot_not_available');
select is(pg_temp.bk('10'), 'confirmed granted 10:05-10:55 holds=2', 'it keeps both');

-- Lengths: an empty week takes last week's, a prepared one keeps its own.
reset role;
select pg_temp.reset();
insert into public.slots (date, start_time, end_time, kind) values
  ('2027-01-25', '08:40', '09:10', 'open'), ('2027-01-26', '13:35', '14:05', 'protected'), ('2027-03-01', '08:40', '09:05', 'open'),
  ('2027-03-08', '13:35', '14:05', 'open');
set local role authenticated;
select is(pg_temp.copy(36, '2027-02-01'), '2', 'a 30-minute week copied into an empty one (her setting is 25)');
select is((select string_agg(concat_ws(' ', s ->> 'date', s ->> 'start_time', s ->> 'end_time', s ->> 'kind'), ', ')
             from jsonb_array_elements(public.counselor_slots('2027-02-01')) s where s ->> 'date' < '2027-02-08'),
  '2027-02-01 08:40 09:10 open, 2027-02-02 13:35 14:05 protected', 'stays at 30 minutes');
select is(pg_temp.copy(37, '2027-03-08'), '0', '25-minute times aren''t copied into a week of 30');

-- From today on.
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-04', 'open', '08:40');
select pg_temp.slots('2027-01-05', 'open', '08:40');
select pg_temp.slots('2027-01-07', 'open', '08:40', '09:05');
select pg_temp.at('2027-01-12 10:00');
set local role authenticated;
select is(pg_temp.copy(38, '2027-01-11'), '3', 'on Tuesday she copies into the week going on');
select is(pg_temp.grid('2027-01-11'), 'empty', 'not into Monday, which is over');
select pg_temp.at('2027-01-13 00:00');
select is(pg_temp.undo(38), 'done', 'undone just after midnight');
select is(pg_temp.grid('2027-01-12') || ' / ' || pg_temp.grid('2027-01-14'), '08:40 open / empty', 'the day gone by isn''t touched, the rest is removed');
select is(pg_temp.copy(39, '2027-01-04'), 'day_past', 'a week gone by: day_past');
select pg_temp.at('2027-01-17 23:59');
select is(pg_temp.copy(39, '2027-01-11'), '0', 'on its Sunday evening: nothing left to fill, no error');
select pg_temp.at('2027-01-18 00:00');
select is(pg_temp.copy(40, '2027-01-11'), 'day_past', 'and at midnight it is a week gone by');

-- --- Her settings --------------------------------------------------------------------------------------

reset role;
select pg_temp.reset();
set local role authenticated;
select is(pg_temp.call(q), 'bad_request', 'update_settings, ' || what || ': bad_request')
  from (values ('nothing to change', $$ select public.update_settings(gen_random_uuid()) $$),
               ('no request id', $$ select public.update_settings(null, 30) $$),
               ('a length not in her list', $$ select public.update_settings(gen_random_uuid(), 40) $$),
               ('an hour not in her list (13:30)', $$ select public.update_settings(gen_random_uuid(), p_cutoff_time => '13:30') $$),
               ('an hour with seconds', $$ select public.update_settings(gen_random_uuid(), p_cutoff_time => '13:35:30') $$),
               ('one good value and one bad', $$ select public.update_settings(gen_random_uuid(), 30, '13:30') $$)) x (what, q);
select matches(pg_temp.call($$ select public.update_settings(gen_random_uuid(), p_booking_horizon_weeks => 8) $$), '\[42883\]',
  'the booking horizon isn''t one of her settings: there is no way to send it');
select is(pg_temp.settings(), '25 13:35 t 2', 'nothing changed');
select is(pg_temp.closures(), 'none', 'and no day was recorded as closed');
select is(pg_temp.call(format('select public.update_settings(%L, 45)', pg_temp.id(50))), 'done', 'she picks 45 minutes');
select is(pg_temp.settings(), '45 13:35 t 2', 'only the length changes');
select is(pg_temp.call(format('select public.update_settings(%L, p_approval_mode => false)', pg_temp.id(51))), 'done', 'she switches approval mode off');
select is(pg_temp.settings(), '45 13:35 f 2', 'only that changes');
select is(pg_temp.closures(), 'none', 'neither records a closed day');
select is(pg_temp.call(format('select public.update_settings(%L, 25)', pg_temp.id(52))), 'done', 'then on another device, 25 minutes again');
select is(pg_temp.call(format('select public.update_settings(%L, 45)', pg_temp.id(50))), 'done', 'the first change is sent again');
select is(pg_temp.settings(), '25 13:35 f 2', 'her newer choice stays');
select is(pg_temp.call(format('select public.update_settings(%L, 30)', pg_temp.id(50))), 'bad_request', 'its id with another value: bad_request');
select is(pg_temp.call(format('select public.update_settings(%L, p_approval_mode => true)', pg_temp.id(50))), 'bad_request', 'or another setting');
select is(pg_temp.call(format('select public.close_day(''2027-01-13'', %L)', pg_temp.id(50))), 'bad_request', 'or another action');

-- Every value of her lists is accepted (the lists of rules.js, compared with
-- the table's by a unit test).
select is((select string_agg(pg_temp.call(format('select public.update_settings(gen_random_uuid(), %s)', m)), ',')
             from unnest(array[15, 20, 25, 30, 45]) m), 'done,done,done,done,done', 'every length of her list');
select is((select string_agg(distinct pg_temp.hour(100 + n::int, t::time), ',')
             from unnest(array['12:00', '13:00', '13:35', '14:00', '15:00', '16:00', '17:00', '18:00', '19:00', '20:00'])
                  with ordinality x (t, n)), 'done', 'every hour of her list');

-- A new length is for the weeks with no slot yet (rule 4).
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-11', 'open', '08:40');
set local role authenticated;
select is(pg_temp.call('select public.update_settings(gen_random_uuid(), 30)'), 'done', 'she picks 30 minutes');
select is(pg_temp.call($$ select public.set_cell('2027-01-12', '09:05', 'open', gen_random_uuid()) $$), 'done', 'the week already prepared goes on with 25');
select is(pg_temp.call($$ select public.set_cell('2027-01-19', '09:05', 'open', gen_random_uuid()) $$), 'bad_slot_time', 'an empty week takes the new length');

-- Approval mode off with a request waiting: it waits on, and she can answer it.
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'open', '08:40', '09:05', '10:05');
select pg_temp.fixture('16', '2027-01-14', '08:40', 'pending', 'requested');
set local role authenticated;
select is(pg_temp.call('select public.update_settings(gen_random_uuid(), p_approval_mode => false)'), 'done', 'approval mode off with a request waiting');
select is(pg_temp.bk('16'), 'pending requested 08:40-09:05 holds=1', 'it still waits');
select is(pg_temp.call($$ select (public.answer_request('b2000000-0000-4000-8000-000000000016', 'refuse')) ->> 'status' $$), 'refused', 'and she can still refuse it');

-- Moving the hour later, after the deadline (Monday 14:00: Wednesday closed at
-- 13:35 and nothing has written it yet, the timed job is late).
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-11', 'open', '14:30');
select pg_temp.slots('2027-01-12', 'open', '08:40', '09:05');
select pg_temp.slots('2027-01-13', 'open', '08:40', '09:05', '10:05', '10:30', '11:00');
select pg_temp.slots('2027-01-14', 'open', '08:40', '09:05');
select pg_temp.fixture('17', '2027-01-13', '08:40', 'pending', 'requested');
select pg_temp.fixture('18', '2027-01-13', '10:05', 'confirmed', 'requested');
select pg_temp.fixture('19', '2027-01-14', '08:40', 'pending', 'requested');
select pg_temp.fixture('20', '2027-01-12', '08:40', 'pending');
select pg_temp.at('2027-01-11 14:00');
set local role authenticated;
select is(pg_temp.hour(60, '18:00'), 'done', 'Monday 14:00: she moves the hour from 13:35 to 18:00');
select is(pg_temp.closures(),
  'Mon 11 closed Sat 09 13:35 list Sat 09 13:40, Tue 12 closed Sun 10 13:35 list Sun 10 13:40, Wed 13 closed Mon 11 13:35 list Mon 11 13:40',
  'the three days closed under the old hour keep their closing time and their list''s, weekends included');
select is(pg_temp.bk('17'), 'confirmed dropped 08:40-09:05 holds=1 auto', 'Wednesday''s waiting request is accepted at 25 minutes');
select is(pg_temp.bk('18'), 'confirmed dropped 10:05-10:30 holds=1', 'a confirmed one only loses the longer time');
select is(pg_temp.bk('20'), 'confirmed 08:40-09:05 holds=1 auto', 'and so for Tuesday''s');
select is(pg_temp.bk('19'), 'pending requested 08:40-09:05 holds=1', 'Thursday follows the new hour: it still waits');
select is(pg_temp.settings(), '25 18:00 t 2', 'the new hour is set');
select pg_temp.sign_in('21');
select is(pg_temp.call(format('select public.book_slot(%L, ''sat'', null, null, null, gen_random_uuid())', pg_temp.slot_of('2027-01-13', '11:00'))),
  'day_closed', 'a student: Wednesday doesn''t reopen');
select is(pg_temp.call(format('select (public.book_slot(%L, ''sat'', null, null, null, gen_random_uuid())) ->> ''status''', pg_temp.slot_of('2027-01-14', '09:05'))),
  'pending', 'Thursday is open');
select pg_temp.sign_in('e5');
select is(pg_temp.hour(61, '13:35'), 'done', 'she moves it back');
select is(pg_temp.hour(62, '20:00'), 'done', 'and later again');
select is((select count(*) || ' ' || max(closed_at at time zone 'Asia/Beirut') from pg_temp.days_closed()), '3 2027-01-11 13:35:00', 'the first record stays');
select is(pg_temp.hour(60, '18:00'), 'done', 'the first change is sent again');
select is(pg_temp.settings(), '25 20:00 t 2', 'the hour she chose last stays');

-- Moving it earlier, past the moment (Nadim, 2026-12-20): the day after
-- tomorrow closes when she saves, its list goes 5 minutes later.
reset role;
select pg_temp.reset();
update public.settings set cutoff_time = '15:00';
select pg_temp.slots('2027-01-13', 'open', '08:40', '09:05');
select pg_temp.fixture('22', '2027-01-13', '08:40', 'pending');
select pg_temp.at('2027-01-11 14:00');
set local role authenticated;
select is(pg_temp.hour(63, '13:35'), 'done', 'Monday 14:00: she moves the hour from 15:00 to 13:35');
select is(pg_temp.closures(),
  'Mon 11 closed Sat 09 15:00 list Sat 09 15:05, Tue 12 closed Sun 10 15:00 list Sun 10 15:05, Wed 13 closed Mon 11 14:00 list Mon 11 14:05',
  'Wednesday closes at 14:00, its list is due at 14:05');
select is(pg_temp.bk('22'), 'confirmed 08:40-09:05 holds=1 auto', 'its waiting request is accepted');
select pg_temp.at('2027-01-11 14:10');
select is(pg_temp.hour(64, '15:00'), 'done', 'she moves it back to 15:00');
select matches(pg_temp.closures(), 'Wed 13 closed Mon 11 14:00 list Mon 11 14:05$', 'Wednesday stays closed at 14:00');

-- Around the deadline, both hours still ahead, and a change that isn't one.
create temporary table moments (what text, at text, from_ time, to_ time, days text);
insert into moments values
  ('one second before the deadline, later', '2027-01-11 13:34:59', '13:35', '18:00', 'Mon Tue'),
  ('at the deadline, later',                '2027-01-11 13:35',    '13:35', '18:00', 'Mon Tue Wed'),
  ('one second before the new hour, earlier', '2027-01-11 13:34:59', '15:00', '13:35', 'Mon Tue'),
  ('at the new hour, earlier',              '2027-01-11 13:35',    '15:00', '13:35', 'Mon Tue Wed'),
  ('the same hour again',                   '2027-01-11 16:00',    '13:35', '13:35', ''),
  ('on a Thursday: Saturday has no list',   '2027-01-14 18:00',    '13:35', '20:00', 'Thu Fri'),
  ('on a Saturday: Monday closed today',    '2027-01-16 14:00',    '13:35', '18:00', 'Mon'),
  ('on a Sunday: Monday and Tuesday',       '2027-01-17 14:00',    '13:35', '18:00', 'Mon Tue'),
  ('in the summer: no school day',          '2027-07-12 14:00',    '13:35', '18:00', '');
grant select on moments to authenticated;
create function pg_temp.moved(m moments) returns text language plpgsql as $f$
begin
  perform pg_temp.reset();
  perform pg_temp.old_hour(m.from_);
  perform pg_temp.at(m.at);
  if pg_temp.call(format('select public.update_settings(gen_random_uuid(), p_cutoff_time => %L)', m.to_)) <> 'done' then
    return 'refused';
  end if;
  return (select coalesce(string_agg(to_char(day, 'Dy'), ' ' order by day), '') from pg_temp.days_closed());
end
$f$;
select is(pg_temp.moved(m), m.days, 'changing the hour ' || m.what) from moments m;

-- The step itself, run twice as the timed job may: the second run changes
-- nothing, even with other times.
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-13', 'open', '08:40', '10:05');
select pg_temp.fixture('22', '2027-01-13', '08:40', 'pending', 'requested');
select pg_temp.fixture('23', '2027-01-13', '10:05', 'confirmed', 'requested');
select private.settle_day('2027-01-13', '2027-01-11 13:35+02', '2027-01-11 13:36+02');
select private.settle_day('2027-01-13', '2027-01-11 15:00+02', '2027-01-11 15:01+02');
select is(pg_temp.closures(), 'Wed 13 closed Mon 11 13:35 list Mon 11 13:40', 'settled twice: the first times stay');
select is(pg_temp.bk('22') || ' / ' || pg_temp.bk('23'),
  'confirmed dropped 08:40-09:05 holds=1 auto / confirmed dropped 10:05-10:30 holds=1', 'accepted once, and only the request is marked « auto »');
select is((select string_agg(distinct to_char(updated_at at time zone 'Asia/Beirut', 'HH24:MI'), ' ') from public.bookings where date = '2027-01-13'), '13:36',
  'the second run writes nothing');

-- A day with an appointment still to come can't become a day off by itself:
-- its bookings are cancelled in the same transaction (Codex #4 B3).
select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'open', '08:40', '10:05', '10:30');
select pg_temp.fixture('22', '2027-01-14', '08:40', 'confirmed');
select pg_temp.fixture('23', '2027-01-14', '10:05', 'pending', 'requested');
create function pg_temp.close_school(d date) returns text language sql as $f$
  select pg_temp.call(format('insert into private.days_off (day, label, source) values (%L, ''Fermeture exceptionnelle'', ''closure'') returning ''added''', d))
$f$;
select is(pg_temp.close_school('2027-01-14'), 'day_off_has_bookings', 'a closure on a day with appointments: refused');
update public.bookings set status = 'cancelled', cancelled_by = 'counselor' where id = 'b2000000-0000-4000-8000-000000000022';
select is(pg_temp.close_school('2027-01-14'), 'day_off_has_bookings', 'a request still waiting is enough');
select throws_ok($$ update private.days_off set day = '2027-01-14' where day = '2027-01-20' $$, 'P0001', 'day_off_has_bookings', 'nor can another day off be moved there');
set constraints all deferred;
select is(pg_temp.close_school('2027-01-14'), 'added', 'added first, in one transaction with the cancellation');
update public.bookings set status = 'refused', long_status = 'dropped' where id = 'b2000000-0000-4000-8000-000000000023';
select lives_ok('set constraints all immediate', 'then accepted: nobody is left on that day');
delete from private.days_off where day = '2027-01-14';
-- The same for a school year made shorter.
select pg_temp.reset();
select pg_temp.slots('2027-06-01', 'open', '08:40');
select pg_temp.fixture('22', '2027-06-01', '08:40', 'confirmed');
select throws_ok($$ update private.school_years set last_day = '2027-05-31' where '2027-06-01' between first_day and last_day $$, 'P0001', 'day_off_has_bookings',
  'a school year can''t end before an appointment still to come');
select lives_ok($$ update private.school_years set last_day = '2027-06-01' where '2027-06-01' between first_day and last_day $$, 'but on that day it can');
update private.school_years set last_day = '2027-06-30' where last_day = '2027-06-01';

-- Closed at midday, once a session is over: that day still has its list.
select pg_temp.reset();
select pg_temp.slots('2027-02-08', 'open', '08:40');
select pg_temp.fixture('23', '2027-02-08', '08:40', 'confirmed');
select pg_temp.at('2027-02-08 12:00');
select is(pg_temp.close_school('2027-02-08'), 'added', 'a closure after the day''s last session is accepted');
set local role authenticated;
select is(pg_temp.hour(65, '18:00'), 'done', 'then she moves the hour');
select matches(pg_temp.closures(), '^Mon 08 closed Sat 06 13:35 list Sat 06 13:40', 'the day is recorded with its real time');

-- --- « Annuler les rendez-vous de la journée » -----------------------------------------------------------

reset role;
select pg_temp.reset();
set local role authenticated;
select is(pg_temp.call(q), e, 'cancel_day, ' || what || ': ' || e)
  from (values ('no date', 'bad_request', $$ select public.cancel_day(null, gen_random_uuid()) $$),
               ('a date with no end', 'bad_request', $$ select public.cancel_day('infinity', gen_random_uuid()) $$),
               ('a date past every calendar', 'bad_request', $$ select public.cancel_day('300000-01-03', gen_random_uuid()) $$),
               ('no request id', 'bad_request', $$ select public.cancel_day('2027-01-14', null) $$),
               ('the id of another action', 'bad_request', format('select public.cancel_day(''2027-01-14'', %L)', pg_temp.id(65))),
               ('yesterday', 'day_past', $$ select public.cancel_day('2027-01-10', gen_random_uuid()) $$)) x (what, e, q);

-- Thursday, before its cutoff.
select pg_temp.slots('2027-01-14', 'open', '08:40', '09:05', '10:05', '10:30', '11:00', '11:25', '13:35');
select pg_temp.slots('2027-01-14', 'protected', '07:45');
select pg_temp.slots('2027-01-15', 'open', '08:40');
select pg_temp.fixture('24', '2027-01-14', '08:40', 'pending', 'requested');
select pg_temp.fixture('25', '2027-01-14', '10:05', 'pending', 'requested');
select pg_temp.fixture('26', '2027-01-15', '08:40', 'pending');
select is(pg_temp.call($$ select (public.answer_request('b2000000-0000-4000-8000-000000000025', 'accept_long')) ->> 'status' $$), 'confirmed', 'setup: 50 minutes given');
select is(pg_temp.meet(70, '2027-01-14', '13:35', 'Élève Test 9'), 'confirmed', 'setup: a meeting given in person');
select pg_temp.slots('2027-01-14', 'protected', '14:30');
select is(pg_temp.meet(74, '2027-01-14', '14:30'), 'confirmed', 'setup: and one on a time she had protected');
select is(pg_temp.cancel_day(71, '2027-01-14'), 'done', 'she cancels Thursday');
select is(pg_temp.bk('24') || ' / ' || pg_temp.bk('25'),
  'cancelled dropped 08:40-09:05 holds=0 by=counselor / cancelled granted 10:05-10:55 holds=0 by=counselor',
  'the request and the 50-minute appointment are cancelled, nothing is held');
select is(pg_temp.meet(70, '2027-01-14', '13:35', 'Élève Test 9'), 'cancelled', 'and so is the meeting given in person');
select is(pg_temp.grid('2027-01-14'), '07:45 protected, 14:30 protected', 'the open times are closed, her protected times stay or come back');
select is(pg_temp.bk('26') || ' / ' || pg_temp.grid('2027-01-15'), 'pending 08:40-09:05 holds=1 / 08:40 open', 'Friday isn''t touched');
select is(pg_temp.closures(), 'none', 'the day isn''t past its cutoff: nothing is recorded');
select is((select count(*)::int from jsonb_array_elements(public.counselor_bookings('2027-01-14')) b where b ->> 'date' = '2027-01-14'), 0,
  'none of them is shown to her any more');

-- She opens it again, a student books, and the old click comes back.
select is(pg_temp.call($$ select public.set_cell('2027-01-14', '08:40', 'open', gen_random_uuid()) $$), 'done', 'the day isn''t a holiday: she opens a time again');
select pg_temp.fixture('27', '2027-01-14', '08:40', 'confirmed');
select is(pg_temp.cancel_day(71, '2027-01-14'), 'done', 'the first click is sent again: success');
select is(pg_temp.bk('27') || ' / ' || pg_temp.grid('2027-01-14'), 'confirmed 08:40-09:05 holds=1 / 07:45 protected, 08:40 open, 14:30 protected', 'and changes nothing');
select is(pg_temp.cancel_day(71, '2027-01-15'), 'bad_request', 'its id for another day: bad_request, never a false success');
select is(pg_temp.meet(71, '2027-01-14', '10:05'), 'bad_request', 'or for a meeting');
select is(pg_temp.call(format('select public.set_cell(''2027-01-14'', ''10:05'', ''open'', %L)', pg_temp.id(71))), 'bad_request', 'or a click on her grid');
select is(pg_temp.hour(71, '18:00') || ' ' || pg_temp.copy(71, '2027-01-18'), 'bad_request bad_request', 'or a setting, or a copy');
select is(pg_temp.cancel_day(70, '2027-01-14'), 'bad_request', 'and a meeting''s id can''t cancel the day (Codex #4 S2)');
select pg_temp.at('2027-01-15 09:00');
select is(pg_temp.cancel_day(71, '2027-01-14'), 'done', 'sent again the next day: still a success, not day_past');

-- Today at 08:55: the 50 minutes going on stay whole, the session starting at
-- 09:35 and a request nobody settled are cancelled.
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'open', '07:45', '08:10', '08:40', '09:05', '09:35', '10:05', '10:30');
select pg_temp.fixture('10', '2027-01-14', '07:45', 'confirmed');
select pg_temp.fixture('11', '2027-01-14', '08:40', 'pending', 'requested');
select pg_temp.fixture('12', '2027-01-14', '09:35', 'confirmed');
select pg_temp.fixture('13', '2027-01-14', '10:05', 'pending', 'requested');
set local role authenticated;
select is(pg_temp.call($$ select (public.answer_request('b2000000-0000-4000-8000-000000000011', 'accept_long')) ->> 'status' $$), 'confirmed', 'setup: 50 minutes from 08:40');
select pg_temp.at('2027-01-14 08:55');
select is(pg_temp.cancel_day(72, '2027-01-14'), 'done', 'at 08:55 she falls ill');
select is(pg_temp.bk('10') || ' / ' || pg_temp.bk('11'), 'confirmed 07:45-08:10 holds=1 / confirmed granted 08:40-09:30 holds=2',
  'the session over and the one going on (50 minutes) stay whole');
select is(pg_temp.bk('12') || ' / ' || pg_temp.bk('13'),
  'cancelled 09:35-10:00 holds=0 by=counselor / cancelled dropped 10:05-10:30 holds=0 by=counselor auto',
  'the next ones are cancelled, the request as the accepted appointment it was');
select is(pg_temp.grid('2027-01-14'), '07:45 open, 08:40 open, 09:05 open', 'only the times that hold a session are left');
select is(pg_temp.closures(), 'Thu 14 closed Tue 12 13:35 list Tue 12 13:40', 'the day is recorded as closed at its real hour');

-- At the second a session starts, it isn't cancelled.
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'open', '08:40', '10:05');
select pg_temp.fixture('10', '2027-01-14', '08:40', 'confirmed');
select pg_temp.fixture('11', '2027-01-14', '10:05', 'pending', 'requested');
select pg_temp.slots('2027-01-14', 'protected', '08:10');
set local role authenticated;
select is(pg_temp.meet(75, '2027-01-14', '08:10'), 'confirmed', 'setup: a meeting at 08:10, a time she had protected');
select pg_temp.at('2027-01-14 08:40');
select is(pg_temp.cancel_day(73, '2027-01-14'), 'done', 'at 08:40 sharp');
select is(pg_temp.bk('10') || ' / ' || pg_temp.bk('11'), 'confirmed 08:40-09:05 holds=1 / cancelled dropped 10:05-10:30 holds=0 by=counselor auto',
  'the session that starts then stays');
select is(pg_temp.meet(75, '2027-01-14', '08:10'), 'confirmed', 'so does the meeting going on since 08:10');
select is(pg_temp.grid('2027-01-14'), '08:10 open, 08:40 open', 'with its time, not protected under it');

-- In the 5 minutes between the cutoff and her list: a closed day keeps its times.
reset role;
select pg_temp.reset();
select pg_temp.slots('2027-01-13', 'open', '08:40', '09:05');
select pg_temp.fixture('10', '2027-01-13', '08:40', 'pending');
insert into private.days_closed (day, closed_at, list_due_at) values ('2027-01-13', '2027-01-11 13:33+02', '2027-01-11 13:38+02');
select pg_temp.at('2027-01-11 13:37');
set local role authenticated;
select is(pg_temp.cancel_day(77, '2027-01-13'), 'done', 'a day already recorded as closed');
select is(pg_temp.closures(), 'Wed 13 closed Mon 11 13:33 list Mon 11 13:38', 'its record isn''t changed');
select is(pg_temp.bk('10'), 'cancelled 08:40-09:05 holds=0 by=counselor auto', 'its request was accepted, then cancelled');

-- A Saturday, and a closure with an appointment left on it.
select is(pg_temp.cancel_day(78, '2027-01-16'), 'done', 'a Saturday: nothing to cancel');
select pg_temp.at('2027-01-15 10:00');
select is(pg_temp.cancel_day(76, '2027-01-16'), 'done', 'or once it is past its « cutoff »');
select is(pg_temp.closures(), 'Wed 13 closed Mon 11 13:33 list Mon 11 13:38', 'no list will ever be sent for a Saturday');
reset role;
select is((select string_agg(day::text, ' ' order by created_at, day) from private.grid_requests where action = 'cancel_day'),
  '2027-01-14 2027-01-22 2027-01-13 2027-01-16 2027-01-14 2027-01-14 2027-01-16', 'one line per finished click, retries and refusals left out');

-- --- The table's own lock: a click with no day is only ever about her settings --------------------------

select throws_ok($$ insert into private.grid_requests (request_id, action, created_at) values (gen_random_uuid(), 'open_day', now()) $$,
  '23514', null, 'a grid click always has its day');

select * from finish();
rollback;
