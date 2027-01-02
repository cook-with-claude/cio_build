-- The e-mails' waiting list and the timed job, run by hand at chosen moments (M4,
-- Codex checkpoints #5 and #4; docs/architecture.md 9, 10 and 14).
-- Two connections at the same moment: 48_tick_races.
--
-- The clock is replaced as in 42_counselor (setting test.now, Beirut time),
-- inside this rolled-back transaction only.
--
-- Fake data only (rule 6). "Today" is Mon 2027-01-11 10:00, cutoff 13:35, unless
-- a test says otherwise: Wednesday 13 closes today at 13:35, its list is due at
-- 13:40. Each part starts from an empty calendar.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(76);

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

-- --- Helpers (this session only), as in 43 and 44 -------------------------------------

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
create function pg_temp.at(t text) returns text language sql as $f$ select set_config('test.now', t, true) $f$;
create function pg_temp.sign_in(k text) returns void language sql as $f$
  select set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-8000-0000000000' || k, 'role', 'authenticated')::text, true)
$f$;
create function pg_temp.id(k text) returns uuid language sql immutable as $f$
  select ('b2000000-0000-4000-8000-0000000000' || k)::uuid
$f$;
-- Booking k of student k, on a time of its own. `long`: requested or nothing.
create function pg_temp.fixture(k text, d date, t time, status text, long text default null) returns void
language sql security definer as $f$
  with s as (
    insert into public.slots (date, start_time, end_time, kind) values (d, t, t + interval '25 minutes', 'open') returning *),
  b as (
    insert into public.bookings (id, student_id, slot_id, date, start_time, end_time, topic, topic_other, status,
                                 long_status, long_reason, request_id)
    select pg_temp.id(k), ('00000000-0000-4000-8000-0000000000' || k)::uuid,
           s.id, d, t, s.end_time, 'autre', 'Mot secret', status, long,
           case when long is not null then 'dossier' end, gen_random_uuid()
      from s
    returning *)
  insert into public.slot_holds (slot_id, booking_id, position) select b.slot_id, b.id, 1 from b
$f$;
create function pg_temp.bk(k text) returns text language sql security definer as $f$
  select concat_ws(' ', b.status, b.long_status, 'by=' || b.cancelled_by, case when b.auto_accepted then 'auto' end)
    from public.bookings b where b.id = pg_temp.id(k)
$f$;
-- What waits in the outbox: « 10 11 » = the confirmations of bookings 10 and 11;
-- « 10 day_cancelled » = another e-mail about booking 10; « list Wed 13 », « notice
-- Wed 13 » = her list, or her line about a closure, for that day.
create function pg_temp.outbox() returns text language sql security definer as $f$
  select coalesce(string_agg(x, ' ' order by x collate "C"), 'empty')
    from (select case o.kind when 'final_list' then 'list ' || to_char(o.day, 'Dy DD') when 'closure_notice' then 'notice ' || to_char(o.day, 'Dy DD')
                             when 'booking_confirmed' then right(o.booking_id::text, 2) else right(o.booking_id::text, 2) || ' ' || o.kind end
                 || case when o.state <> 'queued' then ' ' || o.state else '' end
            from private.outbox o) y (x)
$f$;
create function pg_temp.closures() returns text language sql security definer as $f$
  select coalesce(string_agg(format('%s closed %s list %s', to_char(c.day, 'Dy DD'),
                                    to_char(c.closed_at at time zone 'Asia/Beirut', 'Dy DD HH24:MI'),
                                    to_char(c.list_due_at at time zone 'Asia/Beirut', 'Dy DD HH24:MI')), ', ' order by c.day), 'none')
    from private.days_closed c
$f$;
-- Runs the job at that time; what then waits in the outbox.
create function pg_temp.tick(t text) returns text language plpgsql as $f$
begin
  perform pg_temp.at(t);
  perform private.tick();
  return pg_temp.outbox();
end
$f$;
create function pg_temp.job() returns text language sql as $f$
  select concat_ws(' / ', 'ran ' || to_char(last_run at time zone 'Asia/Beirut', 'DD HH24:MI'),
                   'well ' || coalesce(to_char(last_success at time zone 'Asia/Beirut', 'DD HH24:MI'), 'never'),
                   last_error, nullif(array_to_string(failed_days, ' '), ''))
    from private.job_state where job = 'tick'
$f$;
create function pg_temp.hour(t time) returns text language sql as $f$
  select pg_temp.call(format('select public.update_settings(gen_random_uuid(), p_cutoff_time => %L)', t))
$f$;
create function pg_temp.cancel_day(d date) returns text language sql as $f$
  select pg_temp.call(format('select public.cancel_day(%L, gen_random_uuid())', d))
$f$;
-- The school closes that day, as from the SQL editor: look, then run the line.
create function pg_temp.close(d date) returns text language sql as $f$
  select split_part(pg_temp.call('select string_agg(l, E''\n'') from '
    || (select substring(l from 'To close, run: select (.*);$') from private.preview_closure(d) l where l like 'To close%') || ' l'), E'\n', 1)
$f$;
-- Between two parts. (A booking takes its outbox row with it; her lists don't go.)
create function pg_temp.reset() returns void language sql as $f$
  delete from public.bookings;
  delete from public.slots;
  delete from private.days_closed;
  delete from private.lists_sent;
  delete from private.outbox;
  delete from private.job_state;
  delete from private.closures;
  delete from private.days_off where source = 'closure';
  update public.settings set cutoff_time = '13:35';
  select set_config('test.now', '2027-01-11 10:00', true);
$f$;

-- --- Fake people --------------------------------------------------------------------
-- e5: her linked account; 10-29: students in Terminale.
set local session_replication_role = replica;
insert into auth.users (id, email)
select ('00000000-0000-4000-8000-0000000000' || k)::uuid, 'compte.' || k || '@example.test'
  from (select 'e5' union all select n::text from generate_series(10, 29) n) x (k);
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
select pg_temp.sign_in('e5');
select pg_temp.reset();

-- --- The tables refuse a broken row ----------------------------------------------------------

select pg_temp.fixture('10', '2027-01-13', '08:40', 'confirmed');
create function pg_temp.put(kind text, booking text, day text, state text default 'queued', until text default null) returns text language sql as $f$
  select pg_temp.call(format('insert into private.outbox (kind, booking_id, day, state, claimed_until, next_try_at, created_at) values (%L, %L, %L, %L, %L, now(), now()) returning ''done''',
                             kind, pg_temp.id(booking), day, state, until))
$f$;
select matches(pg_temp.put('booking_confirmed', null, null), 'outbox_target', 'an e-mail about nothing: refused');
select matches(pg_temp.put('booking_confirmed', '10', '2027-01-13'), 'outbox_target', 'about a booking and a day: refused');
select matches(pg_temp.put('booking_confirmed', null, '2027-01-13'), 'outbox_target', 'a confirmation about a day: refused');
select matches(pg_temp.put('final_list', '10', null), 'outbox_target', 'a list about a booking: refused');
select matches(pg_temp.put('mot secret', '10', null), 'outbox_kind_check', 'an unknown kind: refused, so no words fit here');
select matches(pg_temp.put('booking_confirmed', '10', null, 'claimed'), 'outbox_claim', 'taken by a sender, with no end: refused');
select matches(pg_temp.put('booking_confirmed', '10', null, 'queued', '2027-01-13'), 'outbox_claim', 'waiting, with an end: refused');
select is(pg_temp.put('booking_confirmed', '10', null), 'done', 'a confirmation about a booking');
select matches(pg_temp.put('booking_confirmed', '10', null), 'outbox_once_per_booking', 'the same one twice: refused');
select is(pg_temp.put('final_list', null, '2027-01-13'), 'done', 'her list for a day');
select matches(pg_temp.put('final_list', null, '2027-01-13'), 'outbox_once_per_day', 'the same one twice: refused');
delete from public.bookings;
select is(pg_temp.outbox(), 'list Wed 13', 'an e-mail goes with its booking');
select matches(pg_temp.call($$ insert into private.job_state (job, last_run, last_error, failed_days) values ('tick', now(), 'Mot secret', '{2027-01-13}') $$),
  'job_state_last_error_check', 'the job''s record holds an error code, never a message');
select matches(pg_temp.call($$ update private.config set sender_email = 'rdv@autre.test' $$), 'violates check constraint', 'a sender outside the school''s domain: refused');
select is(pg_temp.call($$ update private.config set sender_email = 'rdv@example.test' returning 'done' $$), 'done', 'a sender on the school''s domain');

-- --- An ordinary day -----------------------------------------------------------------------------

select pg_temp.reset();
select is(pg_temp.call($$ select (public.add_in_person_booking('2027-01-13', '11:25', 'Élève Test 9', null, gen_random_uuid())) ->> 'status' $$),
  'confirmed', 'setup: a meeting given in person');
select pg_temp.fixture('10', '2027-01-13', '08:40', 'pending');
select pg_temp.fixture('11', '2027-01-13', '10:05', 'pending', 'requested');
select pg_temp.fixture('12', '2027-01-13', '11:00', 'confirmed');
select pg_temp.fixture('13', '2027-01-13', '13:35', 'confirmed', 'requested');
select pg_temp.fixture('14', '2027-01-13', '14:30', 'pending');
update public.bookings set status = 'refused' where id = pg_temp.id('14');
select pg_temp.fixture('15', '2027-01-14', '08:40', 'pending', 'requested');

select private.queue_booking_email('booking_confirmed', b.id, private.now_moment()) from public.bookings b where b.source = 'in_person';
select is(pg_temp.outbox(), 'empty', 'nothing can be queued for it: the app has no address for that student');
-- (Monday and Tuesday closed days ago: their lists are due at the first run.)
select is(pg_temp.tick('2027-01-11 13:34:59'), 'list Mon 11 list Tue 12', 'a second before the cutoff: nothing for Wednesday');
select is(concat_ws(', ', pg_temp.bk('10'), pg_temp.bk('13')), 'pending, confirmed requested', 'its requests still wait');
select is(pg_temp.tick('2027-01-11 13:35:00'), '10 11 list Mon 11 list Tue 12',
  'at the cutoff: one confirmation for each request accepted; none for an appointment already confirmed, a longer time declined, a request she refused or a meeting in person');
select is(concat_ws(', ', pg_temp.bk('10'), pg_temp.bk('11'), pg_temp.bk('12'), pg_temp.bk('13'), pg_temp.bk('14')),
  'confirmed auto, confirmed dropped auto, confirmed, confirmed dropped, refused', 'accepted at the normal length, longer times declined');
select is(pg_temp.bk('15'), 'pending requested', 'Thursday isn''t closed yet');
select is(pg_temp.closures(), 'Mon 11 closed Sat 09 13:35 list Sat 09 13:40, Tue 12 closed Sun 10 13:35 list Sun 10 13:40, Wed 13 closed Mon 11 13:35 list Mon 11 13:40',
  'each day is recorded at its real cutoff, not when the job ran');
create temporary table before_second_run as
  select 'o' as t, id::text as k, to_jsonb(o)::text as v from private.outbox o union all select 'b', id::text, to_jsonb(b)::text from public.bookings b;
select is(pg_temp.tick('2027-01-11 13:36:00'), '10 11 list Mon 11 list Tue 12', 'run again: nothing more');
select is_empty($$ (select 'o', id::text, to_jsonb(o)::text from private.outbox o union all select 'b', id::text, to_jsonb(b)::text from public.bookings b)
                   except select * from before_second_run $$, 'not one booking or e-mail was touched');
select is(pg_temp.tick('2027-01-11 13:39:59'), '10 11 list Mon 11 list Tue 12', 'a second before the list''s time: not yet');
select is(pg_temp.tick('2027-01-11 13:40:00'), '10 11 list Mon 11 list Tue 12 list Wed 13', '5 minutes after the cutoff: her list');
select is((select string_agg(distinct kind || ' ' || to_char(next_try_at at time zone 'Asia/Beirut', 'HH24:MI:SS'), ', ') from private.outbox where booking_id is not null or day = '2027-01-13'),
  'booking_confirmed 13:35:00, final_list 13:40:00', 'each may leave at once');
delete from private.outbox;  -- sent, and cleaned up
select is(pg_temp.tick('2027-01-11 13:41:00'), 'empty', 'a list goes once, even when its row in the outbox is gone');
select is(pg_temp.job(), 'ran 11 13:41 / well 11 13:41', 'the job says when it ran');

-- A day with nothing in it has a list too (Q4). Monday's goes on Saturday, and a
-- weekend day has none.
select pg_temp.reset();
select is(pg_temp.tick('2027-01-16 13:39'), 'empty', 'on Saturday, before 13:40');
select is(pg_temp.tick('2027-01-16 13:40'), 'list Mon 18', 'on Saturday at 13:40: Monday''s list, with no appointment');
select is(pg_temp.closures(), 'Mon 18 closed Sat 16 13:35 list Sat 16 13:40', 'Saturday and Sunday aren''t days with a list');

-- --- Runs that were missed -------------------------------------------------------------------------
-- Nothing ran from Monday to Thursday 10:00.

select pg_temp.reset();
select pg_temp.fixture('16', '2027-01-08', '08:40', 'confirmed', 'requested');
insert into private.days_closed (day, closed_at, list_due_at) values ('2026-12-10', '2026-12-08 13:35+02', '2026-12-08 13:40+02');
select pg_temp.fixture('10', '2027-01-12', '08:40', 'pending');
select pg_temp.fixture('11', '2027-01-12', '10:05', 'confirmed', 'requested');
select pg_temp.fixture('12', '2027-01-14', '08:40', 'pending');
select pg_temp.fixture('13', '2027-01-14', '11:00', 'pending');
select pg_temp.fixture('14', '2027-01-15', '08:40', 'pending');
select pg_temp.fixture('15', '2027-01-18', '08:40', 'pending');
select is(pg_temp.tick('2027-01-14 10:00'), '13 14 list Fri 15 list Thu 14',
  'after a pause: confirmations and lists for what is still to come; no e-mail about Tuesday, this morning''s 08:40, or a day long gone');
select is(concat_ws(', ', pg_temp.bk('10'), pg_temp.bk('11'), pg_temp.bk('12'), pg_temp.bk('15')), 'confirmed auto, confirmed dropped, confirmed auto, pending',
  'but nothing past its cutoff waits any more');
select is(pg_temp.bk('16'), 'confirmed dropped', 'nor on a day gone by where only a longer time was waiting');
select is(pg_temp.job(), 'ran 14 10:00 / well 14 10:00', 'and all went well');

-- --- She moves the cutoff hour -----------------------------------------------------------------------

-- Later, at 13:36, while the job is late: Wednesday had closed at 13:35 and stays so.
select pg_temp.reset();
select pg_temp.fixture('10', '2027-01-13', '08:40', 'pending');
select pg_temp.at('2027-01-11 13:36');
select is(pg_temp.hour('18:00') || ' ' || pg_temp.outbox(), 'done 10', 'moving the hour settles the day, and queues the confirmation');
select is(pg_temp.tick('2027-01-11 13:37'), '10 list Mon 11 list Tue 12', 'the job comes after: no second confirmation');
select is(pg_temp.tick('2027-01-11 13:40'), '10 list Mon 11 list Tue 12 list Wed 13', 'her list goes at its first time, 13:40');
select is(pg_temp.tick('2027-01-11 18:05'), '10 list Mon 11 list Tue 12 list Wed 13', 'and not again at 18:05');
-- Earlier, to an hour gone by: the day closes when she saves; then back.
select pg_temp.reset();
select pg_temp.fixture('10', '2027-01-13', '08:40', 'pending');
select pg_temp.at('2027-01-11 12:30');
select is(pg_temp.hour('12:00') || ' ' || pg_temp.outbox(), 'done 10', 'moved at 12:30 to 12:00: Wednesday closes at once');
select pg_temp.at('2027-01-11 12:31');
select is(pg_temp.hour('13:35'), 'done', 'she puts the hour back');
select is(pg_temp.tick('2027-01-11 12:34'), '10 list Mon 11 list Tue 12', 'the list isn''t due before 12:35');
select is(pg_temp.tick('2027-01-11 12:35'), '10 list Mon 11 list Tue 12 list Wed 13', 'and goes at 12:35');
select is(pg_temp.tick('2027-01-11 13:40'), '10 list Mon 11 list Tue 12 list Wed 13', 'once');

-- --- She cancels the day -------------------------------------------------------------------------------

-- At the cutoff second, the job not having run: accepted and cancelled at once.
select pg_temp.reset();
select pg_temp.fixture('10', '2027-01-13', '08:40', 'pending');
select pg_temp.fixture('11', '2027-01-13', '10:05', 'confirmed');
select pg_temp.at('2027-01-11 13:35');
select is(pg_temp.cancel_day('2027-01-13') || ' ' || pg_temp.outbox(), 'done 10 day_cancelled 11 day_cancelled', 'a day cancelled at the cutoff second: no confirmation is left');
select is(pg_temp.bk('10') || ', ' || pg_temp.bk('11'), 'cancelled by=counselor auto, cancelled by=counselor', 'both are cancelled');
select is(pg_temp.tick('2027-01-11 13:40'), '10 day_cancelled 11 day_cancelled list Mon 11 list Tue 12 list Wed 13', 'the job adds no confirmation, and her list still goes');
-- After the job queued them. A sender may already be on one; Thursday isn't touched.
select pg_temp.reset();
select pg_temp.fixture('10', '2027-01-13', '08:40', 'pending');
select pg_temp.fixture('11', '2027-01-13', '10:05', 'pending');
select pg_temp.fixture('12', '2027-01-13', '11:00', 'pending');
select pg_temp.fixture('13', '2027-01-14', '08:40', 'pending');
select is(pg_temp.tick('2027-01-12 13:36'), '10 11 12 13 list Tue 12 list Wed 13', 'setup: confirmations for Wednesday and Thursday');
update private.outbox set state = 'claimed', claimed_until = private.now_moment() + interval '5 minutes' where booking_id = pg_temp.id('11');
-- On Wednesday at 08:50, 08:40 has started: kept, with what waits for it.
select pg_temp.at('2027-01-13 08:50');
select is(pg_temp.cancel_day('2027-01-13'), 'done', 'she falls ill on Wednesday at 08:50');
select is(pg_temp.outbox(), '10 11 claimed 11 day_cancelled 12 day_cancelled 13 list Tue 12 list Wed 13',
  'what waited for an appointment she cancels is taken back; not what a sender is on, a session already started, another day or her lists');
select is(concat_ws(', ', pg_temp.bk('10'), pg_temp.bk('11'), pg_temp.bk('12')), 'confirmed auto, cancelled by=counselor auto, cancelled by=counselor auto', 'the session under way is kept');

-- --- The school closes the day ----------------------------------------------------------------------------

-- Before the cutoff: a day off like any other, no list.
select pg_temp.reset();
select pg_temp.fixture('10', '2027-01-13', '08:40', 'pending');
select is(pg_temp.close('2027-01-13'), 'Wednesday 2027-01-13: closed, appointments cancelled: 1', 'closed at 10:00');
select is(pg_temp.tick('2027-01-11 13:40'), '10 closure_cancelled list Mon 11 list Tue 12 notice Wed 13', 'no confirmation and no list for a day closed before its cutoff');
-- Between the cutoff and the list: her list was promised, it goes.
select pg_temp.reset();
select pg_temp.fixture('10', '2027-01-13', '08:40', 'pending');
select is(pg_temp.tick('2027-01-11 13:35'), '10 list Mon 11 list Tue 12', 'setup: the request is accepted at 13:35');
select pg_temp.at('2027-01-11 13:38');
select is(pg_temp.close('2027-01-13') || ' / ' || pg_temp.outbox(), 'Wednesday 2027-01-13: closed, appointments cancelled: 1 / 10 closure_cancelled list Mon 11 list Tue 12 notice Wed 13', 'closed at 13:38: its confirmation is taken back');
select is(pg_temp.tick('2027-01-11 13:40'), '10 closure_cancelled list Mon 11 list Tue 12 list Wed 13 notice Wed 13', 'her list still goes at 13:40, though the day is now off');
-- Called off after the list: not sent again.
select is(pg_temp.call($$ select string_agg(l, '') from private.reopen_closure((select max(closure) from private.closures)) l $$), 'Wednesday 2027-01-13: a school day again', 'the closure is called off');
select is(pg_temp.tick('2027-01-11 13:45'), '10 closure_cancelled list Mon 11 list Tue 12 list Wed 13 notice Wed 13', 'no second list');
-- The same closure at 13:36, before the job ran at all.
select pg_temp.reset();
select pg_temp.fixture('10', '2027-01-13', '08:40', 'pending');
select pg_temp.at('2027-01-11 13:36');
select is(pg_temp.close('2027-01-13') || ' / ' || pg_temp.outbox(), 'Wednesday 2027-01-13: closed, appointments cancelled: 1 / 10 closure_cancelled notice Wed 13', 'closed at 13:36, the job late: « annulé », never « confirmé »');
select is(pg_temp.tick('2027-01-11 13:40'), '10 closure_cancelled list Mon 11 list Tue 12 list Wed 13 notice Wed 13', 'and her list goes');
-- A new holiday, through the calendar's own import.
select pg_temp.reset();
select pg_temp.fixture('10', '2027-01-13', '08:40', 'pending');
select pg_temp.at('2027-01-11 13:36');
select is(pg_temp.call($$ select private.add_holiday('2027-01-13', 'Fête test', '2026-2027', private.settle_before_import()) $$) || ' / ' || pg_temp.outbox(),
  'Wednesday 2027-01-13: a holiday, appointments cancelled: 1 / 10 closure_cancelled notice Wed 13', 'a new holiday past the cutoff: no confirmation is left');
delete from private.days_off where label = 'Fête test';

-- --- One day fails ------------------------------------------------------------------------------------------
-- Monday 11 holds a broken request (no hold), as only a bug or a hand could write.
-- Its check normally runs at commit, where it would undo the whole run.

select pg_temp.reset();
select is(pg_temp.tick('2027-01-10 10:00') || ' / ' || pg_temp.job(), 'list Mon 11 / ran 10 10:00 / well 10 10:00', 'setup: a run that goes well, on Sunday');
select pg_temp.fixture('10', '2027-01-12', '08:40', 'pending');
select pg_temp.fixture('11', '2027-01-13', '08:40', 'pending');
set local session_replication_role = replica;
delete from public.slot_holds where booking_id = pg_temp.id('10');
set local session_replication_role = origin;
set constraints all deferred;
select is(pg_temp.tick('2027-01-11 13:40'), '11 list Mon 11 list Wed 13', 'Tuesday fails: the other days are done');
select is(pg_temp.bk('10') || ' / ' || pg_temp.closures(), 'pending / Mon 11 closed Sat 09 13:35 list Sat 09 13:40, Wed 13 closed Mon 11 13:35 list Mon 11 13:40',
  'nothing of Tuesday is kept, not even half');
select is(pg_temp.job(), 'ran 11 13:40 / well 10 10:00 / P0001 / 2027-01-12', 'the job says which day failed, with a code and no message, and when it last went well');
insert into public.slot_holds (slot_id, booking_id, position) select b.slot_id, b.id, 1 from public.bookings b where b.id = pg_temp.id('10');
select is(pg_temp.tick('2027-01-11 13:41'), '10 11 list Mon 11 list Tue 12 list Wed 13', 'repaired: the next run does Tuesday');
select is(pg_temp.job(), 'ran 11 13:41 / well 11 13:41', 'and all is well again');
set constraints all immediate;

-- --- The end of the year, and the nights the clocks change -----------------------------------------------------

select pg_temp.reset();
select is(pg_temp.tick('2027-06-28 13:40'), 'list Mon 28 list Tue 29 list Wed 30', 'the last school day, Wednesday 30 June, has its list on Monday 28');
select is(pg_temp.tick('2027-07-05 13:40'), 'list Mon 28 list Tue 29 list Wed 30', 'in the summer, nothing');
insert into private.school_years (name, first_day, last_day, toussaint_end) values ('2027-2028', '2027-09-13', '2028-06-30', '2027-11-01');
select is(pg_temp.tick('2027-09-11 13:40'), 'list Mon 13 list Mon 28 list Tue 29 list Wed 30', 'with the next year listed: its first day, on the Saturday before');

-- Lebanon's clocks went forward in the night of 27-28 March 2027, and back in the
-- night of 24-25 October 2026 (a break: Tuesday 27 is made a school day here).
select pg_temp.reset();
delete from private.days_off where day = '2026-10-27';
select is(pg_temp.tick('2027-03-28 13:39') || ', then ' || pg_temp.tick('2027-03-28 13:40'), 'empty, then list Tue 30', 'clocks forward: Tuesday''s list on Sunday at 13:40, Beirut time');
select is((select closed_at from private.days_closed where day = '2027-03-30'), '2027-03-28 13:35+03'::timestamptz, 'that is summer time');
select pg_temp.reset();
select is(pg_temp.tick('2026-10-25 13:39') || ', then ' || pg_temp.tick('2026-10-25 13:40'), 'empty, then list Tue 27', 'clocks back: the same');
select is((select closed_at from private.days_closed where day = '2026-10-27'), '2026-10-25 13:35+02'::timestamptz, 'that is winter time');

select * from finish();
rollback;
