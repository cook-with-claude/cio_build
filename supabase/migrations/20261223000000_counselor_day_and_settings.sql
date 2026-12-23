-- The rest of her actions (M1, Codex checkpoint #4; docs/architecture.md 7.3,
-- 7.5, 8 and 8.2).
--
--   public.add_in_person_booking(date, start, name, topic, request)
--                                     « Ajouter un rendez-vous »
--   public.copy_previous_week(monday, batch)   « Copier la semaine précédente »
--   public.undo_copy(batch)                    and its « Annuler »
--   public.update_settings(request, slot_minutes, cutoff_time, approval_mode)
--   public.cancel_day(date, request)  « Annuler les rendez-vous de la journée »
--
-- They follow the pattern of her first actions (20261222100000): who is
-- calling -> the request makes sense -> the locks, always in the same order
-- (settings -> the days, by date -> bookings -> slots -> their holds -> the week
-- -> her own account's line) -> who is calling, again -> the clock, once -> the
-- rules -> the writes. A refusal is a fixed error code (architecture 7.4), never
-- a table constraint's own message.
--
-- update_settings and cancel_day take the settings for themselves
-- (private.lock_settings_alone): every function that changes a booking or a slot
-- shares that row, so these two run alone. No booking can slip in between
-- « find the day's bookings » and « remove the free times ».
--
-- Also here, from Codex's review of this step (2026-12-23): cancel_booking,
-- is_clean_text and clean_name again, each with a small change, and a guard on
-- the school calendar.
--
-- Not here yet: a sudden closure (private.cancel_day, architecture 9), the
-- e-mails (M4, places marked below), her calendar's busy times (M4b).

-- --- Helpers (private: never callable from the browser) --------------------------

-- The settings, for an action that must run alone. A lock on the table and not
-- on its row (« for update »): the others share the row, and Postgres goes on
-- letting new ones share it while someone waits for it alone, so a script
-- sending bookings in a loop could keep her from cancelling a day. On the
-- table, whoever comes after her waits behind her (security audit, 2026-12-23).
-- Reading the settings is never blocked. Always the first lock taken.
create function private.lock_settings_alone()
returns void
language plpgsql
volatile
set search_path = ''
as $$
begin
  lock table public.settings in exclusive mode;
end
$$;

-- The locks of an action on several days: each day, in date order, then every
-- booking, slot and hold of those days.
create function private.lock_days(first_day date, last_day date)
returns void
language plpgsql
volatile
set search_path = ''
as $$
begin
  for i in 0 .. last_day - first_day loop
    perform private.lock_day(first_day + i);
  end loop;
  perform 1 from public.bookings b where b.date between first_day and last_day order by b.id for update;
  perform 1 from public.slots s where s.date between first_day and last_day order by s.id for update;
  perform 1 from public.slot_holds h
   where h.slot_id in (select s.id from public.slots s where s.date between first_day and last_day)
   order by h.slot_id
     for update;
end
$$;

-- Every action of hers that carries a click's id keeps it in
-- private.grid_requests, whole-day cancellations included: one list, so an id
-- already used for anything else is always refused (Codex #4 S2). The separate
-- table planned for those is dropped; nothing ever wrote in it.
drop table private.day_cancellations;

-- Her settings have no day, so a click on them is kept with an empty one. Same
-- function as before, except that two empty days match, and that it never
-- waits unnoticed (Codex #4 B1): the caller has already read the clock. Two
-- actions sharing an id on different days don't share a day lock, so the
-- second would wait here for the first; if the first then failed, it would go
-- on with an old clock (a meeting recorded after its start). The lock (3, id)
-- shows that wait: whoever had to wait is a bug in the app, never a new click.
-- (A real retry is on the same days: it waited for them before the clock. Only
-- if the first call failed and is a fraction of a millisecond from having
-- released everything could it be refused here too; nothing is written then.)
alter table private.grid_requests alter column day drop not null;
alter table private.grid_requests add constraint grid_requests_day
  check (day is not null or action like 'update\_settings %');

create or replace function private.is_new_grid_request(request uuid, d date, asked text, at_moment timestamptz)
returns boolean
language plpgsql
volatile
set search_path = ''
as $$
declare
  waited boolean := not pg_try_advisory_xact_lock(3, hashtext(request::text));
begin
  if waited then
    perform pg_advisory_xact_lock(3, hashtext(request::text));
  end if;
  insert into private.grid_requests (request_id, day, action, created_at)
  values (request, d, asked, at_moment)
  on conflict (request_id) do nothing;
  if found then
    if waited then
      raise exception 'bad_request';
    end if;
    return true;
  end if;
  if not exists (select 1 from private.grid_requests r
                  where r.request_id = request and r.day is not distinct from d and r.action = asked) then
    raise exception 'bad_request';
  end if;
  return false;
end
$$;

-- Settles day d, which has closed for students (or closes now): the one place
-- where it is written down (architecture 9). Used by update_settings and
-- cancel_day, and by the timed job once it exists (M4).
--   - the day is recorded as closed at p_closed_at, its « Liste définitive » due
--     5 minutes later. A day already recorded keeps its times. Only a day that
--     has a list: a school day, or a day off that still holds an appointment
--     (the list follows this table, so a Saturday must not be in it);
--   - her requests still waiting are accepted, at their normal length;
--   - every longer time still waiting is declined, on confirmed bookings too.
-- Run twice, it changes nothing the second time. The caller checks that the day
-- is closed, and holds the settings lock.
create function private.settle_day(d date, p_closed_at timestamptz, at_moment timestamptz)
returns void
language plpgsql
volatile
set search_path = ''
as $$
begin
  perform private.lock_day(d);
  insert into private.days_closed (day, closed_at, list_due_at)
  select d, p_closed_at, p_closed_at + interval '5 minutes'
   where private.is_school_day(d)
      or exists (select 1 from public.bookings b where b.date = d and b.status in ('pending', 'confirmed'))
  on conflict (day) do nothing;
  update public.bookings b
     set status = 'confirmed',
         auto_accepted = b.auto_accepted or b.status = 'pending',
         long_status = case when b.long_status = 'requested' then 'dropped' else b.long_status end,
         updated_at = at_moment
   where b.date = d
     and (b.status = 'pending' or (b.status = 'confirmed' and b.long_status = 'requested'));
  -- (M4: queue the normal confirmation here, one for each request accepted;
  -- none for a longer time declined.)
end
$$;

-- A day can't stop being a school day (a closure, a holiday that moves, a school
-- year made shorter) while an appointment or a request is still to come on it
-- (Codex #4 B3): the student would go on seeing « confirmé » for a day the
-- school is closed, and settle_day would accept a waiting request there.
-- Whoever changes the calendar cancels those bookings in the same transaction
-- (private.cancel_day, architecture 9, not built yet); checked at commit, so in
-- either order. The settings lock makes it wait for a booking under way.
-- (Owner's rights, as for every check made at commit: 20261220000000.)
create function private.calendar_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  now_local timestamp;
begin
  perform private.lock_settings_alone();
  now_local := private.now_local();
  if exists (select 1 from public.bookings b
              where b.date >= now_local::date
                and b.date + b.start_time > now_local
                and b.status in ('pending', 'confirmed')
                and not private.is_school_day(b.date)) then
    raise exception 'day_off_has_bookings';
  end if;
  return null;
end
$$;
create constraint trigger calendar_guard
  after insert or update of day on private.days_off
  deferrable initially deferred
  for each row execute function private.calendar_guard();
create constraint trigger calendar_guard
  after update of first_day, last_day or delete on private.school_years
  deferrable initially deferred
  for each row execute function private.calendar_guard();

-- Recording a meeting opens the time it is on, even one she had closed or
-- protected. The slot remembers what it was, so that « Copier la semaine
-- précédente » gives back what she had chosen, and never offers online a time
-- she hasn't opened herself (even once the meeting is cancelled). Null: she
-- opened it. Choosing something else for that time forgets it.
-- before_meeting_batch: the copy that replaced « closed » by what she had last
-- week (copy_previous_week); « Annuler » of that copy puts « closed » back
-- (Codex #4 B2).
alter table public.slots add column before_meeting text
  check (before_meeting in ('closed', 'protected'));
alter table public.slots add column before_meeting_batch uuid;
alter table public.slots add constraint slots_before_meeting
  check ((before_meeting is null and before_meeting_batch is null) or kind = 'open');

create function private.slots_forget_before_meeting()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.before_meeting := null;
  new.before_meeting_batch := null;
  return new;
end
$$;
create trigger slots_forget_before_meeting
  before update of kind on public.slots
  for each row when (old.kind = 'open' and new.kind <> 'open')
  execute function private.slots_forget_before_meeting();

-- --- « Ajouter un rendez-vous » ---------------------------------------------------------
-- She records a meeting she gives face to face, so nobody books that time
-- online. Any time with no appointment, from now on: a closed one gets a slot,
-- a protected one becomes open, and a confirmed booking with no account goes on
-- it. The students' rules (cutoff, same week, horizon, level, one booking,
-- approval) don't apply: she decides in person. School days, the bell grid,
-- lunch and the week's slot length do.
-- p_name (optional): 1 to 40 characters, no hidden ones. p_topic (optional): any
-- topic of any level except « Autre », which would need words (rule 2).
-- p_request_id: one per click; sent again, it returns the meeting as it is now.
-- Errors: not_signed_in, not_counselor, bad_request, name_invalid,
-- topic_invalid, day_past, session_started, not_school_day, bad_slot_time,
-- slot_not_available (the time already holds an appointment).
create function public.add_in_person_booking(
  p_date date, p_start time, p_name text, p_topic text, p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  person     text := nullif(private.trim_text(p_name), '');
  slot       public.slots%rowtype;
  booking    public.bookings%rowtype;
  minutes    int;
  now_moment timestamptz;
  now_local  timestamp;
  cutoff     time;
begin
  perform private.require_counselor();
  if p_date is null or p_date not between '2000-01-03' and '2100-01-01' or p_start is null or p_request_id is null then
    raise exception 'bad_request';
  end if;
  if not coalesce(private.is_clean_text(person, 40), true) then
    raise exception 'name_invalid';
  end if;
  if p_topic is not null
     and (p_topic = 'autre' or not exists (select 1 from private.topics t where t.topic = p_topic)) then
    raise exception 'topic_invalid';
  end if;
  perform private.lock_grid_day(p_date, true);
  now_moment := private.now_moment();
  now_local := now_moment at time zone 'Asia/Beirut';
  select t.cutoff_time into cutoff from public.settings t where t.id;

  -- (The name isn't kept with the click: only in the booking.)
  if not private.is_new_grid_request(p_request_id, p_date, concat_ws(' ', 'add_in_person_booking', p_start), now_moment) then
    select * into booking from public.bookings b where b.student_id is null and b.request_id = p_request_id;
    if booking.id is null or (booking.in_person_name, booking.topic) is distinct from (person, p_topic) then
      raise exception 'bad_request';
    end if;
    return private.counselor_booking_answer(booking, now_local, cutoff);
  end if;

  if p_date < now_local::date then
    raise exception 'day_past';
  end if;
  if now_local >= p_date + p_start then
    raise exception 'session_started';
  end if;
  if not private.is_school_day(p_date) then
    raise exception 'not_school_day';
  end if;

  select * into slot from public.slots s where s.date = p_date and s.start_time = p_start;
  if slot.id is null then
    minutes := private.week_slot_minutes(p_date);
    if not exists (select 1 from private.slot_starts g
                    where g.slot_minutes = minutes and g.start_time = p_start) then
      raise exception 'bad_slot_time';
    end if;
    insert into public.slots (date, start_time, end_time, kind, before_meeting, created_at)
    values (p_date, p_start, p_start + minutes * interval '1 minute', 'open', 'closed', now_moment)
    returning * into slot;
  elsif exists (select 1 from public.slot_holds h where h.slot_id = slot.id) then
    raise exception 'slot_not_available';
  elsif slot.kind <> 'open' then
    -- Her own choice now: « Annuler » of a copy no longer removes it.
    update public.slots s set kind = 'open', before_meeting = 'protected', copy_batch = null where s.id = slot.id;
  end if;

  -- One statement, so the hold check passes even if it runs at once.
  with b as (
    insert into public.bookings (source, in_person_name, slot_id, date, start_time, end_time, topic, status,
                                 request_id, created_at, updated_at)
    values ('in_person', person, slot.id, slot.date, slot.start_time, slot.end_time, p_topic, 'confirmed',
            p_request_id, now_moment, now_moment)
    returning *),
  h as (
    insert into public.slot_holds (slot_id, booking_id, position)
    select b.slot_id, b.id, 1 from b)
  select * into booking from b;
  perform private.drop_long_requests(p_date, now_moment);
  return private.counselor_booking_answer(booking, now_local, cutoff);
end
$$;

-- --- « Copier la semaine précédente » ----------------------------------------------------
-- Copies last week's open and protected times into the empty times of the week
-- starting p_week_start (a Monday): from today on, school days only. Nothing
-- already set is changed. A week that has slots keeps its length: only times of
-- that length are copied; an empty week takes last week's length. A time a
-- student booked last week is copied as open; the booking isn't. A time she
-- opened only by recording a meeting there is copied as it was before: protected,
-- or left empty.
-- p_batch_id: one per click, chosen by the app; it marks the copied slots, for
-- « Annuler », and is kept even if nothing was copied, so a retry copies nothing.
-- Returns how many of the copied slots are there. 0: no time was filled, but
-- « Annuler » may still have something to take back (before_meeting_batch).
-- Errors: not_signed_in, not_counselor, bad_request, day_past (the whole week).
create function public.copy_previous_week(p_week_start date, p_batch_id uuid)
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

-- « Annuler » right after a copy: removes the copied times, from today on,
-- except those that hold an appointment. Those become ordinary slots, so a
-- retry (or an old tab) removes nothing more, even once they are free again. A
-- time that held a meeting before the copy counts again as closed before it.
-- Errors: not_signed_in, not_counselor, bad_request (not the id of a copy).
create function public.undo_copy(p_batch_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  now_moment timestamptz;
  monday     date;
begin
  perform private.require_counselor();
  select r.day into monday from private.grid_requests r
   where r.request_id = p_batch_id and r.action = 'copy_previous_week';
  if not found then
    raise exception 'bad_request';
  end if;
  perform 1 from public.settings where id for share;
  perform private.lock_days(monday, monday + 6);
  perform private.recheck_counselor();
  now_moment := private.now_moment();
  delete from public.slots s
   where s.copy_batch = p_batch_id
     and s.date >= (now_moment at time zone 'Asia/Beirut')::date
     and not exists (select 1 from public.slot_holds h where h.slot_id = s.id);
  update public.slots s set copy_batch = null where s.copy_batch = p_batch_id;
  update public.slots s
     set before_meeting = case when s.date >= (now_moment at time zone 'Asia/Beirut')::date then 'closed' else s.before_meeting end,
         before_meeting_batch = null
   where s.before_meeting_batch = p_batch_id;
  for i in 0 .. 6 loop
    perform private.drop_long_requests(monday + i, now_moment);
  end loop;
end
$$;

-- --- Her settings ------------------------------------------------------------------------
-- An empty value leaves that setting as it is. The horizon isn't a setting: it
-- can't be sent. The values allowed are the table's own checks.
--   - a new slot length applies by itself to weeks with no slot yet;
--   - approval mode switched off leaves the waiting requests as they are;
--   - a new cutoff hour never reopens a day, nor moves a list that was due (the
--     twin of closuresBeforeHourChange in src/lib/rules.js, architecture 7.3).
--     Today, tomorrow and the day after are the only days whose deadline can be
--     behind us: each one closed under the old hour is settled with its real
--     closing time. The day after tomorrow, if she moves the hour to a time
--     already gone today, closes now (Nadim, 2026-12-20). Later days follow
--     the new hour.
-- p_request_id: one per change; a retry changes nothing, even if she has
-- changed her mind on another device since.
-- Errors: not_signed_in, not_counselor, bad_request.
create function public.update_settings(
  p_request_id    uuid,
  p_slot_minutes  int default null,
  p_cutoff_time   time default null,
  p_approval_mode boolean default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_cutoff time;
  now_moment timestamptz;
  now_local  timestamp;
  today      date;
  d          date;
begin
  perform private.require_counselor();
  if p_request_id is null or coalesce(p_slot_minutes::text, p_cutoff_time::text, p_approval_mode::text) is null then
    raise exception 'bad_request';
  end if;
  perform private.lock_settings_alone();
  select t.cutoff_time into old_cutoff from public.settings t where t.id;
  -- The days to lock come from a first look at the clock; one day more than
  -- needed, in case midnight passes while waiting for them.
  today := private.now_local()::date;
  perform private.lock_days(today, today + 3);
  perform private.recheck_counselor();
  now_moment := private.now_moment();
  now_local := now_moment at time zone 'Asia/Beirut';
  if not private.is_new_grid_request(
       p_request_id, null,
       'update_settings ' || jsonb_strip_nulls(jsonb_build_object(
         'slot_minutes', p_slot_minutes, 'cutoff_time', p_cutoff_time, 'approval_mode', p_approval_mode))::text,
       now_moment) then
    return;  -- a retry
  end if;

  begin
    update public.settings t
       set slot_minutes = coalesce(p_slot_minutes, t.slot_minutes),
           cutoff_time = coalesce(p_cutoff_time, t.cutoff_time),
           approval_mode = coalesce(p_approval_mode, t.approval_mode),
           updated_at = now_moment
     where t.id;
  exception when check_violation then
    raise exception 'bad_request';
  end;

  if p_cutoff_time <> old_cutoff then
    for i in 0 .. 2 loop
      d := now_local::date + i;
      if private.is_locked(d, now_local, old_cutoff) then
        perform private.settle_day(d, private.lock_moment(d, old_cutoff) at time zone 'Asia/Beirut', now_moment);
      elsif private.is_locked(d, now_local, p_cutoff_time) then
        perform private.settle_day(d, now_moment, now_moment);
      end if;
    end loop;
  end if;
end
$$;

-- --- « Annuler les rendez-vous de la journée » ----------------------------------------------
-- For the morning she is ill: cancels every appointment and request of the day
-- whose session hasn't started (one going on is kept whole, even at 50
-- minutes), then removes the open times left free, as close_day. Protected
-- time stays. The day isn't a holiday: she can open it again.
-- A day past its cutoff is settled first, so what is cancelled is what the
-- students saw (a request the cutoff accepted), and her list still goes out.
-- p_request_id: one per click; a retry changes nothing, even if the day was
-- opened and booked again since.
-- Errors: not_signed_in, not_counselor, bad_request, day_past.
create function public.cancel_day(p_date date, p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  cutoff     time;
  now_moment timestamptz;
  now_local  timestamp;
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
  now_local := now_moment at time zone 'Asia/Beirut';

  -- Before « day_past », so a late retry isn't refused.
  if not private.is_new_grid_request(p_request_id, p_date, 'cancel_day', now_moment) then
    return;
  end if;
  if p_date < now_local::date then
    raise exception 'day_past';
  end if;

  if private.is_locked(p_date, now_local, cutoff) then
    perform private.settle_day(p_date, private.lock_moment(p_date, cutoff) at time zone 'Asia/Beirut', now_moment);
  end if;
  -- (Their holds go in the same statement: trigger bookings_free_holds.)
  update public.bookings b
     set status = 'cancelled',
         cancelled_by = 'counselor',
         long_status = case when b.long_status = 'requested' then 'dropped' else b.long_status end,
         updated_at = now_moment
   where b.date = p_date
     and b.status in ('pending', 'confirmed')
     and b.date + b.start_time > now_local;
  -- (M4: queue the kind « annulé » e-mail for each here, none for a meeting
  -- given in person, and remove their reminders and any confirmation that
  -- settle_day has just queued.)
  -- A time she had protected before a meeting is protected again.
  -- (If a copy made it count as protected, « Annuler » of that copy removes it.)
  update public.slots s set kind = 'protected', copy_batch = s.before_meeting_batch
   where s.date = p_date
     and s.before_meeting = 'protected'
     and not exists (select 1 from public.slot_holds h where h.slot_id = s.id);
  delete from public.slots s
   where s.date = p_date
     and s.kind = 'open'
     and not exists (select 1 from public.slot_holds h where h.slot_id = s.id);
end
$$;

-- --- cancel_booking, with two changes (Codex #4 S4, Q2) ----------------------------------------
-- The function of 20261222100000, except for what becomes of the time:
--   closed: a time she had protected before a meeting in person is protected
--     again, as cancel_day does, so « Ouvrir toute la journée » can't offer it
--     online;
--   left open: it is her own choice now, « Annuler » of a copy no longer
--     removes it.
create or replace function public.cancel_booking(p_booking_id uuid, p_close_slot boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  booking    public.bookings%rowtype;
  held       uuid[];
  now_moment timestamptz;
  now_local  timestamp;
  cutoff     time;
begin
  perform private.require_counselor();
  if p_booking_id is null or p_close_slot is null then
    raise exception 'bad_request';
  end if;
  booking := private.lock_booking(p_booking_id);
  now_moment := private.now_moment();
  now_local := now_moment at time zone 'Asia/Beirut';
  select t.cutoff_time into cutoff from public.settings t where t.id;

  if booking.status not in ('pending', 'confirmed') then
    return private.counselor_booking_answer(booking, now_local, cutoff);
  end if;
  if now_local >= booking.date + booking.start_time then
    raise exception 'session_started';
  end if;

  select array_agg(h.slot_id) into held from public.slot_holds h where h.booking_id = booking.id;
  -- Its holds go in the same statement (trigger bookings_free_holds), so the
  -- slots can be closed after it. As in cancel_my_booking, a request past its
  -- cutoff is stored as the accepted appointment it was, and a longer time
  -- still waiting as dropped.
  update public.bookings b
     set status = 'cancelled',
         cancelled_by = 'counselor',
         auto_accepted = b.auto_accepted
                         or (b.status = 'pending' and private.is_locked(b.date, now_local, cutoff)),
         long_status = case when b.long_status = 'requested' then 'dropped' else b.long_status end,
         updated_at = now_moment
   where b.id = booking.id;
  if p_close_slot then
    -- (If a copy made it count as protected, « Annuler » of that copy removes it.)
    update public.slots s set kind = 'protected', copy_batch = s.before_meeting_batch
     where s.id = any (held) and s.before_meeting = 'protected';
    delete from public.slots s where s.id = any (held) and s.kind = 'open';
  else
    update public.slots s set copy_batch = null where s.id = any (held) and s.copy_batch is not null;
  end if;
  -- (M4: queue the kind « annulé » e-mail here; none for a meeting recorded in
  -- person, which has no address.)
  select * into booking from public.bookings b where b.id = booking.id;  -- slot_id is empty if closed
  return private.counselor_booking_answer(booking, now_local, cutoff);
end
$$;

-- --- Free text: the invisible characters that were missing (Codex #4 S9) -------------------------
-- The function of 20261220000000 plus 19 characters: U+0890, U+0891, U+08E2 and
-- U+13430-1343F. With them, every « format » character of Unicode 17 is refused.
-- The same list as HIDDEN in src/lib/text.js (a unit test compares the two).
create or replace function private.is_clean_text(t text, max_chars int)
returns boolean
language sql
immutable
parallel safe
set search_path = ''
as $$
  select char_length(t) between 1 and max_chars
     and t !~ '^[[:space:]\u00A0\u1680\u2000-\u200A\u202F\u205F\u3000]'
     and t !~ '[[:space:]\u00A0\u1680\u2000-\u200A\u202F\u205F\u3000]$'
     and t !~ '[\u0001-\u001F\u007F-\u009F\u00AD\u034F\u0600-\u0605\u061C\u06DD\u070F\u0890\u0891\u08E2\u115F\u1160\u17B4\u17B5\u180B-\u180F\u200B-\u200F\u2028-\u202E\u2060-\u206F\u2800\u3164\uFE00-\uFE0F\uFEFF\uFFA0\uFFF0-\uFFFB\U000110BD\U000110CD\U00013430-\U0001343F\U0001BCA0-\U0001BCA3\U0001D173-\U0001D17A\U000E0000-\U000E0FFF]'
     -- at most two combining accents in a row (French needs one): no "stacked" text
     and t !~ '[\u0300-\u036F\u1AB0-\u1AFF\u1DC0-\u1DFF\u20D0-\u20FF\uFE20-\uFE2F]{3}'
$$;

-- The name Google gives (20261222000000), with the same 19 characters taken out,
-- so a real name holding one is cleaned, not replaced by the address.
create or replace function private.clean_name(raw_name text, email text)
returns text
language plpgsql
stable
set search_path = ''
as $$
declare
  candidate text;
begin
  foreach candidate in array array[raw_name, regexp_replace(split_part(email, '@', 1), '[._+-]+', ' ', 'g')] loop
    candidate := regexp_replace(normalize(candidate, nfc),
      '[\u0001-\u0020\u007F-\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]+', ' ', 'g');
    candidate := regexp_replace(candidate,
      '[\u00AD\u034F\u0600-\u0605\u061C\u06DD\u070F\u0890\u0891\u08E2\u115F\u1160\u17B4\u17B5\u180B-\u180F\u200B-\u200F\u202A-\u202E\u2060-\u206F\u2800\u3164\uFE00-\uFE0F\uFEFF\uFFA0\uFFF0-\uFFFB\U000110BD\U000110CD\U00013430-\U0001343F\U0001BCA0-\U0001BCA3\U0001D173-\U0001D17A\U000E0000-\U000E0FFF]',
      '', 'g');
    candidate := btrim(left(btrim(regexp_replace(candidate, ' +', ' ', 'g')), 200));
    if private.is_clean_text(candidate, 200) then
      return candidate;
    end if;
  end loop;
  return 'Compte CPF';
end
$$;

-- --- Who may run what -----------------------------------------------------------------
-- Postgres lets everyone run a new function: take it back, then let only
-- signed-in users call the public ones (each checks for her accounts first).
revoke execute on function
  private.lock_settings_alone(),
  private.lock_days(date, date),
  private.settle_day(date, timestamptz, timestamptz),
  private.calendar_guard(),
  private.slots_forget_before_meeting(),
  public.add_in_person_booking(date, time, text, text, uuid),
  public.copy_previous_week(date, uuid),
  public.undo_copy(uuid),
  public.update_settings(uuid, int, time, boolean),
  public.cancel_day(date, uuid)
  from public, anon, authenticated, service_role;

grant execute on function
  public.add_in_person_booking(date, time, text, text, uuid),
  public.copy_previous_week(date, uuid),
  public.undo_copy(uuid),
  public.update_settings(uuid, int, time, boolean),
  public.cancel_day(date, uuid)
  to authenticated;
