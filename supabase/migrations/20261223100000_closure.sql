-- A sudden school closure, or a holiday added after bookings (M1, Codex
-- checkpoint #4; docs/architecture.md 8.3 and 9, "Closures").
--
--   private.preview_closure(first day, days, label)     look first: changes nothing, and
--                                                       gives the exact line to run
--   private.close_days(first day, days, code, label)    that line: the days are off, and emptied
--   private.reopen_closure(number)                      the closure is called off
--   private.add_holiday(day, label, year)               the same for a holiday, for the calendar's
--                                                       own migrations (scripts/reference-data.mjs)
--
-- By hand, in the SQL editor: docs/runbook.md, « The school closes suddenly ».
-- Never from the browser: they check no account, only the database's owner may
-- run them.
--
-- Not here yet: the e-mails (M4, places marked below).

-- --- Who cancelled: the school, too ------------------------------------------------
-- A closure isn't the counselor's doing, and the student's screen must not say so
-- (rule 7).
alter table public.bookings drop constraint bookings_cancelled_by_check;
alter table public.bookings add constraint bookings_cancelled_by_check
  check (cancelled_by in ('student', 'counselor', 'school'));

-- --- Emptying a day, in one place ----------------------------------------------------
-- Settles day d if it has closed for students: what the timed job (M4) does, for
-- whoever acts before it has run.
create function private.settle_if_closed(d date, cutoff time, at_moment timestamptz)
returns void
language plpgsql
volatile
set search_path = ''
as $$
begin
  if private.is_locked(d, at_moment at time zone 'Asia/Beirut', cutoff) then
    perform private.settle_day(d, private.lock_moment(d, cutoff) at time zone 'Asia/Beirut', at_moment);
  end if;
end
$$;

-- Removes the free times of day d. A time she had protected before a meeting is
-- protected again. (If a copy made it count as protected, « Annuler » of that
-- copy removes it.)
create function private.remove_free_times(d date)
returns void
language plpgsql
volatile
set search_path = ''
as $$
begin
  update public.slots s set kind = 'protected', copy_batch = s.before_meeting_batch
   where s.date = d
     and s.before_meeting = 'protected'
     and not exists (select 1 from public.slot_holds h where h.slot_id = s.id);
  delete from public.slots s
   where s.date = d
     and s.kind = 'open'
     and not exists (select 1 from public.slot_holds h where h.slot_id = s.id);
end
$$;

-- What « Annuler les rendez-vous de la journée », a closure and a new holiday all
-- do to day d:
--   1. every appointment and request whose session hasn't started is cancelled
--      (one going on is kept whole, even at 50 minutes);
--   2. the open times left free are removed; protected time stays, or comes back.
-- Past its cutoff, the day must have been settled just before, so that what is
-- cancelled is what the students saw (a request the cutoff accepted), and her
-- list still goes out.
-- Returns how many it cancelled. Run twice, it changes nothing the second time.
-- The caller holds the settings alone and the day's locks, has read the clock
-- after them, and has checked that the day isn't over (a past day would be
-- recorded as closed, and its list sent).
create function private.clear_day(d date, cancelled_by_whom text, at_moment timestamptz)
returns int
language plpgsql
volatile
set search_path = ''
as $$
declare
  now_local timestamp := at_moment at time zone 'Asia/Beirut';
  cancelled int;
begin
  -- (Their holds go in the same statement: trigger bookings_free_holds.)
  update public.bookings b
     set status = 'cancelled',
         cancelled_by = cancelled_by_whom,
         long_status = case when b.long_status = 'requested' then 'dropped' else b.long_status end,
         updated_at = at_moment
   where b.date = d
     and b.status in ('pending', 'confirmed')
     and b.date + b.start_time > now_local;
  get diagnostics cancelled = row_count;
  -- (M4: queue the kind « annulé » e-mail for each here, none for a meeting
  -- given in person, and remove their reminders and any confirmation that
  -- settle_day has just queued.)
  perform private.remove_free_times(d);
  return cancelled;
end
$$;

-- --- « Annuler les rendez-vous de la journée » --------------------------------------------
-- The function of 20261223000000, its steps now in
-- private.settle_if_closed and private.clear_day. The day
-- isn't a holiday: she can open it again.
-- p_request_id: one per click; a retry changes nothing, even if the day was
-- opened and booked again since.
-- Errors: not_signed_in, not_counselor, bad_request, day_past.
create or replace function public.cancel_day(p_date date, p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  cutoff     time;
  now_moment timestamptz;
begin
  perform private.require_counselor();
  if p_date is null or p_date not between '2000-01-03' and '2100-01-01' or p_request_id is null then
    raise exception 'bad_request';
  end if;
  perform private.lock_settings_alone();
  select t.cutoff_time into cutoff from public.settings t where t.id;
  perform private.lock_days(p_date, p_date);
  perform private.recheck_counselor();
  now_moment := private.now_moment();

  -- Before « day_past », so a late retry isn't refused.
  if not private.is_new_grid_request(p_request_id, p_date, 'cancel_day', now_moment) then
    return;
  end if;
  if p_date < (now_moment at time zone 'Asia/Beirut')::date then
    raise exception 'day_past';
  end if;
  perform private.settle_if_closed(p_date, cutoff, now_moment);
  perform private.clear_day(p_date, 'counselor', now_moment);
end
$$;

-- --- What closes a day ---------------------------------------------------------------------
-- A day can be closed for several reasons at once: two closures, or a closure on
-- a holiday. Calling one off must not reopen a day another one still closes
-- (Codex #4 B2), so each closure has a number and remembers its days here.
-- private.days_off keeps its one row per date, what everything else reads.
-- The names a closure can have (Nadim, 2026-12-23). Students read them, so nobody
-- types one: no person's name, no private reason. A new name: a migration that
-- replaces this function.
create function private.is_closure_name(name text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select name in ('Fermeture exceptionnelle', 'Grève', 'Intempéries')
$$;

create sequence private.closure_numbers;
create table private.closures (
  closure    bigint not null,
  day        date not null,
  label      text check (private.is_closure_name(label)),  -- only if someone chose one
  created_at timestamptz not null,
  primary key (closure, day)
);
create index closures_day on private.closures (day);
alter table private.closures enable row level security;
revoke all on table private.closures from public, anon, authenticated, service_role;
revoke all on sequence private.closure_numbers from public, anon, authenticated, service_role;

-- A closure takes over a holiday on the same date: otherwise, if the holiday
-- moves later, the import would reopen a day the school is closed. The holiday's
-- name is kept here, so that calling the closure off gives the holiday back.
-- The import keeps it up to date (scripts/reference-data.mjs).
alter table private.days_off add column holiday text
  check (length(btrim(holiday)) between 1 and 80);
alter table private.days_off add constraint days_off_holiday
  check (holiday is null or source = 'closure');

-- What both screens show for a closed day: the last name someone chose, else the
-- holiday's, else the usual words.
create function private.closure_label(d date, holiday text)
returns text
language sql
stable
set search_path = ''
as $$
  select coalesce(
           (select c.label from private.closures c where c.day = d and c.label is not null order by c.closure desc limit 1),
           holiday,
           'Fermeture exceptionnelle')
$$;

-- --- The school closes ------------------------------------------------------------------------

-- What a closure would do to each day, for the two functions below:
--   'closes'   a school day: it becomes a day off, its appointments are cancelled
--   'holiday'  a weekday already off: nothing to cancel, it stays off if the holiday moves
--   'closed'   already closed: nothing to cancel, it now has one more reason to be
--   'none'     a weekend, or outside the school year: nothing is written
create function private.closure_days(first_day date, days int)
returns table (day date, effect text)
language sql
stable
set search_path = ''
as $$
  select d.day,
         case
           when extract(isodow from d.day) > 5
             or not exists (select 1 from private.school_years y where d.day between y.first_day and y.last_day) then 'none'
           when o.source = 'calendar' then 'holiday'
           when o.source = 'closure' then 'closed'
           else 'closes'
         end
    from (select first_day + n as day from generate_series(0, days - 1) n) d
    left join private.days_off o on o.day = d.day
   order by d.day
$$;

-- What was looked at, in 8 characters: today, the days, what happens to each, the
-- name, and which meetings given in person would be cancelled. Those students
-- have no address here, so nobody but the counselor can tell them: the line is
-- refused if one was added since (Codex #4 B5). An appointment booked online
-- meanwhile doesn't refuse it: its student gets the e-mail like the others (M4).
-- And how many closures were made so far: the next one voids every line given
-- before it, so a line never runs twice, even once its closure is called off
-- (Codex #4, second pass, S1).
create function private.closure_code(first_day date, days int, label text, now_local timestamp)
returns text
language sql
stable
set search_path = ''
as $$
  select left(md5(concat_ws('|', (select n.last_value || ' ' || n.is_called from private.closure_numbers n), now_local::date, first_day, days, coalesce('=' || label, '-'),
           (select string_agg(c.effect, ',' order by c.day) from private.closure_days(first_day, days) c),
           (select string_agg(b.id::text, ',' order by b.id) from public.bookings b
             where b.source = 'in_person' and b.status = 'confirmed'
               and b.date between first_day and first_day + days - 1
               and b.date + b.start_time > now_local))), 8)
$$;

-- The checks both share. Returns the name, trimmed (null: none chosen).
-- Errors: bad_request (no date, or not 1 to 60 days), label_invalid (not a name of the
-- list), day_past.
create function private.check_closure(first_day date, days int, label text, now_local timestamp)
returns text
language plpgsql
stable
set search_path = ''
as $$
declare
  new_label text := private.trim_text(label);
begin
  if first_day is null or first_day not between '2000-01-03' and '2100-01-01'
     or days is null or days not between 1 and 60 then
    raise exception 'bad_request';
  end if;
  if label is not null and not coalesce(private.is_closure_name(new_label), false) then
    raise exception 'label_invalid';
  end if;
  if first_day < now_local::date then
    raise exception 'day_past';
  end if;
  return new_label;
end
$$;

-- Look first. Changes nothing. One line per day, the weekday first (a date typed
-- in another order is read as another day), then the line to run:
--   Wednesday 2027-01-20: will close, appointments to cancel: 3 (given in person: 1), free times to remove: 5
--   Tuesday 2027-02-09: a holiday (Saint Maron), will stay closed even if it moves
--   Thursday 2027-01-21: already closed
--   Saturday 2027-01-16: not a school day, nothing to do
--   To close, run: select private.close_days('2027-01-20', 1, '3f9a1c2e');
create function private.preview_closure(first_day date, days int default 1, label text default null)
returns setof text
language plpgsql
stable
set search_path = ''
as $$
declare
  now_local timestamp := private.now_local();
  new_label text := private.check_closure(first_day, days, label, now_local);
begin
  return query
  select to_char(c.day, 'FMDay YYYY-MM-DD') || ': ' || case c.effect
           when 'closes' then
             'will close, appointments to cancel: ' || count(b.id)
             || case when count(b.id) filter (where b.source = 'in_person') > 0
                     then ' (given in person: ' || count(b.id) filter (where b.source = 'in_person') || ')' else '' end
             || ', free times to remove: ' || (select count(*) from public.slots s where s.date = c.day and s.kind = 'open' and s.before_meeting is distinct from 'protected'
                                                  and not exists (select 1 from public.slot_holds h where h.slot_id = s.id))
           when 'holiday' then
             'a holiday (' || (select o.label from private.days_off o where o.day = c.day) || '), will stay closed even if it moves'
           when 'closed' then 'already closed'
           else 'not a school day, nothing to do'
         end
    from private.closure_days(first_day, days) c
    left join public.bookings b on b.date = c.day and b.status in ('pending', 'confirmed') and b.date + b.start_time > now_local
   group by c.day, c.effect
   order by c.day;
  if exists (select 1 from private.closure_days(first_day, days) c where c.effect <> 'none') then
    return next format('To close, run: select private.close_days(%L, %s, %L%s);', first_day, days,
                       private.closure_code(first_day, days, new_label, now_local),
                       case when new_label is not null then ', ' || quote_literal(new_label) else '' end);
  end if;
end
$$;

-- Closes the days that were looked at, all or none. p_code comes from
-- private.preview_closure. Answers, one line per day, then the closure's number:
--   Wednesday 2027-01-20: closed, appointments cancelled: 3
--   Tuesday 2027-02-09: a holiday (Saint Maron), now a closure too
--   Thursday 2027-01-21: already closed
--   Saturday 2027-01-16: not a school day, nothing done
--   Closure number 4. To call it off: select private.reopen_closure(4);
-- Errors: bad_request, label_invalid, day_past, preview_changed (other dates than
-- those looked at, another day, a meeting in person or a closure added since: look again).
create function private.close_days(p_first_day date, p_days int, p_code text, p_label text default null)
returns setof text
language plpgsql
volatile
set search_path = ''
as $$
declare
  new_label  text;
  cutoff     time;
  now_moment timestamptz;
  now_local  timestamp;
  number     bigint;
  c          record;
  day_name   text;
  cancelled  int;
begin
  perform private.check_closure(p_first_day, p_days, p_label, private.now_local());  -- (before the locks: a bad date locks nothing)
  perform private.lock_settings_alone();
  select t.cutoff_time into cutoff from public.settings t where t.id;
  perform private.lock_days(p_first_day, p_first_day + p_days - 1);
  now_moment := private.now_moment();
  now_local := now_moment at time zone 'Asia/Beirut';
  new_label := private.check_closure(p_first_day, p_days, p_label, now_local);
  if p_code is distinct from private.closure_code(p_first_day, p_days, new_label, now_local) then
    raise exception 'preview_changed';
  end if;

  for c in select * from private.closure_days(p_first_day, p_days) loop
    day_name := to_char(c.day, 'FMDay YYYY-MM-DD') || ': ';
    if c.effect = 'none' then
      return next day_name || 'not a school day, nothing done';
      continue;
    end if;
    number := coalesce(number, nextval('private.closure_numbers'));
    insert into private.closures (closure, day, label, created_at) values (number, c.day, new_label, now_moment);
    if c.effect = 'closes' then
      -- Emptied before it becomes a day off: past its cutoff, it is recorded as
      -- closed while it still is a school day, so her list goes out whether or
      -- not the timed job had already recorded it.
      perform private.settle_if_closed(c.day, cutoff, now_moment);
      cancelled := private.clear_day(c.day, 'school', now_moment);
      insert into private.days_off (day, label, source) values (c.day, private.closure_label(c.day, null), 'closure');
      -- (M4: one line to the counselor here, only if something was cancelled or
      -- her list for that day has already gone.)
      return next day_name || 'closed, appointments cancelled: ' || cancelled;
    elsif c.effect = 'holiday' then
      return next day_name || 'a holiday (' || (select o.label from private.days_off o where o.day = c.day) || '), now a closure too';
      update private.days_off o
         set source = 'closure', school_year = null, holiday = o.label, label = private.closure_label(o.day, o.label)
       where o.day = c.day;
    else
      update private.days_off o set label = private.closure_label(o.day, o.holiday) where o.day = c.day;
      return next day_name || 'already closed';
    end if;
  end loop;
  if number is not null then
    return next format('Closure number %s. To call it off: select private.reopen_closure(%s);', number, number);
  end if;
end
$$;

-- The closure is called off, or it was the wrong day: every day of closure
-- p_closure still to come. A day another closure covers stays closed, a holiday
-- is a holiday again. The appointments stay cancelled, and the times she had
-- open stay closed. Answers:
--   Wednesday 2027-01-20: a school day again
--   Thursday 2027-01-21: still closed (closure 3)
--   Tuesday 2027-02-09: a holiday again (Saint Maron)
--   Monday 2027-01-18: gone by, left as it is
--   No closure number 9, nothing done
create function private.reopen_closure(p_closure bigint)
returns setof text
language plpgsql
volatile
set search_path = ''
as $$
declare
  c         record;
  day_off   private.days_off%rowtype;
  day_name  text;
  others    text;
  year_name text;
  today     date;
begin
  perform private.lock_settings_alone();
  today := private.now_local()::date;
  for c in select x.day from private.closures x where x.closure = p_closure order by x.day loop
    day_name := to_char(c.day, 'FMDay YYYY-MM-DD') || ': ';
    if c.day < today then
      return next day_name || 'gone by, left as it is';
      continue;
    end if;
    delete from private.closures x where x.closure = p_closure and x.day = c.day;
    select * into day_off from private.days_off o where o.day = c.day;
    select string_agg(x.closure::text, ', ' order by x.closure) into others from private.closures x where x.day = c.day;
    select y.name into year_name from private.school_years y where c.day between y.first_day and y.last_day;
    if others is not null then
      update private.days_off o set label = private.closure_label(o.day, o.holiday) where o.day = c.day;
      return next day_name || 'still closed (closure ' || others || ')';
    elsif day_off.holiday is not null and year_name is not null then
      update private.days_off o
         set source = 'calendar', label = o.holiday, school_year = year_name, holiday = null
       where o.day = c.day;
      return next day_name || 'a holiday again (' || day_off.holiday || ')';
    else
      delete from private.days_off o where o.day = c.day;
      return next day_name || case when private.is_school_day(c.day) then 'a school day again' else 'no longer a closure' end;
    end if;
  end loop;
  if not found then
    return next format('No closure number %s, nothing done', coalesce(p_closure::text, '(empty)'));
  end if;
end
$$;

-- --- The calendar changes -----------------------------------------------------------------------

-- The first thing an import does: the days already closed for students (today and
-- the next two at most) are settled under the calendar they closed with. Later,
-- a day taken out of the school year would be forgotten and could reopen (Codex
-- #4 B1), and a holiday of a year just added would pass for a school day and get
-- a list (B3).
-- Returns the import's own moment, read once the locks are held: the import goes
-- on with it, so that nothing is decided on two sides of a cutoff (Codex #4,
-- second pass, B1).
create function private.settle_before_import()
returns timestamptz
language plpgsql
volatile
set search_path = ''
as $$
declare
  cutoff     time;
  today      date;
  now_moment timestamptz;
begin
  perform private.lock_settings_alone();
  select t.cutoff_time into cutoff from public.settings t where t.id;
  -- One day more than needed, in case midnight passes while waiting (as in
  -- update_settings).
  today := private.now_local()::date;
  perform private.lock_days(today, today + 3);
  now_moment := private.now_moment();
  today := (now_moment at time zone 'Asia/Beirut')::date;
  for i in 0 .. 2 loop
    perform private.settle_if_closed(today + i, cutoff, now_moment);
  end loop;
  return now_moment;
end
$$;

-- A new day off from the calendar, in its own school year: emptied like a closure.
-- Only for the import: p_moment is what private.settle_before_import gave it. A
-- day gone by is only written down.
-- It never cancels a meeting given in person: nobody looked at it first, and the
-- app has no address for that student. The day is closed by hand first
-- (docs/runbook.md, « The calendar changes »), then the import goes through.
-- Errors: bad_request, label_invalid, no_school_year (not a day of that year),
-- holiday_has_meetings (the day is in the detail).
create function private.add_holiday(p_day date, p_label text, p_school_year text, p_moment timestamptz)
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  now_local timestamp := p_moment at time zone 'Asia/Beirut';
  cancelled int := 0;
begin
  if p_day is null or p_moment is null then
    raise exception 'bad_request';
  end if;
  if not coalesce(private.is_clean_text(p_label, 80), false) then
    raise exception 'label_invalid';
  end if;
  if not exists (select 1 from private.school_years y where y.name = p_school_year and p_day between y.first_day and y.last_day) then
    raise exception 'no_school_year';
  end if;
  perform private.lock_settings_alone();
  perform private.lock_days(p_day, p_day);
  if p_day >= now_local::date then
    if exists (select 1 from public.bookings b
                where b.date = p_day and b.source = 'in_person' and b.status = 'confirmed' and b.date + b.start_time > now_local) then
      raise exception 'holiday_has_meetings' using detail = to_char(p_day, 'FMDay YYYY-MM-DD');
    end if;
    cancelled := private.clear_day(p_day, 'school', p_moment);
  end if;
  insert into private.days_off (day, label, source, school_year) values (p_day, p_label, 'calendar', p_school_year);
  return to_char(p_day, 'FMDay YYYY-MM-DD') || ': a holiday, appointments cancelled: ' || cancelled;
end
$$;

-- A school year is called by its two years, and nothing else. The name is what
-- students' classes and timetables refer to: renamed, every student could choose
-- a class again (Codex #4, second pass, B2). The two years follow each other: a
-- typo in the last day would otherwise change the name too.
alter table private.school_years add constraint school_years_name
  check (extract(year from last_day) = extract(year from first_day) + 1
         and name = extract(year from first_day)::int || '-' || extract(year from last_day)::int);

-- --- What the counselor reads: the meetings in person the school cancelled ---------------------------
-- Nobody else can tell those students: the app has no address for them (Codex #4
-- B5). The function of 20261222100000 with that one line more. Each comes with
-- its status, « cancelled »: her screen (M3) must show it as such.
create or replace function public.counselor_bookings(p_from date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  now_local timestamp;
  cutoff    time;
begin
  perform private.require_counselor();
  now_local := private.now_local();
  select t.cutoff_time into cutoff from public.settings t where t.id;
  return (
    select coalesce(jsonb_agg(private.counselor_booking_answer(b, now_local, cutoff)
                              order by b.date, b.start_time, b.created_at), '[]'::jsonb)
      from public.bookings b
     where b.date >= coalesce(p_from, now_local::date)
       and (b.status in ('pending', 'confirmed') or b.late_reason is not null
            or (b.source = 'in_person' and b.cancelled_by = 'school')));
end
$$;

-- --- « Copier la semaine précédente », after new bells ------------------------------------------------
-- The function of 20261223000000 with one line more: a time that no longer exists
-- on the bell grid is left out, instead of refusing the whole copy (Codex #4 S8).
create or replace function public.copy_previous_week(p_week_start date, p_batch_id uuid)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  now_moment  timestamptz;
  today       date;
  week_length interval;
begin
  perform private.require_counselor();
  if p_week_start is null or p_week_start not between '2000-01-03' and '2100-01-01' or p_week_start <> private.week_start(p_week_start)
     or p_batch_id is null then
    raise exception 'bad_request';
  end if;
  perform 1 from public.settings where id for share;
  -- Last week's days too: it is read twice below, and must not change in between
  -- (Codex #4 S1).
  perform private.lock_days(p_week_start - 7, p_week_start + 6);
  perform pg_advisory_xact_lock(1, p_week_start - date '2000-01-03');  -- the week lock (slots_guard)
  perform private.recheck_counselor();
  now_moment := private.now_moment();
  today := (now_moment at time zone 'Asia/Beirut')::date;
  if private.is_new_grid_request(p_batch_id, p_week_start, 'copy_previous_week', now_moment) then
    if p_week_start + 6 < today then
      raise exception 'day_past';
    end if;
    select s.end_time - s.start_time into week_length
      from public.slots s where s.date between p_week_start and p_week_start + 6 limit 1;
    insert into public.slots (date, start_time, end_time, kind, copy_batch, created_at)
    select s.date + 7, s.start_time, s.end_time, coalesce(s.before_meeting, s.kind), p_batch_id, now_moment
      from public.slots s
     where s.date between p_week_start - 7 and p_week_start - 1
       and s.date + 7 >= today
       and private.is_school_day(s.date + 7)
       and (week_length is null or s.end_time - s.start_time = week_length)
       and s.before_meeting is distinct from 'closed'
       and exists (select 1 from private.slot_starts g
                    where g.start_time = s.start_time and s.start_time + g.slot_minutes * interval '1 minute' = s.end_time)
       and not exists (select 1 from public.slots o where o.date = s.date + 7 and o.start_time = s.start_time);
    -- A time there only because she recorded a meeting before copying: it now
    -- counts as what she had last week, else the next copies would lose it.
    -- Marked with this copy, so that « Annuler » takes it back.
    update public.slots s
       set before_meeting = case when l.kind = 'protected' then l.kind else l.before_meeting end,
           before_meeting_batch = p_batch_id
      from public.slots l
     where s.date between greatest(p_week_start, today) and p_week_start + 6
       and s.before_meeting = 'closed'
       and l.before_meeting is distinct from 'closed'
       and l.date = s.date - 7 and l.start_time = s.start_time and l.end_time = s.end_time;
  end if;
  return (select count(*)::int from public.slots s where s.copy_batch = p_batch_id);
end
$$;

-- Postgres lets everyone run a new function; these are for the database itself.
revoke execute on function
  private.is_closure_name(text),
  private.settle_if_closed(date, time, timestamptz),
  private.remove_free_times(date),
  private.clear_day(date, text, timestamptz),
  private.closure_label(date, text),
  private.closure_days(date, int),
  private.closure_code(date, int, text, timestamp),
  private.check_closure(date, int, text, timestamp),
  private.preview_closure(date, int, text),
  private.close_days(date, int, text, text),
  private.reopen_closure(bigint),
  private.settle_before_import(),
  private.add_holiday(date, text, text, timestamptz)
  from public, anon, authenticated, service_role;
