-- A sudden school closure, or a holiday added after bookings (M1, Codex
-- checkpoint #4; docs/architecture.md 8.3 and 9, "Closures").
--
--   private.cancel_day(date, label, source)
--
-- One line in the SQL editor (docs/runbook.md, « The school closes suddenly »):
--   select private.cancel_day('2027-01-20');
-- and the calendar's own migrations (scripts/reference-data.mjs), for each new
-- day off. Never from the browser: it checks no account, only the database's
-- owner may run it.
--
-- Not here yet: the e-mails (M4, places marked below).

-- --- Who cancelled: the school, too ------------------------------------------------
-- A closure isn't the counselor's doing, and the student's screen must not say so
-- (rule 7).
alter table public.bookings drop constraint bookings_cancelled_by_check;
alter table public.bookings add constraint bookings_cancelled_by_check
  check (cancelled_by in ('student', 'counselor', 'school'));

-- --- Emptying a day, in one place ----------------------------------------------------
-- What « Annuler les rendez-vous de la journée » and a closure both do to day d:
--   1. past its cutoff, the day is settled first, so what is cancelled is what the
--      students saw (a request the cutoff accepted), and her list still goes out;
--   2. every appointment and request whose session hasn't started is cancelled
--      (one going on is kept whole, even at 50 minutes);
--   3. the open times left free are removed; protected time stays, or comes back.
-- Returns how many it cancelled. Run twice, it changes nothing the second time.
-- The caller holds the settings alone and the day's locks, has read the clock
-- after them, and has checked that the day isn't over (a past day would be
-- recorded as closed, and its list sent).
create function private.clear_day(d date, cancelled_by_whom text, cutoff time, at_moment timestamptz)
returns int
language plpgsql
volatile
set search_path = ''
as $$
declare
  now_local timestamp := at_moment at time zone 'Asia/Beirut';
  cancelled int;
begin
  if private.is_locked(d, now_local, cutoff) then
    perform private.settle_day(d, private.lock_moment(d, cutoff) at time zone 'Asia/Beirut', at_moment);
  end if;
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
  -- A time she had protected before a meeting is protected again.
  -- (If a copy made it count as protected, « Annuler » of that copy removes it.)
  update public.slots s set kind = 'protected', copy_batch = s.before_meeting_batch
   where s.date = d
     and s.before_meeting = 'protected'
     and not exists (select 1 from public.slot_holds h where h.slot_id = s.id);
  delete from public.slots s
   where s.date = d
     and s.kind = 'open'
     and not exists (select 1 from public.slot_holds h where h.slot_id = s.id);
  return cancelled;
end
$$;

-- --- « Annuler les rendez-vous de la journée » --------------------------------------------
-- The function of 20261223000000, its steps now in private.clear_day. The day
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
  perform private.clear_day(p_date, 'counselor', cutoff, now_moment);
end
$$;

-- --- The school closes, or a holiday is added -----------------------------------------------
-- Makes p_date a day off and empties it (private.clear_day), in one transaction.
-- p_label: what both screens will show for that day, 1 to 80 characters.
-- p_source: 'closure' (the runbook line) or 'calendar' (the generated
-- migration). A calendar import never touches a closure, so a closure takes
-- over a holiday already on that date: if the holiday moves later, the day stays
-- closed.
-- Answers, for whoever runs the line:
--   closed, appointments cancelled: N
--   already_off        a holiday or a closure already: nothing to cancel (a
--                      closure is written over it, with the new label)
--   not_a_school_day   a closure on a weekend or outside the school year:
--                      nothing is written (a range of dates may hold some)
-- Errors: bad_request, label_invalid, day_past (a closure on a day gone by: a
-- wrong date), no_school_year (a calendar day outside every year).
create function private.cancel_day(
  p_date   date,
  p_label  text default 'Fermeture exceptionnelle',
  p_source text default 'closure')
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  new_label  text := private.trim_text(p_label);
  year_name  text;
  cutoff     time;
  now_moment timestamptz;
  today      date;
  cancelled  int := 0;
begin
  if p_date is null or p_date not between '2000-01-03' and '2100-01-01'
     or p_source is null or p_source not in ('closure', 'calendar') then
    raise exception 'bad_request';
  end if;
  if not coalesce(private.is_clean_text(new_label, 80), false) then
    raise exception 'label_invalid';
  end if;
  perform private.lock_settings_alone();
  select t.cutoff_time into cutoff from public.settings t where t.id;
  perform private.lock_days(p_date, p_date);
  now_moment := private.now_moment();
  today := (now_moment at time zone 'Asia/Beirut')::date;

  if p_source = 'calendar' then
    select y.name into year_name from private.school_years y where p_date between y.first_day and y.last_day;
    if year_name is null then
      raise exception 'no_school_year';
    end if;
  elsif p_date < today then
    raise exception 'day_past';
  end if;

  if exists (select 1 from private.days_off o where o.day = p_date) then
    if p_source = 'closure' then
      update private.days_off o set label = new_label, source = 'closure', school_year = null where o.day = p_date;
    end if;
    return 'already_off';
  end if;
  if p_source = 'closure' and not private.is_school_day(p_date) then
    return 'not_a_school_day';
  end if;

  -- Emptied before it becomes a day off: past its cutoff, it is recorded as
  -- closed while it still is a school day, so her list goes out whether or not
  -- the timed job had already recorded it. A calendar day gone by is only
  -- written down.
  if p_date >= today then
    cancelled := private.clear_day(p_date, 'school', cutoff, now_moment);
  end if;
  insert into private.days_off (day, label, source, school_year)
  values (p_date, new_label, p_source, year_name);
  -- (M4: one line to the counselor here, only if something was cancelled or her
  -- list for that day has already gone.)
  return 'closed, appointments cancelled: ' || cancelled;
end
$$;

-- Postgres lets everyone run a new function; these are for the database itself.
revoke execute on function
  private.clear_day(date, text, time, timestamptz),
  private.cancel_day(date, text, text)
  from public, anon, authenticated, service_role;
