-- Each action puts its e-mail in the outbox, once, and an action that changes
-- nothing puts none (M4, Codex checkpoints #5 and #4; docs/jobs-and-emails.md
-- « Step 2 », docs/emails.md). The timed job's own e-mails: 47_tick. Two people at
-- the same moment: 41_booking_races and 48_tick_races.
--
-- Every action is called as the browser will: signed in, through the public
-- functions. The clock is replaced as in 47_tick (setting test.now, Beirut time),
-- inside this rolled-back transaction only.
--
-- Fake data only (rule 6). "Today" is Mon 2027-01-11 10:00, cutoff 13:35, unless a
-- test says otherwise: Wednesday 13 closes today at 13:35. Each part starts from an
-- empty calendar.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(122);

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

-- --- Helpers (this session only) ---------------------------------------------------------------

create function pg_temp.at(t text) returns text language sql as $f$ select set_config('test.now', t, true) $f$;
-- Runs a call as account k; the booking's status, « done », or the refusal.
create function pg_temp.as_user(k text, query text) returns text language plpgsql as $f$
declare
  r text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-8000-0000000000' || k, 'role', 'authenticated')::text, true);
  begin
    set local role authenticated;
    execute query into r;
    reset role;
  exception when others then
    reset role;
    return sqlerrm;
  end;
  return case when r ~ '^\{' then concat_ws(' ', r::jsonb ->> 'status', r::jsonb ->> 'long_status') else 'done' end;
end
$f$;
create function pg_temp.slot(d date, t time) returns uuid language sql as $f$
  select s.id from public.slots s where s.date = d and s.start_time = t
$f$;
-- Student k books. `tap`: the app's id for that tap (the same one = sent again).
create function pg_temp.book(k text, d date, t time, long text default null, tap uuid default gen_random_uuid()) returns text language sql as $f$
  select pg_temp.as_user(k, format('select public.book_slot(%L, ''autre'', ''Mot secret'', %L, null, %L)::text', pg_temp.slot(d, t), long, tap))
$f$;
-- Student k's last booking.
create function pg_temp.id(k text) returns uuid language sql as $f$
  select b.id from public.bookings b where b.student_id = ('00000000-0000-4000-8000-0000000000' || k)::uuid order by b.created_at desc, b.date desc limit 1
$f$;
create function pg_temp.cancel(k text, reason text default null) returns text language sql as $f$
  select pg_temp.as_user(k, format('select public.cancel_my_booking(%L, %L)::text', pg_temp.id(k), reason))
$f$;
create function pg_temp.answer(k text, a text) returns text language sql as $f$
  select pg_temp.as_user('e5', format('select public.answer_request(%L, %L)::text', pg_temp.id(k), a))
$f$;
create function pg_temp.she_cancels(k text) returns text language sql as $f$
  select pg_temp.as_user('e5', format('select public.cancel_booking(%L, false)::text', pg_temp.id(k)))
$f$;
create function pg_temp.cancel_day(d date, click uuid default gen_random_uuid()) returns text language sql as $f$
  select pg_temp.as_user('e5', format('select public.cancel_day(%L, %L)::text', d, click))
$f$;
create function pg_temp.meeting(d date, t time) returns text language sql as $f$
  select pg_temp.as_user('e5', format('select public.add_in_person_booking(%L, %L, ''Élève Test 9'', null, gen_random_uuid())::text', d, t))
$f$;
create function pg_temp.approval(is_on boolean) returns text language sql as $f$
  select pg_temp.as_user('e5', format('select public.update_settings(gen_random_uuid(), p_approval_mode => %L)::text', is_on))
$f$;
-- The school closes n days from d, as from the SQL editor: look, then run the line.
create function pg_temp.close(d date, n int default 1) returns text language plpgsql as $f$
declare
  line text;
  r text;
begin
  select substring(l from 'To close, run: select (.*);$') into line from private.preview_closure(d, n) l where l like 'To close%';
  execute 'select string_agg(substring(l from ''cancelled: [0-9]+''), '', '') from ' || line || ' l' into r;
  return r;
end
$f$;
create function pg_temp.reopen() returns text language sql as $f$
  select string_agg(l, '') from private.reopen_closure((select max(closure) from private.closures)) l
$f$;
-- What waits: « 10 request_sent » = that kind, about student 10; « closure_notice
-- Wed 13 » = a line to her about that day.
create function pg_temp.outbox() returns text language sql as $f$
  select coalesce(string_agg(x, ', ' order by x collate "C"), 'empty')
    from (select case when o.day is not null then o.kind || ' ' || to_char(o.day, 'Dy DD')
                      else coalesce(right(b.student_id::text, 2), 'IN PERSON') || ' ' || o.kind end
                 || case when o.state <> 'queued' then ' ' || o.state else '' end
            from private.outbox o left join public.bookings b on b.id = o.booking_id) y (x)
$f$;
-- A sender takes everything that waits; or has sent it all.
create function pg_temp.sender(new_state text) returns void language sql as $f$
  update private.outbox set state = new_state, attempts = 1,
         claimed_until = case when new_state = 'claimed' then private.now_moment() + interval '5 minutes' end
$f$;
-- Between two parts: an empty calendar with open times, and her usual settings.
create function pg_temp.reset() returns void language sql as $f$
  delete from public.bookings;
  delete from public.slots;
  delete from private.outbox;
  delete from private.days_closed;
  delete from private.lists_sent;
  delete from private.closures;
  delete from private.days_off where source = 'closure' or label = 'Fête test';
  update public.settings set approval_mode = true, cutoff_time = '13:35';
  insert into public.slots (date, start_time, end_time, kind)
  select d::date, t, t + interval '25 minutes', 'open'
    from generate_series(date '2027-01-13', date '2027-01-15', interval '1 day') d, unnest(array['08:40', '10:05', '10:30', '11:00', '13:35', '14:00']::time[]) t;
  select set_config('test.now', '2027-01-11 10:00', true);
$f$;

-- --- Fake people --------------------------------------------------------------------------------
-- e5: her linked account; 10-19: students in Terminale.
set local session_replication_role = replica;
insert into auth.users (id, email)
select ('00000000-0000-4000-8000-0000000000' || k)::uuid, 'compte.' || k || '@example.test'
  from (select 'e5' union all select n::text from generate_series(10, 19) n) x (k);
set local session_replication_role = origin;
insert into public.profiles (id, email, full_name)
values ('00000000-0000-4000-8000-0000000000e5', 'compte.e5@example.test', 'Conseillère Test');
insert into public.profiles (id, email, full_name, class_name, level, class_year)
select ('00000000-0000-4000-8000-0000000000' || n)::uuid, 'compte.' || n || '@example.test', 'Élève Test ' || n,
       'Terminale B', 'terminale', '2026-2027'
  from generate_series(10, 19) n;
insert into private.counselors (email) values ('compte.e5@example.test');
insert into private.config (allowed_domain, counselor_notify_email) values ('example.test', 'compte.e5@example.test');
update private.counselors set user_id = '00000000-0000-4000-8000-0000000000e5' where email = 'compte.e5@example.test';

-- --- A student books --------------------------------------------------------------------------------

select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40', null, 'e4900000-0000-4000-8000-000000000001') || ' / ' || pg_temp.outbox(), 'pending / 10 request_sent', 'approval mode on: « demande envoyée »');
create temporary table first_row as select * from private.outbox;
select is(pg_temp.book('10', '2027-01-13', '08:40', null, 'e4900000-0000-4000-8000-000000000001') || ' / ' || pg_temp.outbox(), 'pending / 10 request_sent', 'the same tap sent again: nothing more');
select is(pg_temp.book('10', '2027-01-13', '08:40') || ' / ' || pg_temp.outbox(), 'pending / 10 request_sent', 'a second tap on the same time: nothing more');
select is(pg_temp.book('10', '2027-01-14', '08:40') || ' / ' || pg_temp.outbox(), 'one_booking_limit / 10 request_sent', 'a refusal: nothing');
select is(pg_temp.book('11', '2027-01-13', '08:40') || ' / ' || pg_temp.outbox(), 'slot_not_available / 10 request_sent', 'nor for another student who came too late');
select results_eq('select * from private.outbox', 'select * from first_row', 'the row itself wasn''t touched');
select is((select concat_ws(' ', to_char(created_at at time zone 'Asia/Beirut', 'DD HH24:MI'), next_try_at = created_at, attempts, day is null) from private.outbox), '11 10:00 t 0 t', 'it may leave at once');
select is(pg_temp.approval(false), 'done', 'setup: approval mode off');
select is(pg_temp.book('11', '2027-01-13', '10:05', 'dossier') || ' / ' || pg_temp.outbox(), 'confirmed requested / 10 request_sent, 11 booking_confirmed', 'approval mode off: « confirmé », even with a longer time still asked');
select is(pg_temp.book('12', '2027-01-13', '10:30') || ' / ' || pg_temp.outbox(), 'confirmed / 10 request_sent, 11 booking_confirmed, 12 booking_confirmed',
  'the longer time taken by another student: no e-mail about it');
select is((select b.long_status from public.bookings b where b.id = pg_temp.id('11')), 'dropped', 'it is dropped all the same');

-- --- She answers ----------------------------------------------------------------------------------------

select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40') || pg_temp.book('11', '2027-01-13', '10:05', 'dossier') || pg_temp.book('12', '2027-01-13', '13:35', 'dossier') || pg_temp.book('13', '2027-01-14', '10:05', 'dossier'),
  'pendingpending requestedpending requestedpending requested', 'setup: four requests');
select is(pg_temp.answer('10', 'accept') || ' / ' || pg_temp.answer('11', 'accept') || ' / ' || pg_temp.answer('12', 'accept_long') || ' / ' || pg_temp.answer('13', 'refuse'),
  'confirmed / confirmed dropped / confirmed granted / refused dropped', 'accepted, accepted at 25 minutes, at 50, refused');
select is(pg_temp.outbox(), '10 request_accepted, 11 request_accepted, 12 request_accepted, 13 request_refused',
  'one answer each, and « demande envoyée », which hadn''t left, is taken back');
create temporary table answered as select * from private.outbox;
select is(pg_temp.answer('10', 'accept') || ' / ' || pg_temp.answer('11', 'accept') || ' / ' || pg_temp.answer('12', 'accept_long') || ' / ' || pg_temp.answer('13', 'refuse'),
  'confirmed / confirmed dropped / confirmed granted / refused dropped', 'the same answers sent again');
select is(pg_temp.answer('10', 'refuse') || ' / ' || pg_temp.answer('12', 'accept') || ' / ' || pg_temp.answer('13', 'accept'), 'already_answered / already_answered / already_answered', 'and others, refused');
select set_eq('select * from private.outbox', 'select * from answered', 'nothing more is queued, nothing is taken back');

-- An appointment already confirmed (approval mode off).
select pg_temp.reset();
select is(pg_temp.approval(false) || ' ' || pg_temp.book('10', '2027-01-13', '10:05', 'dossier') || ' ' || pg_temp.book('11', '2027-01-13', '13:35', 'dossier') || ' ' || pg_temp.book('12', '2027-01-14', '10:05', 'dossier'),
  'done confirmed requested confirmed requested confirmed requested', 'setup: three appointments, 50 minutes asked');
select pg_temp.sender('sent');
select is(pg_temp.answer('10', 'accept_long') || ' / ' || pg_temp.answer('11', 'refuse') || ' / ' || pg_temp.answer('12', 'accept'),
  'confirmed granted / confirmed dropped / confirmed dropped', 'she gives 50 minutes to one, declines the extra time of the others');
select is(pg_temp.outbox(), '10 booking_confirmed sent, 10 booking_extended, 11 booking_confirmed sent, 12 booking_confirmed sent',
  '« passe à 50 minutes », and nothing when only the extra time is declined');
select is(pg_temp.answer('10', 'accept_long') || ' / ' || pg_temp.outbox(), 'confirmed granted / 10 booking_confirmed sent, 10 booking_extended, 11 booking_confirmed sent, 12 booking_confirmed sent', 'sent again: nothing more');
select is(pg_temp.book('13', '2027-01-15', '10:05', 'dossier') || ' / ' || pg_temp.answer('13', 'accept_long'), 'confirmed requested / confirmed granted', 'setup: given before the confirmation has left');
select is((select string_agg(kind, ', ') from private.outbox where booking_id = pg_temp.id('13')), 'booking_extended', 'one e-mail only, the last news');

-- --- She cancels one appointment ----------------------------------------------------------------------------

select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40') || pg_temp.book('11', '2027-01-13', '10:05') || pg_temp.answer('11', 'accept') || pg_temp.meeting('2027-01-13', '11:00'), 'pendingpendingconfirmedconfirmed', 'setup: a request, an appointment, a meeting given in person');
select is(pg_temp.she_cancels('10') || ' / ' || pg_temp.she_cancels('11') || ' / ' || pg_temp.outbox(), 'cancelled / cancelled / 10 booking_cancelled, 11 booking_cancelled',
  '« annulé » for each, and nothing else is left for them');
select is(pg_temp.as_user('e5', format('select public.cancel_booking(%L, true)::text', (select id from public.bookings where source = 'in_person'))) || ' / ' || pg_temp.outbox(),
  'cancelled / 10 booking_cancelled, 11 booking_cancelled', 'the meeting given in person: none, the app has no address');
update private.outbox set attempts = 2;  -- tried twice already: a row put back in its place would lose that
create temporary table cancelled_rows as select * from private.outbox;
select is(pg_temp.she_cancels('10') || ' / ' || pg_temp.cancel('11') || ' / ' || pg_temp.outbox(), 'cancelled / cancelled / 10 booking_cancelled, 11 booking_cancelled',
  'cancelled again, by her or by the student from an old screen: « annulé » still waits, once');
select set_eq('select * from private.outbox', 'select * from cancelled_rows', 'the very same rows, not new ones');
-- After the cutoff: a request the job accepted, its confirmation gone or not.
select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40') || pg_temp.book('11', '2027-01-13', '10:05'), 'pendingpending', 'setup: two requests');
select pg_temp.at('2027-01-11 13:36');
select private.tick();
delete from private.outbox where kind = 'final_list';
select is(pg_temp.outbox(), '10 booking_confirmed, 11 booking_confirmed', 'accepted by the cutoff: « demande envoyée » is taken back');
update private.outbox set state = 'sent' where booking_id = pg_temp.id('10');
update private.outbox set state = 'claimed', claimed_until = private.now_moment() where booking_id = pg_temp.id('11');
select is(pg_temp.she_cancels('10') || pg_temp.she_cancels('11') || ' / ' || pg_temp.outbox(),
  'cancelledcancelled / 10 booking_cancelled, 10 booking_confirmed sent, 11 booking_cancelled, 11 booking_confirmed claimed',
  'an e-mail gone, or that a sender is on, is left alone, and « annulé » follows it');

-- --- A student cancels -------------------------------------------------------------------------------------------

select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40') || pg_temp.book('11', '2027-01-13', '10:05') || pg_temp.book('12', '2027-01-13', '11:00') || pg_temp.answer('12', 'accept'), 'pendingpendingpendingconfirmed', 'setup: two requests, an appointment');
select is(pg_temp.cancel('10', 'malade') || ' / ' || pg_temp.outbox(), 'cancelled / 11 request_sent, 12 request_accepted', 'in time: no e-mail to anyone, and « demande envoyée » is taken back');
select pg_temp.at('2027-01-11 13:34:59');
select is(pg_temp.cancel('12') || ' / ' || pg_temp.outbox(), 'cancelled / 11 request_sent', 'a second before the cutoff: still in time');
select pg_temp.at('2027-01-11 13:35');
select is(pg_temp.cancel('11') || ' / ' || pg_temp.outbox(), 'reason_required / 11 request_sent', 'at the cutoff, without a reason: refused, nothing changes');
select is(pg_temp.cancel('11', 'malade') || ' / ' || pg_temp.outbox(), 'cancelled / 11 late_cancellation', 'with one: she is told, and the student gets nothing');
update private.outbox set attempts = 2;
create temporary table late_rows as select * from private.outbox;
select is(pg_temp.cancel('11', 'cours') || ' / ' || pg_temp.she_cancels('11') || ' / ' || pg_temp.outbox(), 'cancelled / cancelled / 11 late_cancellation', 'sent again, or cancelled by her too: she is told once');
select set_eq('select * from private.outbox', 'select * from late_rows', 'by the very same row');
select is((select late_reason from public.bookings where id = pg_temp.id('11')), 'malade', 'with the first reason');
-- The student cancels a confirmation that waits; a 50-minute appointment.
select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '10:05', 'dossier') || pg_temp.answer('10', 'accept_long') || pg_temp.book('11', '2027-01-13', '08:40'), 'pending requestedconfirmed grantedpending', 'setup: 50 minutes, and a request');
select pg_temp.at('2027-01-13 08:39');
select private.settle_day('2027-01-13', '2027-01-11 13:35+02', private.now_moment());
select is(pg_temp.outbox(), '10 request_accepted, 11 booking_confirmed', 'setup: accepted by the cutoff');
select is(pg_temp.cancel('11', 'autre') || pg_temp.cancel('10', 'autre') || ' / ' || pg_temp.outbox(), 'cancelledcancelled granted / 10 late_cancellation, 11 late_cancellation',
  'a minute before the session: she is told, once for 50 minutes');
select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40'), 'pending', 'setup: a request');
select pg_temp.at('2027-01-13 08:40');
select is(pg_temp.cancel('10', 'malade') || ' / ' || pg_temp.she_cancels('10') || ' / ' || pg_temp.outbox(), 'session_started / session_started / 10 request_sent', 'once the session has started, nobody cancels it: nothing changes');
select private.settle_day('2027-01-13', '2027-01-11 13:35+02', private.now_moment());
select is(pg_temp.outbox(), 'empty', 'settled that late: no confirmation, and « demande envoyée » won''t leave either');

-- --- She cancels her whole day ----------------------------------------------------------------------------------------

select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40') || pg_temp.book('11', '2027-01-13', '10:05') || pg_temp.book('12', '2027-01-13', '11:00') || pg_temp.book('13', '2027-01-14', '08:40') || pg_temp.meeting('2027-01-13', '14:00')
          || pg_temp.answer('11', 'accept') || pg_temp.cancel('12'), 'pendingpendingpendingpendingconfirmedconfirmedcancelled', 'setup: a request, an appointment, one the student cancelled, a meeting in person, and another day');
select is(pg_temp.cancel_day('2027-01-13', 'c4900000-0000-4000-8000-000000000001') || ' / ' || pg_temp.outbox(), 'done / 10 day_cancelled, 11 day_cancelled, 13 request_sent',
  'one « annulé » for each appointment she cancels; none for the meeting, nor to herself');
update private.outbox set attempts = 2;
create temporary table day_rows as select * from private.outbox;
select is(pg_temp.cancel_day('2027-01-13', 'c4900000-0000-4000-8000-000000000001') || pg_temp.cancel_day('2027-01-13') || ' / ' || pg_temp.outbox(), 'donedone / 10 day_cancelled, 11 day_cancelled, 13 request_sent',
  'the same click again, or a new one on the empty day: nothing more');
select set_eq('select * from private.outbox', 'select * from day_rows', 'the very same rows');

-- --- The school closes ----------------------------------------------------------------------------------------------------

select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40') || pg_temp.book('11', '2027-01-15', '10:05') || pg_temp.meeting('2027-01-15', '14:00'), 'pendingpendingconfirmed', 'setup: Wednesday has a request; Friday has one and a meeting in person');
select is(pg_temp.close('2027-01-13', 3), 'cancelled: 1, cancelled: 0, cancelled: 2', 'three days closed, Thursday empty');
select is(pg_temp.outbox(), '10 closure_cancelled, 11 closure_cancelled, closure_notice Fri 15, closure_notice Wed 13',
  '« annulé » by the school to each student; a line to her for the days that lost something, none for Thursday');
-- What the sender will count (the rule written in the migration).
create function pg_temp.lost(d date) returns text language sql as $f$
  select count(b.student_id) || ' online, ' || count(*) filter (where b.student_id is null) || ' in person'
    from private.outbox o join public.bookings b on b.date = o.day and b.cancelled_by = 'school' and b.updated_at >= o.created_at
   where o.kind = 'closure_notice' and o.day = d
$f$;
select is(pg_temp.lost('2027-01-13') || ' / ' || pg_temp.lost('2027-01-15'), '1 online, 0 in person / 1 online, 1 in person', 'and what each day lost can be counted');
-- Only a meeting in person: nobody else can tell that student.
select pg_temp.reset();
select is(pg_temp.meeting('2027-01-13', '14:00') || ' / ' || pg_temp.close('2027-01-13') || ' / ' || pg_temp.outbox(), 'confirmed / cancelled: 1 / closure_notice Wed 13', 'only a meeting in person is lost: a line to her, no e-mail to a student');
-- A closure that cancels nothing, after her list has gone (Nadim, 2026-12-08: none).
select pg_temp.reset();
select pg_temp.at('2027-01-11 13:41');
select private.tick();
select ok(exists (select 1 from private.lists_sent where day = '2027-01-13'), 'setup: Wednesday''s list has gone');
delete from private.outbox;
select is(pg_temp.close('2027-01-13') || ' / ' || pg_temp.outbox(), 'cancelled: 0 / empty', 'a closure that cancels nothing: nothing, even after her list');
-- Today, a session already under way.
select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40') || pg_temp.book('11', '2027-01-13', '11:00'), 'pendingpending', 'setup: two requests');
select pg_temp.at('2027-01-13 08:50');
select is(pg_temp.close('2027-01-13') || ' / ' || pg_temp.outbox(), 'cancelled: 1 / 11 closure_cancelled, closure_notice Wed 13', 'closed at 08:50: nothing to the student whose session has started');

-- Closed, called off, booked and closed again.
select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40') || ' / ' || pg_temp.close('2027-01-13'), 'pending / cancelled: 1', 'setup: a closure');
select pg_temp.at('2027-01-11 10:01');
select is(pg_temp.reopen() || ' / ' || pg_temp.outbox(), 'Wednesday 2027-01-13: a school day again / 10 closure_cancelled, closure_notice Wed 13',
  'called off at once: the appointment stays cancelled, so both e-mails stay');
insert into public.slots (date, start_time, end_time, kind) values ('2027-01-13', '08:40', '09:05', 'open'), ('2027-01-13', '11:00', '11:25', 'open');
select is(pg_temp.book('11', '2027-01-13', '08:40') || ' / ' || pg_temp.close('2027-01-13') || ' / ' || pg_temp.outbox(), 'pending / cancelled: 1 / 10 closure_cancelled, 11 closure_cancelled, closure_notice Wed 13',
  'closed again while her line still waits: one line');
select is(pg_temp.lost('2027-01-13'), '2 online, 0 in person', 'about both closures');
create function pg_temp.again(k text, minute int, new_state text) returns text language plpgsql as $f$
declare
  old_id uuid := (select id from private.outbox where kind = 'closure_notice');
  answer text;
begin
  perform pg_temp.sender(new_state);
  perform pg_temp.at('2027-01-11 10:' || minute);
  perform pg_temp.reopen();
  insert into public.slots (date, start_time, end_time, kind) values ('2027-01-13', '08:40', '09:05', 'open');
  answer := pg_temp.book(k, '2027-01-13', '08:40') || ' / ' || pg_temp.close('2027-01-13');
  -- (A statement of its own: it must see what the closure has just written.)
  return (select concat_ws(' ', answer || ' /', state, attempts, claimed_until is null, id <> old_id, to_char(next_try_at at time zone 'Asia/Beirut', 'HH24:MI'))
            from private.outbox where kind = 'closure_notice')
         || ' / ' || pg_temp.lost('2027-01-13');
end
$f$;
select is(pg_temp.again('12', 10, 'sent'), 'pending / cancelled: 1 / queued 0 t t 10:10 / 1 online, 0 in person', 'closed again once her line has left: a new one, about the new closure only');
select is(pg_temp.again('13', 20, 'claimed'), 'pending / cancelled: 1 / queued 0 t t 10:20 / 2 online, 0 in person', 'while a sender is on it: a new one about both, in case the first never leaves');
select is(pg_temp.again('14', 30, 'failed'), 'pending / cancelled: 1 / queued 0 t t 10:30 / 3 online, 0 in person', 'once it was given up: a new one, about everything she hasn''t been told');

-- Her line has failed four times and waits for its last try: the new closure must
-- not inherit that (a meeting in person: only she can tell that student).
update private.outbox set state = 'queued', attempts = 4, next_try_at = private.now_moment() + interval '3 hours' where kind = 'closure_notice';
create temporary table tired as select id, created_at from private.outbox where kind = 'closure_notice';
select pg_temp.at('2027-01-11 10:40');
select is(pg_temp.reopen(), 'Wednesday 2027-01-13: a school day again', 'setup: called off once more');
insert into public.slots (date, start_time, end_time, kind) values ('2027-01-13', '14:00', '14:25', 'open');
select is(pg_temp.meeting('2027-01-13', '14:00') || ' / ' || pg_temp.close('2027-01-13'), 'confirmed / cancelled: 1', 'setup: a meeting in person, closed again');
select is((select concat_ws(' ', o.state, o.attempts, o.id <> t.id, o.created_at = t.created_at, to_char(o.next_try_at at time zone 'Asia/Beirut', 'HH24:MI'))
             from private.outbox o, tired t where o.kind = 'closure_notice') || ' / ' || pg_temp.lost('2027-01-13'),
  'queued 0 t t 10:40 / 3 online, 1 in person', 'after failed tries: all its tries again, at once, still about both closures');

-- --- The same time booked again --------------------------------------------------------------------------------------------
-- The new e-mail replaces the « annulé » or the refusal that hasn't left: read last,
-- it would seem to cancel the new appointment.

select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '10:05') || pg_temp.she_cancels('10'), 'pendingcancelled', 'setup: cancelled by her');
select pg_temp.at('2027-01-11 10:01');
select is(pg_temp.book('10', '2027-01-13', '10:05') || ' / ' || pg_temp.outbox(),
  'pending / 10 request_sent', 'the same time asked again: « annulé » is taken back');
select pg_temp.at('2027-01-11 10:02');
select is(pg_temp.answer('10', 'refuse') || pg_temp.book('10', '2027-01-13', '10:05') || ' / ' || pg_temp.outbox(),
  'refusedpending / 10 request_sent', 'refused, asked again: so is the refusal');
select pg_temp.at('2027-01-11 10:03');
select is(pg_temp.approval(false) || pg_temp.she_cancels('10') || pg_temp.book('10', '2027-01-13', '10:05') || ' / ' || pg_temp.outbox(),
  'donecancelledconfirmed / 10 booking_confirmed', 'approval mode off: only « confirmé »');
select pg_temp.at('2027-01-11 10:04');
select is(pg_temp.she_cancels('10') || pg_temp.book('11', '2027-01-13', '10:05') || ' / ' || pg_temp.outbox(),
  'cancelledconfirmed / 10 booking_cancelled, 11 booking_confirmed', 'the time booked by another student: « annulé » stays');
select pg_temp.at('2027-01-11 10:05');
select is(pg_temp.book('10', '2027-01-14', '10:05') || ' / ' || pg_temp.outbox(),
  'confirmed / 10 booking_cancelled, 10 booking_confirmed, 11 booking_confirmed', 'the same hour of another day: both leave');
select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '10:05') || pg_temp.she_cancels('10') || pg_temp.book('10', '2027-01-13', '11:00') || ' / ' || pg_temp.outbox(),
  'pendingcancelledpending / 10 booking_cancelled, 10 request_sent', 'another time of the same day: both leave');
select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '10:05') || pg_temp.she_cancels('10'), 'pendingcancelled', 'setup: cancelled by her');
select pg_temp.sender('claimed');
select is(pg_temp.book('10', '2027-01-13', '10:05') || ' / ' || pg_temp.outbox(), 'pending / 10 booking_cancelled claimed, 10 request_sent', 'a sender is already on « annulé »: left alone');

select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '10:05', 'dossier') || pg_temp.answer('10', 'accept_long') || pg_temp.she_cancels('10') || pg_temp.book('10', '2027-01-13', '10:05') || ' / ' || pg_temp.outbox(),
  'pending requestedconfirmed grantedcancelled grantedpending / 10 request_sent', 'the same start, 25 minutes instead of 50: the same rule');

-- --- An account deleted before its « annulé » has left ------------------------------------------------------------------------
-- Its e-mails go with it, so the deletion waits for them.

create function pg_temp.remove(k text) returns text language plpgsql as $f$
begin
  perform private.delete_account('compte.' || k || '@example.test');
  return 'deleted';
exception when others then
  return sqlerrm;
end
$f$;
select pg_temp.reset();
select is(pg_temp.book('18', '2027-01-13', '08:40') || pg_temp.book('19', '2027-01-13', '10:05') || pg_temp.book('17', '2027-01-13', '11:00') || pg_temp.book('16', '2027-01-14', '11:00') || pg_temp.book('15', '2027-01-14', '10:05') || pg_temp.remove('18'),
  'pendingpendingpendingpendingpendinghas_appointment', 'setup: five requests; an account that holds one can''t be deleted');
select is(pg_temp.answer('16', 'refuse') || ' / ' || pg_temp.remove('16'), 'refused / email_waiting', 'a refusal waits: the account stays');
select is(pg_temp.cancel('17') || ' / ' || pg_temp.remove('17'), 'cancelled / deleted', 'cancelled in time by the student: nobody to tell, it can go');
select pg_temp.at('2027-01-11 13:36');
select is(pg_temp.cancel('18', 'malade') || ' / ' || pg_temp.remove('18') || ' / ' || pg_temp.outbox(), 'cancelled / email_waiting / 15 request_sent, 16 request_refused, 18 late_cancellation, 19 request_sent',
  'cancelled late: the account stays until she is told');
select is(pg_temp.she_cancels('19') || ' / ' || pg_temp.remove('19'), 'cancelled / email_waiting', 'cancelled by her: until the student is told');
select throws_ok($$ delete from auth.users where id = '00000000-0000-4000-8000-000000000018' $$, 'P0001', 'email_waiting', 'nor directly (the dashboard''s button)');
select pg_temp.sender('claimed');
select is(pg_temp.remove('18'), 'email_waiting', 'a sender is on it: not yet');
select pg_temp.sender('sent');
select is(pg_temp.remove('18'), 'deleted', 'gone: it can be deleted');
select pg_temp.sender('failed');
select is(pg_temp.remove('19'), 'email_waiting', 'failed five times: nobody was told, so it still holds the account');
select is(pg_temp.she_cancels('15') || pg_temp.remove('15'), 'cancelledemail_waiting', 'setup: one that never leaves');
select pg_temp.at('2027-01-14 10:06');
select is(pg_temp.remove('15'), 'deleted', 'once the session''s time has passed, no e-mail would leave: nothing to wait for');
-- Cancelled with the whole day, by her then by the school.
select pg_temp.reset();
select is(pg_temp.book('12', '2027-01-13', '10:05') || ' ' || pg_temp.cancel_day('2027-01-13') || ' ' || pg_temp.remove('12'), 'pending done email_waiting', 'she cancels her day: until the student is told');
select is(pg_temp.book('14', '2027-01-14', '10:05') || ' ' || (pg_temp.close('2027-01-14') is not null) || ' ' || pg_temp.remove('14') || ' / ' || pg_temp.outbox(),
  'pending true email_waiting / 12 day_cancelled, 14 closure_cancelled, closure_notice Thu 14', 'the school closes: the same');

-- A deletion that can't wait: only the e-mails named by hand are given up.
create function pg_temp.remove_told(k text, told uuid[]) returns text language plpgsql as $f$
begin
  perform private.delete_account('compte.' || k || '@example.test', told);
  return 'deleted';
exception when others then
  return sqlerrm;
end
$f$;
create function pg_temp.holding(k text) returns text language sql as $f$
  select coalesce(string_agg(concat_ws(' ', e.tell, e.about, to_char(e.session, 'DD HH24:MI')), ', ' order by e.session, e.tell), 'none')
    from private.account_emails('compte.' || k || '@example.test') e
$f$;
create function pg_temp.waiting(k text, for_whom text) returns uuid[] language sql as $f$
  select array_agg(e.id) from private.account_emails('compte.' || k || '@example.test') e where e.tell like for_whom
$f$;
select pg_temp.reset();
select is(pg_temp.book('13', '2027-01-14', '10:05') || pg_temp.answer('13', 'refuse') || pg_temp.book('14', '2027-01-14', '11:00') || pg_temp.answer('14', 'refuse'), 'pendingrefusedpendingrefused', 'setup: a refusal for each of two students');
select pg_temp.at('2027-01-11 10:01');
select is(pg_temp.book('13', '2027-01-13', '08:40'), 'pending', 'setup: one of them asks for another day');
create temporary table first_list as select pg_temp.waiting('13', '%') as ids;
select is(pg_temp.holding('13') || ' / ' || pg_temp.remove_told('13', (select ids from first_list)) || ' / ' || pg_temp.outbox(),
  'the student request_refused 14 10:05 / has_appointment / 13 request_refused, 13 request_sent, 14 request_refused', 'an appointment to come still refuses it, and nothing was given up');
select pg_temp.at('2027-01-11 13:36');
select is(pg_temp.cancel('13', 'malade') || ' / ' || pg_temp.holding('13'), 'cancelled / the counselor late_cancellation 13 08:40, the student request_refused 14 10:05', 'two e-mails wait, for two people: both are listed');
select is(pg_temp.remove_told('13', (select ids from first_list)) || ' / ' || pg_temp.outbox(), 'email_waiting / 13 late_cancellation, 13 request_refused, 14 request_refused',
  'with the list read before the late cancellation: refused, hers still waits, and nothing was given up');
select is(pg_temp.remove_told('13', null) || ' ' || pg_temp.remove_told('13', '{}'), 'email_waiting email_waiting', 'nobody was told: refused');
select is(pg_temp.remove_told('16', pg_temp.waiting('13', '%')) || ' / ' || pg_temp.outbox(), 'deleted / 13 late_cancellation, 13 request_refused, 14 request_refused', 'another account''s e-mails can''t be given up this way');
select is(pg_temp.remove_told('13', pg_temp.waiting('13', '%')) || ' / ' || pg_temp.outbox(), 'deleted / 14 request_refused', 'everyone told: deleted, and nobody else''s e-mail with it');
-- A confirmation a sender was on, then cancelled in time: nothing is left to say.
select pg_temp.reset();
select is(pg_temp.book('12', '2027-01-14', '10:05') || pg_temp.answer('12', 'accept'), 'pendingconfirmed', 'setup: an appointment');
select pg_temp.sender('claimed');
select is(pg_temp.cancel('12') || ' / ' || pg_temp.outbox() || ' / ' || pg_temp.holding('12') || ' / ' || pg_temp.remove('12'), 'cancelled / 12 request_accepted claimed / none / deleted',
  'its « confirmé » doesn''t hold the account');

-- --- What a student reads again of an appointment that is over (rule 2) -----------------------------------------------------------
-- As my_bookings: no topic, no word of theirs, no reason, by any way in.

create function pg_temp.reads(k text, query text) returns text language plpgsql as $f$
declare
  r text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-4000-8000-0000000000' || k, 'role', 'authenticated')::text, true);
  set local role authenticated;
  execute query into r;
  reset role;
  return (select string_agg(j.key || '=' || j.value, ', ' order by j.key) from jsonb_each_text(r::jsonb) j
           -- Everything but the time and the state, so a field added later shows up here.
           where j.key not in ('id', 'auto_accepted', 'date', 'start_time', 'end_time', 'long_status', 'cancelled_by') and j.value is not null);
end
$f$;
select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40', null, 'e4900000-0000-4000-8000-000000000003'), 'pending', 'setup: a request');
create temporary table reread as
  select format('select public.cancel_my_booking(%L, ''malade'')::text', pg_temp.id('10')) as cancel_again,
         format('select public.book_slot(%L, ''autre'', ''Mot secret'', null, null, ''e4900000-0000-4000-8000-000000000003'')::text', pg_temp.slot('2027-01-13', '08:40')) as tap_again;
select is(pg_temp.reads('10', (select tap_again from reread)), 'status=pending, topic=autre, topic_other=Mot secret', 'while it is to come, the tap sent again still says what it is about');
select pg_temp.at('2027-01-11 13:36');
select is(pg_temp.reads('10', (select cancel_again from reread)), 'status=cancelled', 'cancelled late: neither the topic, nor the words, nor the reason');
select is(pg_temp.reads('10', (select cancel_again from reread)) || ' / ' || pg_temp.reads('10', (select tap_again from reread)), 'status=cancelled / status=cancelled', 'nor by cancelling again, nor by the first tap sent again');
select is((select b ->> 'late_reason' from (select pg_temp.as_user('e5', 'select 1'), public.counselor_bookings() x) y, jsonb_array_elements(y.x) b where b ->> 'late_reason' is not null), 'malade', 'she still reads the reason');
select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40', null, 'e4900000-0000-4000-8000-000000000003'), 'pending', 'setup: a request');
update reread set tap_again = format('select public.book_slot(%L, ''autre'', ''Mot secret'', null, null, ''e4900000-0000-4000-8000-000000000003'')::text', pg_temp.slot('2027-01-13', '08:40'));
select pg_temp.at('2027-01-13 09:05');
select is(pg_temp.reads('10', (select tap_again from reread)), 'status=confirmed', 'nor once the session has ended');
-- A longer time, with a reason in their own words.
select pg_temp.reset();
update reread set tap_again = format('select public.book_slot(%L, ''autre'', ''Mot secret'', ''autre'', ''Raison secrète'', ''e4900000-0000-4000-8000-000000000005'')::text', pg_temp.slot('2027-01-13', '10:05'));
select is(pg_temp.reads('10', (select tap_again from reread)), 'status=pending, topic=autre, topic_other=Mot secret', 'the reason for a longer time is never sent back');
select is(pg_temp.answer('10', 'refuse') || ' / ' || pg_temp.reads('10', (select tap_again from reread)), 'refused dropped / status=refused', 'refused: nothing of what they wrote');

-- --- A new holiday, through the calendar's own import -------------------------------------------------------------------------

select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40'), 'pending', 'setup: a request');
select is((select string_agg(private.add_holiday(d, 'Fête test', '2026-2027', private.now_moment()), ' / ' order by d) from unnest(array['2027-01-13', '2027-01-14']::date[]) d),
  'Wednesday 2027-01-13: a holiday, appointments cancelled: 1 / Thursday 2027-01-14: a holiday, appointments cancelled: 0', 'two new holidays, one with a request');
select is(pg_temp.outbox(), '10 closure_cancelled, closure_notice Wed 13', 'the same e-mails as a closure, only for the day that lost something');

-- --- A tap sent again at the very moment she cancels (Codex #4 S5) ------------------------------------------------------
-- Her cancellation lands while the retry reads the clock: the answer must be the
-- booking as it is after that, never « confirmé » for an appointment just cancelled.

select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40', null, 'e4900000-0000-4000-8000-000000000002'), 'pending', 'setup: a request');
select pg_temp.at('2027-01-11 13:35');
create or replace function private.now_moment()
returns timestamptz
language plpgsql
volatile
set search_path = ''
as $$
begin
  update public.bookings set status = 'cancelled', cancelled_by = 'counselor' where status = 'pending';
  return current_setting('test.now')::timestamp at time zone 'Asia/Beirut';
end
$$;
select is(pg_temp.book('10', '2027-01-13', '08:40', null, 'e4900000-0000-4000-8000-000000000002'), 'cancelled', 'the retry says « annulé »');

-- The same with her cutoff hour: moved later just before 13:35, while the retry reads
-- the clock. The day is still open, so the request still waits for her.
create or replace function private.now_moment()
returns timestamptz
language sql
volatile
set search_path = ''
as $$
  select current_setting('test.now')::timestamp at time zone 'Asia/Beirut'
$$;
select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40', null, 'e4900000-0000-4000-8000-000000000004'), 'pending', 'setup: a request');
select pg_temp.at('2027-01-11 13:35');
create or replace function private.now_moment()
returns timestamptz
language plpgsql
volatile
set search_path = ''
as $$
begin
  update public.settings set cutoff_time = '18:00';
  return current_setting('test.now')::timestamp at time zone 'Asia/Beirut';
end
$$;
select is(pg_temp.book('10', '2027-01-13', '08:40', null, 'e4900000-0000-4000-8000-000000000004'), 'pending', 'the retry says « en attente », not « confirmé »');

-- The first call finishes just after the retry has looked for its booking, and the time
-- is gone meanwhile: the retry still gets that booking, not a refusal. (The clock is
-- read a second time after that look: the first call « finishes » there.)
create or replace function private.now_moment()
returns timestamptz
language sql
volatile
set search_path = ''
as $$
  select current_setting('test.now')::timestamp at time zone 'Asia/Beirut'
$$;
select pg_temp.reset();
select is(pg_temp.book('10', '2027-01-13', '08:40', null, 'e4900000-0000-4000-8000-000000000005'), 'pending', 'setup: a request');
select set_config('test.looks', '0', true);
create or replace function private.now_moment()
returns timestamptz
language plpgsql
volatile
set search_path = ''
as $$
begin
  perform set_config('test.looks', (current_setting('test.looks')::int + 1)::text, true);
  if current_setting('test.looks') = '2' then
    update public.bookings set request_id = 'e4900000-0000-4000-8000-000000000006';
  end if;
  return current_setting('test.now')::timestamp at time zone 'Asia/Beirut';
end
$$;
select is(pg_temp.as_user('10', $$ select public.book_slot(gen_random_uuid(), 'sat', null, null, null, 'e4900000-0000-4000-8000-000000000006')::text $$), 'pending', 'the retry gets its booking');

-- --- Nothing personal, and nobody else -------------------------------------------------------------------------------------------

select is_empty($$ select 1 from private.outbox o where to_jsonb(o)::text ~* 'secret|test|terminale|@' $$, 'no name, class, address or word of a student in the outbox');
select is(pg_temp.as_user('10', 'select count(*)::text from private.outbox') || ' / ' || pg_temp.as_user('10', $$ select private.queue_booking_email('booking_confirmed', gen_random_uuid(), now())::text $$)
          || ' / ' || pg_temp.as_user('e5', $$ select private.take_back_emails(gen_random_uuid())::text $$),
  'permission denied for schema private / permission denied for schema private / permission denied for schema private', 'signed in, nobody reads it, fills it or empties it');
select is((select count(*)::int from unnest(array['anon', 'authenticated', 'service_role']) r,
                 unnest(array['private.queue_booking_email(text,uuid,timestamptz)', 'private.take_back_emails(uuid)', 'private.queue_closure_notice(date,timestamptz)', 'private.clear_day(date,text,timestamptz)']) f
            where has_function_privilege(r, f, 'execute')), 0, 'nor could they if the schema were opened by mistake');

select * from finish();
rollback;
