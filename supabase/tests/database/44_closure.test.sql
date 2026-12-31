-- A sudden school closure and a holiday added after bookings:
-- the lines someone runs in the SQL editor (look first, close, call off), and
-- what the calendar's migrations call (M1, Codex checkpoint #4; docs/architecture.md 8.3, 9).
-- Two people at the same moment: 41_booking_races, races 49 and up. The import
-- itself: 10_reference_data_sync.
--
-- The clock is replaced as in 42_counselor (setting test.now, Beirut time),
-- inside this rolled-back transaction only.
--
-- Fake data only (rule 6). "Today" is Mon 2027-01-11 10:00, cutoff 13:35, unless
-- a test says otherwise. Each part starts from an empty calendar.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(126);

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

-- --- Helpers (this session only), as in 43_counselor_day_and_settings ----------------------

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
create function pg_temp.at(t text) returns text language sql as $f$ select set_config('test.now', t, true) $f$;
-- As in the SQL editor: look first, then run the line it gives. One day: only the
-- answer about that day.
create function pg_temp.look(d date, n int default 1, name text default null) returns text language sql as $f$
  select pg_temp.call(format('select string_agg(l, E''\n'') from private.preview_closure(%L, %s, %L) l', d, n, name))
$f$;
create function pg_temp.line(d date, n int default 1, name text default null) returns text language sql as $f$
  select coalesce(substring(pg_temp.look(d, n, name) from 'To close, run: select (.*);$'), format('private.close_days(%L, %s, null, %L)', d, n, name))
$f$;
create function pg_temp.close(d date, name text default null) returns text language sql as $f$
  select split_part(pg_temp.call('select string_agg(l, E''\n'') from ' || pg_temp.line(d, 1, name) || ' l'), E'\n', 1)
$f$;
create function pg_temp.reopen(d date) returns text language sql as $f$
  select split_part(pg_temp.call(format('select string_agg(l, E''\n'') from private.reopen_closure(%s) l',
    coalesce((select max(c.closure) from private.closures c where c.day = d), 0))), E'\n', 1)
$f$;
create function pg_temp.off(d date) returns text language sql as $f$
  select coalesce((select concat_ws(' / ', o.label, o.source, o.school_year, 'holiday: ' || o.holiday) from private.days_off o where o.day = d), 'none')
$f$;
create function pg_temp.sign_in(k text) returns void language sql as $f$
  select set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-8000-0000000000' || k, 'role', 'authenticated')::text, true)
$f$;
-- Between two parts: an empty calendar, no closure and her usual settings.
create function pg_temp.reset() returns void language sql as $f$
  delete from public.bookings;
  delete from public.slots;
  delete from private.days_closed;
  delete from private.closures;
  delete from private.days_off where source = 'closure';
  select set_config('test.now', '2027-01-11 10:00', true);
$f$;

-- --- Fake people --------------------------------------------------------------------
-- e5: her linked account; 10-29: students in Terminale.
set local session_replication_role = replica;
insert into auth.users (id, email)
select ('00000000-0000-4000-8000-0000000000' || k)::uuid, 'compte.' || k || '@example.test'
  from (select unnest(array['e5']) union all select n::text from generate_series(10, 29) n) x (k);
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


-- --- Who may run it: the database's owner, nobody else ---------------------------------

select is((select count(*)::int from unnest(array['anon', 'authenticated', 'service_role', 'authenticator', 'supabase_auth_admin']) r,
                 unnest(array['private.preview_closure(date,int,text)', 'private.close_days(date,int,text,text)', 'private.clear_day(date,text,timestamptz)',
                              'private.reopen_closure(bigint)', 'private.add_holiday(date,text,text,timestamptz)', 'private.settle_before_import()', 'private.remove_free_times(date)']) f
            where has_function_privilege(r, f, 'execute')), 0, 'no browser or API role can run the closure line');
set local role authenticated;
select pg_temp.sign_in('e5');
select is(pg_temp.call($$ select private.close_days('2027-01-14', 1, 'x') $$), 'permission denied for schema private [42501]', 'not even the counselor''s account');
reset role;

-- --- What it refuses, and what does nothing ----------------------------------------------

select is(pg_temp.call(q), e, 'the line, ' || what || ': ' || e)
  from (values
    ('no date', 'bad_request', $$ select private.close_days(null, 1, 'x') $$),
    ('a date with no end', 'bad_request', $$ select private.close_days('infinity', 1, 'x') $$),
    ('no number of days', 'bad_request', $$ select private.close_days('2027-01-14', null, 'x') $$),
    ('no day at all', 'bad_request', $$ select private.close_days('2027-01-14', 0, 'x') $$),
    ('61 days', 'bad_request', $$ select private.close_days('2027-01-14', 61, 'x') $$),
    ('an empty label', 'label_invalid', $$ select private.close_days('2027-01-14', 1, 'x', '  ') $$),
    ('a label of 81 characters', 'label_invalid', $$ select private.close_days('2027-01-14', 1, 'x', repeat('x', 81)) $$),
    ('a label with an invisible character', 'label_invalid', $$ select private.close_days('2027-01-14', 1, 'x', U&'Gr\200Bève') $$),
    ('a name that isn''t on the list', 'label_invalid', $$ select private.close_days('2027-01-14', 1, 'x', 'Absence de Mme Test') $$),
    ('looking, with such a name', 'label_invalid', $$ select private.preview_closure('2027-01-14', 1, 'Absence de Mme Test') $$),
    ('yesterday, a wrong date', 'day_past', $$ select private.close_days('2027-01-10', 1, 'x') $$),
    ('last year instead of this one', 'day_past', $$ select private.close_days('2026-01-14', 1, 'x') $$),
    ('looking at last year', 'day_past', $$ select private.preview_closure('2026-01-14') $$),
    ('not looked at first', 'preview_changed', $$ select private.close_days('2027-01-14', 1, null) $$),
    ('a code that isn''t the right one', 'preview_changed', $$ select private.close_days('2027-01-14', 1, 'x') $$),
    ('a holiday with no name', 'label_invalid', $$ select private.add_holiday('2027-01-14', null, '2026-2027', private.now_moment()) $$),
    ('a holiday outside its school year', 'no_school_year', $$ select private.add_holiday('2027-08-15', 'Assomption', '2026-2027', private.now_moment()) $$),
    ('a holiday in a year that isn''t there', 'no_school_year', $$ select private.add_holiday('2027-01-14', 'Fête', '2027-2028', private.now_moment()) $$),
    ('a Saturday', 'Saturday 2027-01-16: not a school day, nothing to do', $$ select private.preview_closure('2027-01-16') $$),
    ('a Saturday inside a break', 'Saturday 2027-02-13: not a school day, nothing to do', $$ select private.preview_closure('2027-02-13') $$),
    ('a day in the summer', 'Wednesday 2027-07-14: not a school day, nothing to do', $$ select private.preview_closure('2027-07-14') $$)) x (what, e, q);
select is((select count(*)::int from private.days_off where source = 'closure' or day in ('2027-01-14', '2027-08-15', '2027-01-16', '2027-07-14')), 0,
  'and nothing was written');

-- --- A closure announced ahead -----------------------------------------------------------

-- Thursday: a request, a 50-minute appointment, a meeting in person, one she
-- gave on a time she had protected, one already cancelled by the student.
select pg_temp.slots('2027-01-14', 'open', '08:40', '09:05', '10:05', '10:30', '11:00', '11:25', '13:35');
select pg_temp.slots('2027-01-14', 'protected', '07:45', '14:30');
select pg_temp.slots('2027-01-13', 'open', '08:40');
select pg_temp.slots('2027-01-15', 'open', '08:40', '09:05');
select pg_temp.fixture('10', '2027-01-14', '08:40', 'pending', 'requested');
select pg_temp.fixture('11', '2027-01-14', '10:05', 'pending', 'requested');
select pg_temp.fixture('12', '2027-01-15', '08:40', 'confirmed');
select pg_temp.fixture('13', '2027-01-13', '08:40', 'pending');
select pg_temp.fixture('14', '2027-01-14', '11:00', 'confirmed');
update public.bookings set status = 'cancelled', cancelled_by = 'student' where id = 'b2000000-0000-4000-8000-000000000014';
set local role authenticated;
select is(pg_temp.call($$ select (public.answer_request('b2000000-0000-4000-8000-000000000011', 'accept_long')) ->> 'status' $$), 'confirmed', 'setup: 50 minutes given');
select is(pg_temp.call($$ select (public.add_in_person_booking('2027-01-14', '13:35', 'Élève Test 9', null, 'c4000000-0000-4000-8000-000000000001')) ->> 'status' $$), 'confirmed', 'setup: a meeting in person');
select is(pg_temp.call($$ select (public.add_in_person_booking('2027-01-14', '14:30', null, null, 'c4000000-0000-4000-8000-000000000002')) ->> 'status' $$), 'confirmed', 'setup: one on a protected time');
reset role;
create temporary table before_look as select * from public.bookings;
select is(split_part(pg_temp.look('2027-01-14'), E'\n', 1), 'Thursday 2027-01-14: will close, appointments to cancel: 4 (given in person: 2), free times to remove: 3', 'look first: what would be cancelled, and how many were given in person');
select is((select count(*)::int from public.bookings b join before_look l on l = b) || ' ' || pg_temp.off('2027-01-14'), '7 none', 'looking changes nothing');
select is(pg_temp.close('2027-01-14'), 'Thursday 2027-01-14: closed, appointments cancelled: 4', 'the school closes on Thursday: 4 appointments are cancelled');
set local role authenticated;
select is((select string_agg(left(b ->> 'start_time', 5) || ' ' || (b ->> 'status') || ' ' || coalesce(b ->> 'in_person_name', '-'), ', ') from jsonb_array_elements(public.counselor_bookings('2027-01-14')) b where b ->> 'source' = 'in_person'),
  '13:35 cancelled Élève Test 9, 14:30 cancelled -', 'she still reads the meetings in person the school cancelled: only she can tell those students');
select is((select count(*)::int from jsonb_array_elements(public.counselor_bookings('2027-01-14')) b where b ->> 'date' = '2027-01-14' and b ->> 'source' = 'online'), 0, 'not the others');
reset role;
select is(pg_temp.off('2027-01-14'), 'Fermeture exceptionnelle / closure', 'the day is off, with its usual label');
select is(private.is_school_day('2027-01-14'), false, 'it is no longer a school day');
select is(pg_temp.bk('10') || ' / ' || pg_temp.bk('11'),
  'cancelled dropped 08:40-09:05 holds=0 by=school / cancelled granted 10:05-10:55 holds=0 by=school',
  'the request and the 50-minute appointment are cancelled by the school, not by her');
select is((select string_agg(status || ' ' || cancelled_by, ', ') from public.bookings where source = 'in_person'), 'cancelled school, cancelled school', 'so are the meetings in person');
select is(pg_temp.bk('14'), 'cancelled 11:00-11:25 holds=0 by=student', 'one the student had cancelled stays theirs');
select is(pg_temp.grid('2027-01-14'), '07:45 protected, 14:30 protected', 'the open times are gone, her protected times stay or come back');
select is(pg_temp.bk('13') || ' / ' || pg_temp.bk('12') || ' / ' || pg_temp.grid('2027-01-15'),
  'pending 08:40-09:05 holds=1 / confirmed 08:40-09:05 holds=1 / 08:40 open, 09:05 open', 'the day before and the day after aren''t touched');
select is(pg_temp.closures(), 'none', 'before the cutoff: no closed day, so no list, for a day off');

-- Run again.
create temporary table before_again as select * from public.bookings;
select pg_temp.at('2027-01-11 11:00');
select is(pg_temp.close('2027-01-14'), 'Thursday 2027-01-14: already closed', 'the line run twice: already closed');
select set_eq('select * from public.bookings', 'select * from before_again', 'and no appointment is written again');
select is(pg_temp.close('2027-01-14', ' Grève '), 'Thursday 2027-01-14: already closed', 'with another label');
select is(pg_temp.off('2027-01-14'), 'Grève / closure', 'it only changes the label, trimmed');
select is(pg_temp.close('2027-01-14') || ' / ' || pg_temp.off('2027-01-14'), 'Thursday 2027-01-14: already closed / Grève / closure', 'with none: the label stays');
select pg_temp.at('2027-01-12 14:00');
select is(pg_temp.close('2027-01-14') || ' / ' || pg_temp.closures(), 'Thursday 2027-01-14: already closed / none', 'run again once the cutoff has passed: still no closed day');

-- Nobody gets back in.
select pg_temp.at('2027-01-11 11:00');
set local session_replication_role = replica;  -- (the table's own guard refuses a time on a day off)
insert into public.slots (id, date, start_time, end_time, kind) values ('a4000000-0000-4000-8000-000000000001', '2027-01-14', '08:40', '09:05', 'open');
set local session_replication_role = origin;
update private.config set testers_only = false;
set local role authenticated;
select pg_temp.sign_in('20');
select is(pg_temp.call($$ select public.book_slot('a4000000-0000-4000-8000-000000000001', 'sat', null, null, null, gen_random_uuid()) $$), 'not_school_day', 'a student can''t book that day, even a time left open');
select pg_temp.sign_in('e5');
select is(pg_temp.call($$ select public.set_cell('2027-01-14', '10:05', 'open', gen_random_uuid()) $$), 'not_school_day', 'she can''t open a time');
select is(pg_temp.call($$ select public.add_in_person_booking('2027-01-14', '10:05', null, null, gen_random_uuid()) $$), 'not_school_day', 'or record a meeting');
select is(pg_temp.call($$ select public.cancel_day('2027-01-14', gen_random_uuid()) $$), 'done', 'her own « Annuler les rendez-vous de la journée » still answers');
reset role;

-- A closure called off (the runbook's line): the day follows the hour in force
-- (Codex #4 Q3), and nothing comes back by itself.
delete from private.closures c where c.day = '2027-01-14' and c.closure < (select max(x.closure) from private.closures x);  -- (it was closed several times above)
select is(pg_temp.reopen('2027-01-14') || ' / ' || pg_temp.off('2027-01-14'), 'Thursday 2027-01-14: a school day again / none', 'the closure is called off');
select is(pg_temp.reopen('2027-01-14'), 'No closure number 0, nothing done', 'a number that isn''t there: nothing');
select is(pg_temp.call('select private.reopen_closure(null)'), 'No closure number (empty), nothing done', 'no number: nothing');
select is(private.is_school_day('2027-01-14') || ' ' || private.is_locked('2027-01-14', '2027-01-12 13:34', '13:35') || ' ' || private.is_locked('2027-01-14', '2027-01-12 13:35', '13:35'),
  'true false true', 'called off: a school day again, with its usual cutoff');
select is(pg_temp.bk('10') || ' / ' || pg_temp.grid('2027-01-14'), 'cancelled dropped 08:40-09:05 holds=0 by=school / 07:45 protected, 14:30 protected', 'the appointments stay cancelled');

-- --- A closure on the day itself, at 08:55 ---------------------------------------------------

select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'open', '07:45', '08:40', '09:05', '09:35', '10:05', '10:30');
select pg_temp.fixture('10', '2027-01-14', '07:45', 'confirmed');
select pg_temp.fixture('11', '2027-01-14', '08:40', 'pending', 'requested');
select pg_temp.fixture('12', '2027-01-14', '09:35', 'confirmed');
select pg_temp.fixture('13', '2027-01-14', '10:05', 'pending', 'requested');
set local role authenticated;
select is(pg_temp.call($$ select (public.answer_request('b2000000-0000-4000-8000-000000000011', 'accept_long')) ->> 'status' $$), 'confirmed', 'setup: 50 minutes from 08:40');
reset role;
select pg_temp.at('2027-01-14 08:55');
select is(pg_temp.close('2027-01-14'), 'Thursday 2027-01-14: closed, appointments cancelled: 2', 'the school closes at 08:55');
select is(pg_temp.bk('10') || ' / ' || pg_temp.bk('11'), 'confirmed 07:45-08:10 holds=1 / confirmed granted 08:40-09:30 holds=2', 'the session over and the one going on stay whole');
select is(pg_temp.bk('12') || ' / ' || pg_temp.bk('13'),
  'cancelled 09:35-10:00 holds=0 by=school / cancelled dropped 10:05-10:30 holds=0 by=school auto',
  'the next ones are cancelled, the request as the accepted appointment it was');
select is(pg_temp.closures(), 'Thu 14 closed Tue 12 13:35 list Tue 12 13:40', 'the day is recorded as closed at its real hour');

-- At the second a session starts, it isn't cancelled.
select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'open', '08:40');
select pg_temp.fixture('10', '2027-01-14', '08:40', 'confirmed');
select pg_temp.at('2027-01-14 08:40');
select is(pg_temp.close('2027-01-14') || ' / ' || pg_temp.bk('10'), 'Thursday 2027-01-14: closed, appointments cancelled: 0 / confirmed 08:40-09:05 holds=1', 'at 08:40 sharp, the 08:40 session stays');

-- --- Around the cutoff and the list (Codex 2026-12-08) --------------------------------------------

-- Wednesday closes on Monday at 13:35, its list is due at 13:40. At 13:38 the
-- school announces a closure: the list still goes out, whether or not the
-- timed job had already recorded the day.
select pg_temp.reset();
select pg_temp.slots('2027-01-13', 'open', '08:40');
select pg_temp.fixture('10', '2027-01-13', '08:40', 'pending');
select pg_temp.at('2027-01-11 13:38');
select is(pg_temp.close('2027-01-13') || ' / ' || pg_temp.closures(), 'Wednesday 2027-01-13: closed, appointments cancelled: 1 / Wed 13 closed Mon 11 13:35 list Mon 11 13:40',
  'a closure between the cutoff and the list, job not run yet: the list is still due at 13:40');
select is(pg_temp.bk('10'), 'cancelled 08:40-09:05 holds=0 by=school auto', 'the request had been accepted by the cutoff, then is cancelled');
select pg_temp.reset();
select pg_temp.at('2027-01-11 13:38');
select is(pg_temp.close('2027-01-13') || ' / ' || pg_temp.closures(), 'Wednesday 2027-01-13: closed, appointments cancelled: 0 / Wed 13 closed Mon 11 13:35 list Mon 11 13:40',
  'the same for a day with no appointment, as the job would have done');
select pg_temp.reset();
insert into private.days_closed (day, closed_at, list_due_at) values ('2027-01-13', '2027-01-11 13:33+02', '2027-01-11 13:38+02');
select pg_temp.at('2027-01-11 13:39');
select is(pg_temp.close('2027-01-13') || ' / ' || pg_temp.closures(), 'Wednesday 2027-01-13: closed, appointments cancelled: 0 / Wed 13 closed Mon 11 13:33 list Mon 11 13:38',
  'a day already recorded keeps its times');

-- --- Several days, weekend included, and a holiday among them ------------------------------------------

select pg_temp.reset();
select pg_temp.at('2027-02-01 10:00');
select pg_temp.slots('2027-02-08', 'open', '08:40');
select pg_temp.slots('2027-02-10', 'open', '08:40');
select pg_temp.fixture('10', '2027-02-08', '08:40', 'pending');
select pg_temp.fixture('11', '2027-02-10', '08:40', 'confirmed');
select results_eq(
  'select l from ' || pg_temp.line('2027-02-06', 5) || ' l where l not like ''Closure number%''',
  $$ values ('Saturday 2027-02-06: not a school day, nothing done'), ('Sunday 2027-02-07: not a school day, nothing done'),
            ('Monday 2027-02-08: closed, appointments cancelled: 1'), ('Tuesday 2027-02-09: a holiday (Saint Maron), now a closure too'),
            ('Wednesday 2027-02-10: closed, appointments cancelled: 1') $$,
  'from Saturday to Wednesday, with a holiday on Tuesday: one line for all');
-- The holiday moves: without this, Tuesday would open again while the school is closed.
select is(pg_temp.off('2027-02-09'), 'Saint Maron / closure / holiday: Saint Maron', 'the closure takes over the holiday, so a calendar that moves it can''t reopen the day');
select is(pg_temp.close('2027-02-09', 'Grève') || ' / ' || pg_temp.off('2027-02-09'),
  'Tuesday 2027-02-09: already closed / Grève / closure / holiday: Saint Maron', 'another label: the holiday''s name is kept aside');
select is(pg_temp.reopen('2027-02-09') || ' / ' || pg_temp.off('2027-02-09'), 'Tuesday 2027-02-09: still closed (closure ' || (select max(closure) from private.closures where day = '2027-02-08') || ') / Saint Maron / closure / holiday: Saint Maron',
  'that one called off: the day stays closed by the first, under the holiday''s name again');
select results_eq(
  format('select l from private.reopen_closure(%s) l', (select max(closure) from private.closures where day = '2027-02-08')),
  $$ values ('Monday 2027-02-08: a school day again'), ('Tuesday 2027-02-09: a holiday again (Saint Maron)'),
            ('Wednesday 2027-02-10: a school day again') $$,
  'called off by its number: the holiday is a holiday again, not a school day');
select is(pg_temp.off('2027-02-09'), 'Saint Maron / calendar / 2026-2027', 'as the calendar had it');

-- --- A holiday added by the calendar -----------------------------------------------------------------------

select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'open', '08:40', '09:05');
select pg_temp.fixture('10', '2027-01-14', '08:40', 'confirmed');
select is(pg_temp.call($$ select private.add_holiday('2027-01-14', 'Fête test', '2026-2027', private.now_moment()) $$), 'Thursday 2027-01-14: a holiday, appointments cancelled: 1', 'a new holiday cancels the appointments on it');
select is(pg_temp.off('2027-01-14') || ' / ' || pg_temp.bk('10') || ' / ' || pg_temp.grid('2027-01-14'),
  'Fête test / calendar / 2026-2027 / cancelled 08:40-09:05 holds=0 by=school / empty', 'in its school year, the same way');
select is(pg_temp.call($$ select private.add_holiday('2027-01-16', 'Fête test', '2026-2027', private.now_moment()) $$) || ' / ' || pg_temp.off('2027-01-16'),
  'Saturday 2027-01-16: a holiday, appointments cancelled: 0 / Fête test / calendar / 2026-2027', 'a break covers its weekends');
-- A meeting given in person: the import never cancels it (Codex #4, second pass, S2).
select pg_temp.slots('2027-01-19', 'open', '08:40');
set local role authenticated;
select is(pg_temp.call($$ select (public.add_in_person_booking('2027-01-19', '08:40', null, null, 'c4000000-0000-4000-8000-000000000011')) ->> 'status' $$), 'confirmed', 'setup: a meeting in person');
reset role;
select is(pg_temp.call($$ select private.add_holiday('2027-01-19', 'Fête test', '2026-2027', private.now_moment()) $$), 'holiday_has_meetings [detail]', 'a holiday on a meeting given in person: refused, with the day');
select is(pg_temp.off('2027-01-19') || ' ' || (select status from public.bookings where date = '2027-01-19'), 'none confirmed', 'and nothing is done');
-- A day gone by (the calendar corrected late, or loaded on a new database): only written down.
select pg_temp.slots('2027-01-08', 'open', '08:40', '09:05');
select pg_temp.fixture('11', '2027-01-08', '08:40', 'confirmed');
select is(pg_temp.call($$ select private.add_holiday('2027-01-08', 'Fête test', '2026-2027', private.now_moment()) $$), 'Friday 2027-01-08: a holiday, appointments cancelled: 0', 'a holiday already gone by is accepted');
select is(pg_temp.bk('11') || ' / ' || pg_temp.grid('2027-01-08') || ' / ' || pg_temp.closures(), 'confirmed 08:40-09:05 holds=1 / 08:40 open, 09:05 open / none',
  'its appointments stay as they were, and it isn''t recorded as closed: no list for a day gone by');
delete from private.days_off where label = 'Fête test';

-- --- A school year made shorter: the closure line first, then the calendar -------------------------------------

select pg_temp.reset();
select pg_temp.at('2027-06-07 10:00');
select pg_temp.slots('2027-06-17', 'open', '08:40');
select pg_temp.fixture('10', '2027-06-17', '08:40', 'confirmed');
select throws_ok($$ update private.school_years set last_day = '2027-06-16' where name = '2026-2027' $$, 'P0001', 'day_off_has_bookings', 'a shorter year with an appointment left: refused');
select is(pg_temp.close('2027-06-17'), 'Thursday 2027-06-17: closed, appointments cancelled: 1', 'the closure line on that day');
select lives_ok($$ update private.school_years set last_day = '2027-06-16' where name = '2026-2027' $$, 'then the year can end earlier');
update private.school_years set last_day = '2027-06-30' where name = '2026-2027';

-- --- Two closures on the same day (Codex #4 B2) ----------------------------------------------------------

-- Thursday 21 is closed. Then Wednesday 20 and Thursday 21, for something else,
-- which is called off: Thursday stays closed, for students too.
select pg_temp.reset();
select is(pg_temp.close('2027-01-21', 'Intempéries'), 'Thursday 2027-01-21: closed, appointments cancelled: 0', 'a first closure, on Thursday');
select is(pg_temp.call('select string_agg(split_part(l, '':'', 2), '','') from ' || pg_temp.line('2027-01-20', 2) || ' l where l not like ''Closure%'''),
  ' closed, appointments cancelled, already closed', 'a second, on Wednesday and Thursday');
select is(pg_temp.call(format('select string_agg(l, '' / '') from private.reopen_closure(%s) l', (select closure from private.closures where day = '2027-01-20'))),
  'Wednesday 2027-01-20: a school day again / Thursday 2027-01-21: still closed (closure ' || (select min(closure) from private.closures) || ')', 'the second called off: Thursday is still closed');
select is(private.is_school_day('2027-01-20') || ' ' || private.is_school_day('2027-01-21') || ' ' || pg_temp.off('2027-01-21'), 'true false Intempéries / closure', 'by the first, with its name');
select is(pg_temp.reopen('2027-01-21'), 'Thursday 2027-01-21: a school day again', 'the first called off too: a school day again');

-- A closure called off halfway: the days gone by stay as they were.
select pg_temp.reset();
select is(pg_temp.call('select count(*) from ' || pg_temp.line('2027-01-13', 2) || ' l'), '3', 'Wednesday and Thursday closed');
select pg_temp.at('2027-01-14 07:00');
select is(pg_temp.call(format('select string_agg(l, '' / '') from private.reopen_closure(%s) l', (select max(closure) from private.closures))),
  'Wednesday 2027-01-13: gone by, left as it is / Thursday 2027-01-14: a school day again', 'called off on Thursday morning');

-- --- The line is only good for what was looked at (Codex #4 B5, S3) ---------------------------------------------

select pg_temp.reset();
select pg_temp.slots('2027-01-20', 'open', '08:40', '09:05', '10:05');
select pg_temp.fixture('10', '2027-01-20', '09:05', 'confirmed');
select set_config('test.line', pg_temp.line('2027-01-20'), true);
select pg_temp.fixture('11', '2027-01-20', '10:05', 'pending');
set local role authenticated;
select is(pg_temp.call($$ select (public.add_in_person_booking('2027-01-20', '08:40', 'Élève Test 9', null, 'c4000000-0000-4000-8000-000000000009')) ->> 'status' $$), 'confirmed', 'setup: a meeting in person, after looking');
reset role;
select is(pg_temp.call('select ' || current_setting('test.line')), 'preview_changed', 'a meeting in person added since: refused, look again');
select is(pg_temp.bk('10') || ' / ' || pg_temp.off('2027-01-20'), 'confirmed 09:05-09:30 holds=1 / none', 'and nothing was done');
select is(pg_temp.call('select ' || replace(pg_temp.line('2027-01-20'), ', 1,', ', 11,')), 'preview_changed', 'another number of days than the one looked at: refused');
select is(pg_temp.call('select ' || replace(pg_temp.line('2027-01-20'), '2027-01-20', '2027-01-21')), 'preview_changed', 'another date: refused');
select is(pg_temp.call('select ' || replace(pg_temp.line('2027-01-26'), '2027-01-26', '2027-01-27')), 'preview_changed', 'even between two days with nothing on them');
select set_config('test.line', pg_temp.line('2027-01-20'), true);
select pg_temp.at('2027-01-12 10:00');
select is(pg_temp.call('select ' || current_setting('test.line')), 'preview_changed', 'the line of the day before: refused');
select set_config('test.line', pg_temp.line('2027-01-20'), true);
update public.bookings set status = 'confirmed' where id = 'b2000000-0000-4000-8000-000000000011';
select is(split_part(pg_temp.call('select ' || current_setting('test.line')), E'\n', 1), 'Wednesday 2027-01-20: closed, appointments cancelled: 3', 'an online appointment that changed meanwhile doesn''t stop it');

-- A line runs once (Codex #4, second pass, S1). Closed, called off, a time opened
-- and booked again: the first line, run once more the same day, is refused.
select pg_temp.reset();
select set_config('test.line', pg_temp.line('2027-01-20'), true);
select is(split_part(pg_temp.call('select ' || current_setting('test.line')), E'\n', 1), 'Wednesday 2027-01-20: closed, appointments cancelled: 0', 'a line run once');
select is(pg_temp.reopen('2027-01-20'), 'Wednesday 2027-01-20: a school day again', 'its closure called off');
select pg_temp.slots('2027-01-20', 'open', '08:40');
select pg_temp.fixture('10', '2027-01-20', '08:40', 'confirmed');
select is(pg_temp.call('select ' || current_setting('test.line')), 'preview_changed', 'the same line again: refused');
select is(pg_temp.bk('10'), 'confirmed 08:40-09:05 holds=1', 'and the new appointment stays');
-- On a day already closed for something else.
select is(pg_temp.close('2027-01-21', 'Grève'), 'Thursday 2027-01-21: closed, appointments cancelled: 0', 'a day closed');
select set_config('test.line', pg_temp.line('2027-01-21', 1, 'Intempéries'), true);
select is(split_part(pg_temp.call('select ' || current_setting('test.line')), E'\n', 1), 'Thursday 2027-01-21: already closed', 'closed for a second reason');
select is(pg_temp.call('select ' || current_setting('test.line')), 'preview_changed', 'that line twice: refused');
select is((select count(*)::int from private.closures where day = '2027-01-21'), 2, 'so two closures, not three');

-- A time protected before a cancelled meeting shows as open, but isn't a free time to remove.
select pg_temp.reset();
select pg_temp.slots('2027-01-20', 'open', '08:40', '10:05');
update public.slots set before_meeting = 'protected' where date = '2027-01-20' and start_time = '10:05';
select is(split_part(pg_temp.look('2027-01-20'), E'\n', 1), 'Wednesday 2027-01-20: will close, appointments to cancel: 0, free times to remove: 1', 'protected time isn''t counted as a free time to remove');

-- A session already started isn't announced as cancelled.
select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'open', '08:40', '10:05');
select pg_temp.fixture('10', '2027-01-14', '08:40', 'confirmed');
select pg_temp.fixture('11', '2027-01-14', '10:05', 'confirmed');
select pg_temp.at('2027-01-14 08:55');
select is(split_part(pg_temp.look('2027-01-14'), E'\n', 1), 'Thursday 2027-01-14: will close, appointments to cancel: 1, free times to remove: 0', 'looking at 08:55: only the appointment still to come is counted');

-- --- Called off after the cutoff (Codex #4 S6) ----------------------------------------------------------------------

-- Closed at 13:38 on Monday, 3 minutes after Wednesday's cutoff; she then moves
-- her hour to 18:00; the closure is called off. Wednesday stays closed for students.
select pg_temp.reset();
update private.config set testers_only = false;
select pg_temp.at('2027-01-11 13:38');
select is(pg_temp.close('2027-01-13'), 'Wednesday 2027-01-13: closed, appointments cancelled: 0', 'closed just after its cutoff');
set local role authenticated;
select is(pg_temp.call($$ select public.update_settings(gen_random_uuid(), null, '18:00', null) $$), 'done', 'her hour becomes 18:00');
reset role;
select is(pg_temp.reopen('2027-01-13'), 'Wednesday 2027-01-13: a school day again', 'the closure is called off');
select pg_temp.slots('2027-01-13', 'open', '08:40');
select set_config('test.slot', (select id::text from public.slots where date = '2027-01-13'), true);
set local role authenticated;
select pg_temp.sign_in('20');
select is(pg_temp.call($$ select public.book_slot(current_setting('test.slot')::uuid, 'sat', null, null, null, gen_random_uuid()) $$), 'day_closed', 'a student still can''t book it');
select pg_temp.sign_in('e5');
reset role;
select matches(pg_temp.closures(), 'Wed 13 closed Mon 11 13:35 list Mon 11 13:40', 'and its list keeps its hour');
-- Closed before any cutoff, her hour moved while it is closed, then called off: the hour in force (Nadim, Q3).
select pg_temp.reset();
update public.settings set cutoff_time = '13:35';
select is(pg_temp.close('2027-01-14'), 'Thursday 2027-01-14: closed, appointments cancelled: 0', 'closed well before its cutoff');
select pg_temp.at('2027-01-12 13:40');  -- (13:35 has passed)
set local role authenticated;
select is(pg_temp.call($$ select public.update_settings(gen_random_uuid(), null, '18:00', null) $$), 'done', 'her hour becomes 18:00 while the day is closed');
reset role;
select is(pg_temp.reopen('2027-01-14'), 'Thursday 2027-01-14: a school day again', 'then the closure is called off');
select pg_temp.slots('2027-01-14', 'open', '08:40');
select set_config('test.slot', (select id::text from public.slots where date = '2027-01-14'), true);
set local role authenticated;
select pg_temp.sign_in('20');
select is(pg_temp.call($$ select (public.book_slot(current_setting('test.slot')::uuid, 'sat', null, null, null, gen_random_uuid())) ->> 'status' $$), 'pending', 'it follows the hour in force: open until 18:00');
select pg_temp.sign_in('e5');
reset role;

-- A closed day taken out of the school year, then called off: still not a school day.
select pg_temp.reset();
select pg_temp.at('2027-06-14 10:00');
select is(pg_temp.close('2027-06-17'), 'Thursday 2027-06-17: closed, appointments cancelled: 0', 'a day closed in June');
update private.school_years set last_day = '2027-06-16' where name = '2026-2027';
select is(pg_temp.reopen('2027-06-17') || ' ' || private.is_school_day('2027-06-17'), 'Thursday 2027-06-17: no longer a closure false', 'called off once the year ends before it: not a school day');
set local session_replication_role = replica;
insert into public.slots (id, date, start_time, end_time, kind) values ('a4000000-0000-4000-8000-000000000002', '2027-06-17', '08:40', '09:05', 'open');
set local session_replication_role = origin;
set local role authenticated;
select is(pg_temp.call($$ select public.set_cell('2027-06-17', '10:05', 'open', gen_random_uuid()) $$), 'not_school_day', 'she can''t open a time');
select pg_temp.sign_in('20');
select is(pg_temp.call($$ select public.book_slot('a4000000-0000-4000-8000-000000000002', 'sat', null, null, null, gen_random_uuid()) $$), 'not_school_day', 'and nobody can book');
select pg_temp.sign_in('e5');
reset role;
update private.school_years set last_day = '2027-06-30' where name = '2026-2027';
update public.settings set cutoff_time = '13:35';

-- --- New bells: the copy leaves out the times that no longer exist (Codex #4 S8) ------------------------------------------

select pg_temp.reset();
select pg_temp.slots('2027-01-15', 'open', '08:40', '10:05');
select pg_temp.at('2027-01-16 10:00');
create temporary table old_bell as select * from private.slot_starts where slot_minutes = 25 and start_time = '08:40';
delete from private.slot_starts where slot_minutes = 25 and start_time = '08:40';
set local role authenticated;
select is(pg_temp.call($$ select public.copy_previous_week('2027-01-18', 'c4000000-0000-4000-8000-000000000010') $$), '1', 'a week copied after new bells: the times that still exist');
reset role;
select is(pg_temp.grid('2027-01-22'), '10:05 open', 'and only those');
insert into private.slot_starts select * from old_bell;

-- --- Who cancelled ------------------------------------------------------------------------------

select pg_temp.reset();
select pg_temp.slots('2027-01-14', 'open', '08:40');
select pg_temp.fixture('10', '2027-01-14', '08:40', 'confirmed');
select is(pg_temp.close('2027-01-14'), 'Thursday 2027-01-14: closed, appointments cancelled: 1', 'setup: an appointment the school cancelled');
select throws_ok($$ update public.bookings set cancelled_by = 'someone' where id = 'b2000000-0000-4000-8000-000000000010' $$, '23514', null, 'student, counselor or school, nothing else');
select throws_ok($$ update private.days_off set holiday = 'X' where day = '2027-02-09' $$, '23514', null, 'only a closure keeps a holiday''s name aside');
select throws_ok($$ update public.bookings set late_reason = 'malade' where id = 'b2000000-0000-4000-8000-000000000010' $$, '23514', null, 'the school gives no late-cancellation reason');

select * from finish();
rollback;
