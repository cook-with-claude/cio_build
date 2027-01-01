-- What the students' screens read, and their timetable, called the way the
-- browser will call them: signed in (role authenticated, the id in the token)
-- (M1, Codex checkpoint #4; docs/architecture.md 6 and 8.4).
--
-- The clock is replaced as in 40_book_slot (setting test.now, Beirut time),
-- inside this rolled-back transaction only.
--
-- Fake data only (rule 6). "Today" is Mon 2027-01-11 10:00: Tue 12 closed on
-- Sunday, Wed 13 is open until 13:35, the last day of the window is Mon 25.
-- Thu 21 is made a closure below. The week of Mon 18 has 30-minute slots.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(123);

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
create function pg_temp.at(t text) returns void language sql as $f$
  select set_config('test.now', t, true)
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

-- list_bookable_slots, short: the times (own ones with the end of the booking's
-- id), and the days with a reason (« + »: a time is free tomorrow).
create function pg_temp.times() returns text language sql as $f$
  select coalesce(string_agg(to_char((s ->> 'date')::date, 'DD') || ' ' || (s ->> 'start_time') || '-' || (s ->> 'end_time')
                             || coalesce(' mine:' || right(s ->> 'booking_id', 2), ''), ', ' order by n), 'none')
    from jsonb_array_elements(public.list_bookable_slots() -> 'slots') with ordinality x (s, n)
$f$;
create function pg_temp.days() returns text language sql as $f$
  select coalesce(string_agg(to_char((d ->> 'date')::date, 'DD') || ' ' || concat_ws(':', coalesce(d ->> 'reason', 'open'), d ->> 'label')
                             || case (d ->> 'free_tomorrow')::boolean when true then '+' when false then '' else '?' end,
                             ', ' order by n), 'none')
    from jsonb_array_elements(public.list_bookable_slots() -> 'days') with ordinality x (d, n)
$f$;
create function pg_temp.off(query text) returns text language sql as $f$
  select coalesce(string_agg(d ->> 'date' || ' ' || (d ->> 'label'), ', ' order by n), 'none')
    from jsonb_array_elements(pg_temp.call(query)::jsonb) with ordinality x (d, n)
$f$;

-- One of my_bookings(), without its empty fields.
create function pg_temp.mine(k text) returns jsonb language sql as $f$
  select jsonb_strip_nulls(b) - 'id'
    from jsonb_array_elements(public.my_bookings()) b
   where b ->> 'id' = 'b4000000-0000-4000-8000-0000000000' || k
$f$;
create function pg_temp.my_ids() returns text language sql as $f$
  select coalesce(string_agg(right(b ->> 'id', 2), ' ' order by n), 'none')
    from jsonb_array_elements(public.my_bookings()) with ordinality x (b, n)
$f$;

-- Saves or deletes the caller's timetable; `tap`: the request id's end.
create function pg_temp.save(weeks jsonb, tap int) returns text language sql as $f$
  select pg_temp.call(format('select public.save_my_timetable(%L, %L)', weeks, 'c5000000-0000-4000-8000-' || lpad(tap::text, 12, '0')))
$f$;
create function pg_temp.remove(tap int) returns text language sql as $f$
  select pg_temp.call(format('select public.delete_my_timetable(%L)', 'c5000000-0000-4000-8000-' || lpad(tap::text, 12, '0')))
$f$;

-- A timetable grid, every period of both weeks set to `value`.
create function pg_temp.grid(value jsonb default 'true') returns jsonb language sql as $f$
  select jsonb_build_object('Q1', w, 'Q2', w)
    from (select jsonb_object_agg(d::text, p) w
            from generate_series(1, 5) d,
                 (select jsonb_object_agg(t, value) p
                    from unnest(array['07:45', '08:40', '10:05', '11:00', '11:55', '12:50', '13:35', '14:30']) t) x) y
$f$;
create function pg_temp.saved(k text) returns text language sql security definer as $f$
  select coalesce((select t.school_year || ' ' || coalesce(t.weeks #>> '{Q1,1,08:40}', '?') || ' ' || to_char(t.updated_at at time zone 'Asia/Beirut', 'YYYY-MM-DD HH24:MI')
                     from public.timetables t where t.student_id = ('00000000-0000-4000-8000-0000000000' || k)::uuid), 'nothing')
$f$;

-- --- Fake people --------------------------------------------------------------------
-- a1 A: a confirmed booking; b2 B: a 50-minute one; c3 C: a Première with a
-- request waiting; d4 D: no class yet; 09 I, 10 J: nothing booked; 11 K: many
-- old and cancelled bookings; e5: the counselor; c4: an address stored as a
-- counselor's, not linked yet; 07: no profile; ee: off the school's domain.
set local session_replication_role = replica;
insert into auth.users (id, email)
select ('00000000-0000-4000-8000-0000000000' || k)::uuid, 'compte.' || k || case when k = 'ee' then '@autre.test' else '@example.test' end
  from unnest(array['a1', 'b2', 'c3', 'd4', '09', '10', '11', 'e5', 'c4', '07', 'ee']) k;
set local session_replication_role = origin;

insert into public.profiles (id, email, full_name, class_name, level, class_year)
select u.id, u.email, 'Compte Test', 'Terminale B', 'terminale', '2026-2027'
  from auth.users u where u.id::text ~ '(a1|b2|09|10|11|c4|ee)$' and u.email ~ '^compte\.';
insert into public.profiles (id, email, full_name, class_name, level, class_year) values
  ('00000000-0000-4000-8000-0000000000c3', 'compte.c3@example.test', 'Compte Test', 'Première A', 'premiere', '2026-2027'),
  ('00000000-0000-4000-8000-0000000000d4', 'compte.d4@example.test', 'Compte Test', null, null, null),
  ('00000000-0000-4000-8000-0000000000e5', 'compte.e5@example.test', 'Conseillère Test', null, null, null);

insert into private.counselors (email) values ('compte.e5@example.test'), ('compte.c4@example.test');
insert into private.config (allowed_domain, counselor_notify_email) values ('example.test', 'compte.e5@example.test');
update private.counselors set user_id = '00000000-0000-4000-8000-0000000000e5' where email = 'compte.e5@example.test';

-- --- Her slots ----------------------------------------------------------------------
insert into public.slots (date, start_time, end_time, kind) values
  ('2027-01-08', '08:40', '09:05', 'open'),       -- last Friday: A2's session, over
  ('2027-01-11', '08:40', '09:05', 'open'),       -- today, over: J's
  ('2027-01-11', '10:05', '10:30', 'open'),       -- today, free
  ('2027-01-12', '08:40', '09:05', 'open'),       -- closed since Sunday, free
  ('2027-01-13', '08:40', '09:05', 'open'),       -- C's request
  ('2027-01-13', '09:05', '09:30', 'open'),       -- free
  ('2027-01-13', '10:05', '10:30', 'protected'),
  ('2027-01-14', '08:40', '09:05', 'open'),       -- A's
  ('2027-01-14', '10:05', '10:30', 'open'),       -- B's, 50 minutes
  ('2027-01-14', '10:30', '10:55', 'open'),       --   and its second half
  ('2027-01-14', '11:00', '11:25', 'open'),       -- a meeting given in person
  ('2027-01-15', '08:40', '09:05', 'open'),       -- free
  ('2027-01-18', '08:40', '09:10', 'open'),       -- free, 30 minutes
  ('2027-01-25', '08:40', '09:05', 'open'),       -- free, last day of the window
  ('2027-01-26', '08:40', '09:05', 'open');       -- one day too far

-- A booking as book_slot writes it: id ending in `k`, for the student ending in
-- `s` (none: a meeting given in person), on the slot of `d` at `t`; a granted
-- longer time also holds the next slot.
create function pg_temp.fixture(k text, s text, d date, t time, status text, long text default null) returns void
language sql as $f$
  with x as (select * from public.slots where date = d and start_time = t),
  y as (select * from public.slots where date = d and start_time = (select end_time from x) and long = 'granted'),
  b as (
    insert into public.bookings (id, source, student_id, slot_id, date, start_time, end_time, topic, topic_other, status,
                                 long_status, long_reason, long_reason_other, request_id)
    select ('b4000000-0000-4000-8000-0000000000' || k)::uuid, case when s is null then 'in_person' else 'online' end,
           ('00000000-0000-4000-8000-0000000000' || s)::uuid,
           x.id, d, t, coalesce((select end_time from y), x.end_time),
           case when s is not null then 'autre' end, case when s is not null then 'Mot secret ' || k end, status, long,
           case when long is not null then 'autre' end, case when long is not null then 'Raison secrète ' || k end,
           gen_random_uuid()
      from x
    returning *)
  insert into public.slot_holds (slot_id, booking_id, position)
  select x.id, b.id, 1 from x, b union all select y.id, b.id, 2 from y, b
$f$;
select pg_temp.fixture('a2', 'a1', '2027-01-08', '08:40', 'confirmed');
select pg_temp.fixture('a1', 'a1', '2027-01-14', '08:40', 'confirmed');
select pg_temp.fixture('b2', 'b2', '2027-01-14', '10:05', 'confirmed', 'granted');
select pg_temp.fixture('c3', 'c3', '2027-01-13', '08:40', 'pending', 'requested');
select pg_temp.fixture('10', '10', '2027-01-11', '08:40', 'confirmed');
select pg_temp.fixture('99', null, '2027-01-14', '11:00', 'confirmed');

-- --- Who may call ------------------------------------------------------------------------

create temporary table calls (n int, query text);
insert into calls values
  (1, 'select public.my_bookings()'),
  (2, 'select public.list_bookable_slots()'),
  (3, format('select public.save_my_timetable(%L, gen_random_uuid())', pg_temp.grid())),
  (4, $$ select public.list_days_off('2027-01-11', '2027-01-25') $$),
  (5, 'select public.delete_my_timetable(gen_random_uuid())');
grant select on calls to anon, authenticated, service_role;

set local role anon;
select is((select count(*)::int from calls where pg_temp.call(query) ~ '^permission denied for function .* \[42501\]$'), 5,
  'signed out (anon): none of the five functions can even be called');
reset role;
set local role service_role;
select is((select count(*)::int from calls where pg_temp.call(query) ~ '^permission denied for function .* \[42501\]$'), 5,
  'the service key: none of them either');
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"role": "authenticated"}', true);
select is((select string_agg(distinct pg_temp.call(query), ',') from calls), 'not_signed_in',
  'a token without a user: not_signed_in, everywhere');
select pg_temp.sign_in('07');
select is((select string_agg(distinct pg_temp.call(query), ',') from calls where n <= 4), 'no_profile',
  'an account with no profile: no_profile');
select is(pg_temp.remove(12), 'done', 'but deleting a timetable is never refused: there is none');
select pg_temp.sign_in('ee');
select is((select string_agg(distinct pg_temp.call(query), ',') from calls where n <= 4), 'not_school_account',
  'an address off the school''s domain: not_school_account');
select pg_temp.sign_in('e5');
select is((select string_agg(distinct pg_temp.call(query), ',') from calls where n <= 3), 'not_a_student',
  'the counselor: not_a_student for what is a student''s');
select is(pg_temp.call(query), '[]', 'and the days off, like a student') from calls where n = 4;
select pg_temp.sign_in('c4');
select is(pg_temp.my_ids(), 'none', 'an address stored as a counselor''s, not linked yet: a student''s account like another');
reset role;

-- --- my_bookings ------------------------------------------------------------------------------

set local role authenticated;
select pg_temp.sign_in('09');
select is(public.my_bookings(), '[]'::jsonb, 'nothing booked: an empty list');
select pg_temp.sign_in('a1');
select is(pg_temp.my_ids(), 'a2 a1', 'A: their own two bookings, the past one first, nobody else''s');
select is((select string_agg(distinct k, ',') from jsonb_array_elements(public.my_bookings()) b, lateral (select string_agg(x, ' ' order by x) from jsonb_object_keys(b) x) y (k)),
  'auto_accepted cancelled_by date end_time id long_reason long_reason_other long_status start_time status topic topic_other',
  'exactly these fields: no account, name, class, address nor request id');
select is(pg_temp.mine('a1'),
  '{"status": "confirmed", "auto_accepted": false, "date": "2027-01-14", "start_time": "08:40", "end_time": "09:05", "topic": "autre", "topic_other": "Mot secret a1"}'::jsonb,
  'the coming one, with its topic and their own words');
select is(pg_temp.mine('a2'),
  '{"status": "confirmed", "auto_accepted": false, "date": "2027-01-08", "start_time": "08:40", "end_time": "09:05"}'::jsonb,
  'a session that is over: when it was, no longer what about');
select pg_temp.sign_in('10');
select is(pg_temp.mine('10') ? 'topic', false, 'over since this morning: the same');
select pg_temp.at('2027-01-11 09:04');
select is(pg_temp.mine('10') ->> 'topic_other', 'Mot secret 10', 'a minute before it ends: still with its topic');
select pg_temp.at('2027-01-11 09:05');
select is(pg_temp.mine('10') ->> 'topic_other', null, 'at its end: without');
select pg_temp.at('2027-01-11 10:00');
select pg_temp.sign_in('b2');
select is(pg_temp.my_ids(), 'b2', 'B: theirs only');
select is(pg_temp.mine('b2') - 'topic' - 'topic_other',
  '{"status": "confirmed", "auto_accepted": false, "date": "2027-01-14", "start_time": "10:05", "end_time": "10:55", "long_status": "granted", "long_reason": "autre", "long_reason_other": "Raison secrète b2"}'::jsonb,
  'a 50-minute appointment is one booking, with its whole time and its reason');
select pg_temp.at('2027-01-14 10:54');
select is(pg_temp.mine('b2') ->> 'topic_other', 'Mot secret b2', 'its topic stays through its second half');
select pg_temp.at('2027-01-14 10:55');
select is(pg_temp.mine('b2') ->> 'topic_other', null, 'and goes at its end');
select pg_temp.at('2027-01-11 10:00');

-- A request, before and after its day's cutoff, without the timed job.
select pg_temp.sign_in('c3');
select is(pg_temp.mine('c3') - 'topic' - 'topic_other',
  '{"status": "pending", "auto_accepted": false, "date": "2027-01-13", "start_time": "08:40", "end_time": "09:05", "long_status": "requested", "long_reason": "autre", "long_reason_other": "Raison secrète c3"}'::jsonb,
  'a request waiting for her answer');
select pg_temp.at('2027-01-11 13:34');
select is(pg_temp.mine('c3') ->> 'status', 'pending', '13:34: still waiting');
select pg_temp.at('2027-01-11 13:35');
select is(pg_temp.mine('c3') - 'topic' - 'topic_other',
  '{"status": "confirmed", "auto_accepted": true, "date": "2027-01-13", "start_time": "08:40", "end_time": "09:05", "long_status": "dropped"}'::jsonb,
  '13:35: accepted automatically at 25 minutes; the longer time and its reason are gone');
select pg_temp.at('2027-01-11 10:00');
reset role;

-- She refuses the request a moment before the cutoff, while the student's screen
-- is loading: here, at the very moment the function reads the clock.
create or replace function private.now_moment()
returns timestamptz
language plpgsql
volatile
set search_path = ''
as $$
begin
  if current_setting('test.refuse', true) = 'yes' then
    update public.bookings set status = 'refused' where id = 'b4000000-0000-4000-8000-0000000000c3';
  end if;
  return current_setting('test.now')::timestamp at time zone 'Asia/Beirut';
end
$$;
savepoint refused_meanwhile;
select set_config('test.refuse', 'yes', true), pg_temp.at('2027-01-11 13:35');
set local role authenticated;
select pg_temp.sign_in('c3');
select is(pg_temp.mine('c3'),
  '{"status": "refused", "auto_accepted": false, "date": "2027-01-13", "start_time": "08:40", "end_time": "09:05", "long_status": "dropped"}'::jsonb,
  'refused while the list was loading: never read as accepted, and without its topic');
rollback to refused_meanwhile;
reset role;

-- Cancelled and refused ones: from today on, without topic, words or reasons.
insert into public.bookings (id, student_id, date, start_time, end_time, topic, topic_other, status, cancelled_by, late_reason, request_id)
select ('b4000000-0000-4000-8000-0000000000' || k)::uuid, '00000000-0000-4000-8000-000000000011', d, '08:40', '09:05', 'autre', 'Mot secret',
       st, by_whom, late, gen_random_uuid()
  from (values ('31', date '2027-01-08', 'cancelled', 'student', null),
               ('32', '2027-01-10', 'refused', null, null),
               ('33', '2027-01-11', 'cancelled', 'student', 'malade'),
               ('34', '2027-01-13', 'refused', null, null),
               ('35', '2027-01-14', 'cancelled', 'counselor', null),
               ('36', '2027-01-15', 'cancelled', 'school', null)) x (k, d, st, by_whom, late);
set local role authenticated;
select pg_temp.sign_in('11');
select is(pg_temp.my_ids(), '33 34 35 36', 'refused or cancelled: from today on only');
select is(pg_temp.mine('36'),
  '{"status": "cancelled", "auto_accepted": false, "date": "2027-01-15", "start_time": "08:40", "end_time": "09:05", "cancelled_by": "school"}'::jsonb,
  'who cancelled is said (the school, not the counselor)');
select is(pg_temp.mine('33'),
  '{"status": "cancelled", "auto_accepted": false, "date": "2027-01-11", "start_time": "08:40", "end_time": "09:05", "cancelled_by": "student"}'::jsonb,
  'the topic, the words and the reason of a late cancellation are not');
select is(pg_temp.mine('34') ->> 'status', 'refused', 'a request she refused');
reset role;

-- --- list_bookable_slots ------------------------------------------------------------------------

set local role authenticated;
select pg_temp.sign_in('09');
select is((select string_agg(x, ' ' order by x) from jsonb_object_keys(public.list_bookable_slots()) x), 'days now slots', 'the time and two lists');
select is(public.list_bookable_slots() ->> 'now', '2027-01-11T10:00:00.000+02:00', 'the server''s Beirut time, with its offset');
select is((select string_agg(distinct k, ',') from jsonb_array_elements(public.list_bookable_slots() -> 'slots') s, lateral (select string_agg(x, ' ' order by x) from jsonb_object_keys(s) x) y (k)),
  'booking_id date end_time id start_time', 'a time: exactly these fields, never whether it is protected or who has it');
select is((select string_agg(distinct k, ',') from jsonb_array_elements(public.list_bookable_slots() -> 'days') d, lateral (select string_agg(x, ' ' order by x) from jsonb_object_keys(d) x) y (k)),
  'date free_tomorrow label reason', 'a day: exactly these');
select is(pg_temp.times(), '13 09:05-09:30, 15 08:40-09:05, 18 08:40-09:10, 25 08:40-09:05',
  'I: the open and free times from the first day still open to today + 14; not today''s, a closed day''s, a protected, a requested, a booked or an in-person one');
select is(pg_temp.days(), '12 closed, 13 open, 14 open, 15 open, 18 open, 19 open, 20 open, 21 open, 22 open, 25 open',
  'each weekday from tomorrow to today + 14, and why it is closed');

-- Someone else's protected, taken or closed time: the same answer.
reset role;
create temporary table seen (what text, answer jsonb);
grant all on seen to authenticated;
set local role authenticated;
insert into seen values ('taken', public.list_bookable_slots());
reset role;
savepoint others;
delete from public.bookings where id = 'b4000000-0000-4000-8000-0000000000b2';
update public.slots set kind = 'protected' where date = '2027-01-14' and start_time in ('10:05', '10:30');
set local role authenticated;
select is(public.list_bookable_slots(), (select answer from seen), 'the same answer when a taken time is protected instead');
reset role;
delete from public.slots where date = '2027-01-14' and start_time in ('10:05', '10:30');
set local role authenticated;
select is(public.list_bookable_slots(), (select answer from seen), 'or closed');
reset role;
rollback to others;

-- Their own.
set local role authenticated;
select pg_temp.sign_in('a1');
select is(pg_temp.times(), '08 08:40-09:05 mine:a2, 13 09:05-09:30, 14 08:40-09:05 mine:a1, 15 08:40-09:05, 18 08:40-09:10, 25 08:40-09:05',
  'A: the same times (a student with a booking still sees them), plus their own, marked');
select pg_temp.sign_in('b2');
select is(pg_temp.times(), '13 09:05-09:30, 14 10:05-10:30 mine:b2, 14 10:30-10:55 mine:b2, 15 08:40-09:05, 18 08:40-09:10, 25 08:40-09:05',
  'B: both halves of their 50 minutes are marked theirs');
select pg_temp.sign_in('c3');
select is(pg_temp.times(), '13 08:40-09:05 mine:c3, 13 09:05-09:30, 15 08:40-09:05, 18 08:40-09:10, 25 08:40-09:05',
  'C: their request too');
select pg_temp.sign_in('d4');
select is(pg_temp.times(), '13 09:05-09:30, 15 08:40-09:05, 18 08:40-09:10, 25 08:40-09:05', 'no class yet: sees the times all the same (Q11)');
reset role;

-- A time A gave back, then taken by B: never A's again.
savepoint given_back;
update public.bookings set status = 'cancelled', cancelled_by = 'student' where id = 'b4000000-0000-4000-8000-0000000000a1';
set local role authenticated;
select pg_temp.sign_in('a1');
select ok(pg_temp.times() like '%, 14 08:40-09:05, %', 'A cancels: the time is free again, no longer theirs');
reset role;
select pg_temp.fixture('b9', '09', '2027-01-14', '08:40', 'confirmed');
set local role authenticated;
select ok(pg_temp.times() not like '%14 08:40%', 'someone else takes it: A doesn''t see it at all');
reset role;
rollback to given_back;

-- Around Wednesday's cutoff, and the same-week rule.
set local role authenticated;
select pg_temp.sign_in('09');
select pg_temp.at('2027-01-11 13:34');
select ok(pg_temp.times() like '13 09:05%' and pg_temp.days() like '12 closed, 13 open, 14 open, 15 open, 18 open%', 'Monday 13:34: Wednesday is open');
select pg_temp.at('2027-01-11 13:35');
select is(pg_temp.days(), '12 closed, 13 closed, 14 same_week, 15 same_week+, 18 open, 19 open, 20 open, 21 open, 22 open, 25 open',
  '13:35: Wednesday closes, the rest of the week waits until tomorrow; Friday has a free time then, Thursday (all taken) not');
select is(pg_temp.times(), '18 08:40-09:10, 25 08:40-09:05', 'which time isn''t said: this week''s are gone, like Wednesday''s (rule 2)');
select pg_temp.sign_in('a1');
select is(pg_temp.times(), '08 08:40-09:05 mine:a2, 14 08:40-09:05 mine:a1, 18 08:40-09:10, 25 08:40-09:05', 'their own appointment this week stays');
select pg_temp.sign_in('09');
select pg_temp.at('2027-01-12 00:00');
select is(pg_temp.days(), '13 closed, 14 open, 15 open, 18 open, 19 open, 20 open, 21 open, 22 open, 25 open, 26 open',
  'midnight: the window moves by a day');
select ok(pg_temp.times() like '%, 26 08:40-09:05', 'and the 26th appears');
select pg_temp.at('2027-01-16 20:00');
select is(pg_temp.days(), '18 closed, 19 open, 20 open, 21 open, 22 open, 25 open, 26 open, 27 open, 28 open, 29 open',
  'Saturday evening: Monday closed at 13:35, the coming week is not « this week »');
select pg_temp.at('2027-01-11 10:00');
reset role;

-- Every time listed can be booked, and no other one.
savepoint referee;
create function pg_temp.try(slot uuid) returns boolean language plpgsql as $f$
begin
  begin
    perform public.book_slot(slot, 'parcoursup', null, null, null, gen_random_uuid());
    raise exception 'undo';
  exception when others then
    return sqlerrm = 'undo';
  end;
end
$f$;
create temporary table every_slot as select id from public.slots;
grant select on every_slot to authenticated;
set local role authenticated;
create function pg_temp.listed_ids() returns text language sql as $f$
  select string_agg(s ->> 'id', ',' order by (s ->> 'id')::uuid) from jsonb_array_elements(public.list_bookable_slots() -> 'slots') s
$f$;
create function pg_temp.bookable_ids() returns text language sql as $f$
  select string_agg(id::text, ',' order by id) from every_slot where pg_temp.try(id)
$f$;
select is(pg_temp.bookable_ids(), pg_temp.listed_ids(), 'what is listed is exactly what book_slot accepts');
select pg_temp.at('2027-01-11 13:35');
select is(pg_temp.bookable_ids(), pg_temp.listed_ids(), 'after the hour too');
select pg_temp.at('2027-01-12 08:00');
select ok(pg_temp.bookable_ids() = pg_temp.listed_ids() and pg_temp.times() like '15 08:40%', 'and the next morning, when Friday''s time is back, as announced');
reset role;
rollback to referee;

-- Première before the end of the Toussaint break; holidays; the ends of the year.
insert into public.slots (date, start_time, end_time, kind) values
  ('2026-10-21', '08:40', '09:05', 'open'), ('2027-06-30', '08:40', '09:05', 'open');
set local role authenticated;
select pg_temp.sign_in('c3');
select pg_temp.at('2026-10-12 10:00');
select is(pg_temp.times(), '21 08:40-09:05, 13 08:40-09:05 mine:c3', 'a Première before the Toussaint break sees the times (booking is refused)');
select pg_temp.sign_in('09');
select is(pg_temp.days(), '13 closed, 14 open, 15 open, 16 open, 19 open, 20 open, 21 open, 22 open, 23 open, 26 holiday:Vacances de mi-trimestre',
  'a holiday gives its name');
select pg_temp.at('2026-10-24 10:00');
select ok(pg_temp.days() like '26 holiday:Vacances de mi-trimestre, 27 holiday:Vacances de mi-trimestre, %02 open, 03 open%',
  'a holiday past its cutoff is still called a holiday, not closed');
-- (The label is « Vacances d'été » once the next year's calendar is added.)
select pg_temp.at('2027-06-28 14:00');
select ok(pg_temp.days() ~ '^29 closed, 30 closed, 01 holiday:[^,]+, 02 holiday:[^,]+, 05 holiday:[^,]+, 06 .*, 12 holiday:[^,]+$' and pg_temp.days() !~ 'open',
  'after the last day of school: every day off, with a name');
select pg_temp.at('2027-06-27 10:00');
select is(pg_temp.times(), '30 08:40-09:05', 'the last day of the year can still be booked');
select pg_temp.at('2027-01-11 10:00');
reset role;

-- A sudden closure on Thu 21; a day recorded as closed; a missing setting.
savepoint closed_days;
insert into private.closures (closure, day, label, created_at) values (900, '2027-01-21', 'Grève', now());
insert into private.days_off (day, label, source) values ('2027-01-21', 'Grève', 'closure');
insert into private.days_closed (day, closed_at, list_due_at) values ('2027-01-15', now(), now());
set local role authenticated;
select is(pg_temp.days(), '12 closed, 13 open, 14 open, 15 closed, 18 open, 19 open, 20 open, 21 holiday:Grève, 22 open, 25 open',
  'a closure gives its name; a day recorded as closed stays closed, whatever the hour is now');
select is(pg_temp.times(), '13 09:05-09:30, 18 08:40-09:10, 25 08:40-09:05', 'and its times are not listed');
select is(pg_temp.off($$ select public.list_days_off('2027-01-18', '2027-01-22') $$), '2027-01-21 Grève', 'list_days_off names the closure too');
reset role;
rollback to closed_days;
savepoint no_settings;
delete from public.settings;
set local role authenticated;
select is(public.list_bookable_slots(), '{"now": "2027-01-11T10:00:00.000+02:00", "days": [], "slots": []}'::jsonb, 'no settings: nothing is listed');
select pg_temp.sign_in('a1');
select is(pg_temp.my_ids(), 'a2 a1', 'but the student''s own appointments are still there (Codex #4 S4)');
reset role;
rollback to no_settings;

-- The night the clocks go back, 23:30 comes twice: « now » tells them apart (Codex #4 S3).
savepoint clocks_back;
create or replace function private.now_moment()
returns timestamptz
language sql
volatile
set search_path = ''
as $$
  select current_setting('test.now')::timestamp at time zone 'UTC'
$$;
set local role authenticated;
select pg_temp.sign_in('09');
select pg_temp.at('2026-10-24 20:30');
select is(public.list_bookable_slots() ->> 'now', '2026-10-24T23:30:00.000+03:00', 'the first 23:30, summer time');
select pg_temp.at('2026-10-24 21:30');
select is(public.list_bookable_slots() ->> 'now', '2026-10-24T23:30:00.000+02:00', 'the second one, an hour later');
reset role;
rollback to clocks_back;

-- --- list_days_off --------------------------------------------------------------------------------

set local role authenticated;
select pg_temp.sign_in('09');
select is(pg_temp.off($$ select public.list_days_off('2027-02-08', '2027-02-16') $$),
  '2027-02-09 Saint Maron, 2027-02-15 Vacances d’hiver, 2027-02-16 Vacances d’hiver', 'days off with their names, weekdays only, both ends included');
select is(pg_temp.off($$ select public.list_days_off('2027-02-09', '2027-02-09') $$), '2027-02-09 Saint Maron', 'one day');
select is(public.list_days_off('2027-02-01', '2027-02-05'), '[]'::jsonb, 'a school week: none');
select is(pg_temp.off($$ select public.list_days_off('2026-09-10', '2026-09-14') $$),
  '2026-09-10 Calendrier scolaire non disponible, 2026-09-11 Calendrier scolaire non disponible', 'before the first one');
reset role;
-- (The expected days come from the table, not from the function's own answer:
-- Codex #4 S5.)
create temporary table year_off as
  select coalesce(string_agg(to_char(o.day, 'YYYY-MM-DD') || ' ' || o.label, ', ' order by o.day), 'none') as list, count(*)::int as n
    from private.days_off o where o.day between '2026-09-14' and '2027-06-30' and extract(isodow from o.day) < 6;
grant select on year_off to authenticated;
set local role authenticated;
select is(pg_temp.off($$ select public.list_days_off('2026-09-14', '2027-06-30') $$), (select list from year_off), 'a whole school year at once: every day off, once, by name');
select ok((select n > 20 from year_off), '(and there are some)');
select is((select string_agg(distinct pg_temp.call(format('select public.list_days_off(%s, %s)', a, b)), ',')
    from (values ('null', $$'2027-01-01'$$), ($$'2027-01-01'$$, 'null'), ($$'2027-01-02'$$, $$'2027-01-01'$$), ($$'2027-01-01'$$, $$'2028-02-06'$$),
                 ($$'-infinity'$$, $$'infinity'$$), ($$'infinity'$$, $$'infinity'$$), ($$'1999-12-31'$$, $$'2000-01-05'$$), ($$'2100-01-01'$$, $$'2100-01-02'$$)) x (a, b)),
  'bad_request', 'a missing, reversed, endless, too old, too far or too long range: bad_request');
select is(pg_temp.call($$ select jsonb_typeof(public.list_days_off('2027-01-01', '2028-02-05')) $$), 'array', '401 days: the longest range');
reset role;
-- The end of the calendar, with a last year that isn't a real one: still true
-- once next year's is added (Codex #4 S5).
savepoint last_year;
insert into private.school_years (name, first_day, last_day, toussaint_end) values ('2098-2099', '2098-09-15', '2099-06-25', '2098-11-02');
set local role authenticated;
select is(pg_temp.off($$ select public.list_days_off('2098-09-11', '2098-09-15') $$), '2098-09-11 Vacances d’été, 2098-09-12 Vacances d’été',
  'before a listed year, after another: the summer');
select is(pg_temp.off($$ select public.list_days_off('2099-06-25', '2099-06-29') $$),
  '2099-06-26 Calendrier scolaire non disponible, 2099-06-29 Calendrier scolaire non disponible', 'after the last one: no calendar');
reset role;
rollback to last_year;

-- --- save_my_timetable, delete_my_timetable -------------------------------------------------------

set local role authenticated;
select pg_temp.sign_in('a1');
select is(pg_temp.save(pg_temp.grid(), 1), 'done', 'A saves a timetable');
select is(pg_temp.saved('a1'), '2026-2027 true 2027-01-11 10:00', 'stored for this school year');
select is((select weeks from public.timetables), pg_temp.grid(), 'A reads back exactly what was saved');
select pg_temp.at('2027-01-12 09:00');
select is(pg_temp.save(pg_temp.grid('false'), 2), 'done', 'saved again');
select is(pg_temp.saved('a1'), '2026-2027 false 2027-01-12 09:00', 'it replaces the first');
select is(pg_temp.save(pg_temp.grid('null'), 3), 'done', '« À vérifier » everywhere is accepted');
select is((select weeks #> '{Q2,5,14:30}' from public.timetables), 'null'::jsonb, 'and kept');
select pg_temp.sign_in('b2');
select is((select count(*)::int from public.timetables), 0, 'B sees nothing of it');
select is(pg_temp.remove(8), 'done', 'B deletes theirs: there is none, no error');
select ok(pg_temp.saved('a1') <> 'nothing', 'A''s is still there');

-- Anything else than the grid is refused, and never repeated in the error.
select is((select string_agg(distinct pg_temp.call(format('select public.save_my_timetable(%s, gen_random_uuid())', g)), ',')
    from (values ('null'), ($$'null'$$), ($$'[]'$$), ($$'"Maths"'$$), ($$'{}'$$),
                 (quote_literal(pg_temp.grid() || '{"note": "Maths"}')),
                 (quote_literal(pg_temp.grid() - 'Q2')),
                 (quote_literal(jsonb_set(pg_temp.grid(), '{Q1,1,08:40}', '"Maths"'))),
                 (quote_literal(jsonb_set(pg_temp.grid(), '{Q1,1,Maths}', 'true'))),
                 (quote_literal(jsonb_set(pg_temp.grid(), '{Q1,6}', '{"08:40": true}'))),
                 (quote_literal(jsonb_set(pg_temp.grid(), '{Q2,3,10:05}', '{"salle": 12}')))) x (g)),
  'timetable_invalid', 'words, other keys, a missing week, a sixth day, nothing at all: timetable_invalid, with no detail');
select is(pg_temp.saved('b2'), 'nothing', 'and nothing is stored');
select is(pg_temp.call('select count(*) from private.timetable_requests'), 'permission denied for schema private [42501]', 'the taps'' ids can''t be read');

-- Each tap counts once (Codex #4 B2): a reply is lost, the student changes their
-- mind on another device, then the first tap is sent again.
select is(pg_temp.save(pg_temp.grid(), 101), 'done', 'B saves on the phone; the reply is lost');
select is(pg_temp.remove(102), 'done', 'B deletes it on a laptop');
select is(pg_temp.save(pg_temp.grid(), 101), 'done', 'the phone sends its save again: no error');
select is(pg_temp.saved('b2'), 'nothing', 'and the timetable stays deleted');
select is(pg_temp.save(pg_temp.grid('false'), 103), 'done', 'B saves another one, a new tap');
select is(pg_temp.remove(102), 'done', 'the old deletion is sent again');
select ok(pg_temp.saved('b2') like '2026-2027 false %', 'the new timetable stays');
select is(pg_temp.save(pg_temp.grid(), 101), 'done', 'the first save, once more');
select ok(pg_temp.saved('b2') like '2026-2027 false %', 'doesn''t replace it either');
select is(pg_temp.remove(103) || ', ' || pg_temp.save(pg_temp.grid(), 102), 'bad_request, bad_request', 'an id already used for the other action: a bug in the app, said so');
select ok(pg_temp.saved('b2') like '2026-2027 false %', 'and nothing is done');
select is((select string_agg(distinct pg_temp.call(q), ',') from (values (format('select public.save_my_timetable(%L, null)', pg_temp.grid())), ('select public.delete_my_timetable(null)')) x (q)),
  'request_id_required', 'no id at all: request_id_required');
select is(pg_temp.save('{"note": "Maths"}', 104), 'timetable_invalid', 'a refused tap');
select is(pg_temp.save(pg_temp.grid(), 104), 'done', 'doesn''t use up its id');
select pg_temp.sign_in('09');
select is(pg_temp.save(pg_temp.grid(), 101), 'done', 'the same id from someone else');
select ok(pg_temp.saved('09') like '2026-2027 true %', 'is their own tap: it counts');
reset role;
create function pg_temp.taps(k text) returns text language sql as $f$
  select coalesce(string_agg(ltrim(right(request_id::text, 12), '0') || ' ' || action, ', ' order by request_id), 'none')
    from private.timetable_requests where student_id = ('00000000-0000-4000-8000-0000000000' || k)::uuid
$f$;
select is(pg_temp.taps('b2'), '8 delete, 101 save, 102 delete, 103 save, 104 save', 'what is kept of B''s taps: an id and which button, nothing of the timetable');
set local role authenticated;
select pg_temp.sign_in('b2');
select pg_temp.at('2027-01-19 09:00');
select is(pg_temp.remove(105), 'done', 'exactly 7 days later, B deletes it');
reset role;
select ok(pg_temp.taps('b2') like '%101 save%', 'the ids of 7 days ago are still there');
set local role authenticated;
select pg_temp.at('2027-01-19 09:01');
select is(pg_temp.remove(106), 'done', 'a minute later, once more');
reset role;
select is(pg_temp.taps('b2') || ' / ' || (pg_temp.taps('09') like '101 save'), '105 delete, 106 delete / true', 'the older ids are gone, B''s only');
set local role authenticated;
-- One second apart: taps at the same instant would have no « newest ».
create function pg_temp.remove_after(seconds int, tap int) returns text language plpgsql as $f$
begin
  perform pg_temp.at((timestamp '2027-01-19 09:01' + seconds * interval '1 second')::text);
  return pg_temp.remove(tap);
end
$f$;
select is((select string_agg(distinct pg_temp.remove_after(n, 200 + n), ',') from generate_series(1, 60) n), 'done', '60 taps in a row are all accepted');
reset role;
select is((select array_agg(right(request_id::text, 12)::int order by request_id) from private.timetable_requests where student_id = '00000000-0000-4000-8000-0000000000b2'),
  array(select generate_series(211, 260)), 'but only the newest 50 ids are kept');
set local role authenticated;
select pg_temp.at('2027-01-12 09:00');

select pg_temp.sign_in('d4');
select is(pg_temp.save(pg_temp.grid(), 4), 'done', 'a student with no class yet can save one');

-- The school year: this one, the coming one from 14 days before it starts, none
-- in between.
select pg_temp.sign_in('a1');
select pg_temp.at('2027-07-01 10:00');
select is(pg_temp.save(pg_temp.grid(), 5), 'no_school_year', 'after the last day of school: no_school_year');
select ok(pg_temp.saved('a1') like '2026-2027 %09:00', 'the one already there is left alone');
reset role;
-- (A year that isn't a real one: see « last_year » above.)
insert into private.school_years (name, first_day, last_day, toussaint_end) values ('2098-2099', '2098-09-15', '2099-06-25', '2098-11-02');
set local role authenticated;
select pg_temp.at('2098-08-31 23:59');
select is(pg_temp.save(pg_temp.grid(), 6), 'no_school_year', 'in the summer: not yet, it would be last year''s timetable');
select pg_temp.at('2098-09-01 00:00');
select is(pg_temp.save(pg_temp.grid(), 7), 'done', '14 days before the first day: accepted');
select is(pg_temp.saved('a1'), '2098-2099 true 2098-09-01 00:00', 'last year''s row becomes the new year''s, date included');
select is(pg_temp.remove(9), 'done', 'A deletes it');
select is(pg_temp.saved('a1'), 'nothing', 'gone');
select ok(pg_temp.saved('d4') <> 'nothing', 'and only theirs');
select is(pg_temp.remove(10), 'done', 'twice: no error');
reset role;

-- Someone who is no longer let in can still delete their own.
insert into public.timetables (student_id, school_year, weeks) values ('00000000-0000-4000-8000-0000000000ee', '2026-2027', pg_temp.grid());
set local role authenticated;
select pg_temp.sign_in('ee');
select is(pg_temp.remove(11), 'done', 'an account no longer on the domain deletes its timetable');
select is(pg_temp.saved('ee'), 'nothing', 'gone too');
reset role;

select * from finish();
rollback;
