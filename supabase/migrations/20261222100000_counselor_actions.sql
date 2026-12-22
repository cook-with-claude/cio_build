-- What the counselor reads, and her first actions (M1, Codex checkpoint #4;
-- docs/architecture.md sections 6, 7.5 and 8).
--
--   public.counselor_slots(from)      her open and protected time
--   public.counselor_bookings(from)   her appointments, requests and late cancellations
--   public.counselor_students(from)   name and class of the students in them
--   public.set_cell(date, start, kind)          open, protect or close one time
--   public.open_day(date), public.close_day(date)
--   public.answer_request(booking, answer)      accept, accept at 50 minutes, refuse
--   public.cancel_booking(booking, close_slot)  also how she refuses after the cutoff
--
-- They follow book_slot's pattern (20261221000000): owner's rights, the caller
-- from auth.uid(), a refusal is a fixed error code (architecture 7.4) with no
-- name or address, and each action runs in this order: who is calling -> the
-- request makes sense -> the locks, always in the same order (settings, shared
-- -> the day -> the booking -> slots and their holds -> the week) -> the clock,
-- once -> the rules -> the writes.
--
-- The students' rules (cutoff, same week, horizon, level) don't bind her own
-- grid. Every check a function needs is made by the function itself: a table
-- constraint is never the expected answer, because Postgres writes the whole
-- refused row, a student's words included, into its error (privacy audit,
-- 2026-12-22).
--
-- Not here yet: « Ajouter un rendez-vous », « Copier la semaine précédente »,
-- her settings and « Annuler les rendez-vous de la journée » (next step), the
-- e-mails (M4), her calendar's busy times (M4b).

-- --- Helpers (private: never callable from the browser) --------------------------

-- The first line of every counselor function. The same answer for a student,
-- an account with no profile and an address off the school's domain, whatever
-- they send.
create function private.require_counselor()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'not_signed_in';
  end if;
  if not private.is_counselor() then
    raise exception 'not_counselor';
  end if;
end
$$;

-- The locks of an action on one day's grid.
create function private.lock_grid_day(d date)
returns void
language plpgsql
volatile
set search_path = ''
as $$
begin
  perform 1 from public.settings where id for share;
  perform private.lock_day(d);
  perform 1 from public.slots s where s.date = d order by s.id for update;
end
$$;

-- The locks of an action on one booking, and the booking as it is under them:
-- settings, its day, the booking, then its slots, the one right after (for a
-- longer appointment) and their holds. Every wait comes before the caller
-- reads the clock.
create function private.lock_booking(p_booking uuid)
returns public.bookings
language plpgsql
volatile
set search_path = ''
as $$
declare
  booking_day date;
  booking     public.bookings%rowtype;
  slot_ids    uuid[];
begin
  select b.date into booking_day from public.bookings b where b.id = p_booking;
  if not found then
    raise exception 'booking_not_found';
  end if;
  perform 1 from public.settings where id for share;
  perform private.lock_day(booking_day);
  select * into booking from public.bookings b where b.id = p_booking for update;
  if not found then
    raise exception 'booking_not_found';
  end if;
  -- As in cancel_my_booking: nothing moves a booking to another day today.
  if booking.date <> booking_day then
    raise exception 'booking_moved';
  end if;
  select array_agg(s.id) into slot_ids
    from public.slots s
   where s.id in (select h.slot_id from public.slot_holds h where h.booking_id = booking.id)
      or (s.date = booking.date and s.start_time = booking.end_time);
  perform 1 from public.slots s where s.id = any (slot_ids) order by s.id for update;
  perform 1 from public.slot_holds h where h.slot_id = any (slot_ids) order by h.slot_id for update;
  return booking;
end
$$;

-- The slot length of d's week: the one its slots already have, else her
-- setting (the twin of weekSlotMinutes in src/lib/rules.js). It takes the week
-- lock of slots_guard first, so the length can't change before the new slot is
-- written. Called after the day lock.
create function private.week_slot_minutes(d date)
returns int
language plpgsql
volatile
set search_path = ''
as $$
declare
  week_monday date := private.week_start(d);
  minutes     int;
begin
  perform pg_advisory_xact_lock(1, week_monday - date '2000-01-03');
  select extract(epoch from s.end_time - s.start_time)::int / 60 into minutes
    from public.slots s
   where s.date between week_monday and week_monday + 6
   limit 1;
  if minutes is null then
    select t.slot_minutes into minutes from public.settings t where t.id;
  end if;
  return minutes;
end
$$;

-- After a change to day d's slots: a longer appointment still waiting for her
-- answer, whose next slot is no longer open and free, can't be granted any
-- more. « dropped » is final (architecture 7.2); the 25-minute booking stays.
create function private.drop_long_requests(d date, at_moment timestamptz)
returns void
language sql
volatile
set search_path = ''
as $$
  update public.bookings b
     set long_status = 'dropped', updated_at = at_moment
   where b.date = d
     and b.long_status = 'requested'
     and b.status in ('pending', 'confirmed')
     and not exists (select 1 from public.slots s
                      where s.date = b.date and s.start_time = b.end_time and s.kind = 'open'
                        and not exists (select 1 from public.slot_holds h where h.slot_id = s.id))
$$;

-- The bookings her screens show, from a day on: active ones and late
-- cancellations. A request she refused, or an appointment cancelled in time,
-- is not shown again (rule 2: only what is needed).
create function private.bookings_for_counselor(from_day date)
returns setof public.bookings
language sql
stable
set search_path = ''
as $$
  select b.*
    from public.bookings b
   where b.date >= from_day
     and (b.status in ('pending', 'confirmed') or b.late_reason is not null)
$$;

-- A booking as she sees it: what the student sees of it (effective status
-- included, private.booking_answer), plus who it is and why a longer time was
-- asked. slot_id is empty once its slot is closed.
create function private.counselor_booking_answer(b public.bookings, now_local timestamp, cutoff time)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select private.booking_answer(b, now_local, cutoff) || jsonb_build_object(
    'source', b.source,
    'student_id', b.student_id,
    'in_person_name', b.in_person_name,
    'slot_id', b.slot_id,
    'long_reason', b.long_reason,
    'long_reason_other', b.long_reason_other,
    'cancelled_at', case when b.status = 'cancelled' then b.updated_at end
  )
$$;

-- --- What she reads -----------------------------------------------------------------
-- Everything dated from p_from on (empty: from today, in Beirut). Each returns
-- one JSON list, because the API silently cuts rows after 1,000 (max_rows in
-- supabase/config.jsonc). Three calls are three moments: the app asks for the
-- students last, so every booking it holds has its student.
-- Errors: not_signed_in, not_counselor.

create function public.counselor_slots(p_from date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_counselor();
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', s.id,
             'date', s.date,
             'start_time', to_char(s.start_time, 'HH24:MI'),
             'end_time', to_char(s.end_time, 'HH24:MI'),
             'kind', s.kind) order by s.date, s.start_time), '[]'::jsonb)
      from public.slots s
     where s.date >= coalesce(p_from, private.now_local()::date));
end
$$;

create function public.counselor_bookings(p_from date default null)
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
      from private.bookings_for_counselor(coalesce(p_from, now_local::date)) b);
end
$$;

-- Id, name and class only: never an address or a timetable.
create function public.counselor_students(p_from date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_counselor();
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', p.id,
             'full_name', p.full_name,
             'class_name', p.class_name) order by p.full_name, p.id), '[]'::jsonb)
      from public.profiles p
     where p.id in (select b.student_id
                      from private.bookings_for_counselor(coalesce(p_from, private.now_local()::date)) b));
end
$$;

-- --- Her grid ------------------------------------------------------------------------
-- Any day from today on. A time that holds an appointment (both slots of a
-- 50-minute one) is never changed here: she cancels the appointment instead.

-- One time: p_kind is the state she wants ('open', 'protected', or 'none' for
-- closed), not a toggle, so sending it twice changes nothing more. Opening and
-- protecting need a school day and a start on the bell grid for the week's
-- length; closing always works, so what is left on a day that became a holiday
-- can be cleared.
-- Errors: not_signed_in, not_counselor, bad_request, day_past, not_school_day,
-- bad_slot_time, cell_has_booking.
create function public.set_cell(p_date date, p_start time, p_kind text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  now_moment timestamptz;
  slot       public.slots%rowtype;
  held       boolean;
  minutes    int;
begin
  perform private.require_counselor();
  if p_date is null or not isfinite(p_date) or p_start is null
     or p_kind is null or p_kind not in ('open', 'protected', 'none') then
    raise exception 'bad_request';
  end if;
  perform private.lock_grid_day(p_date);
  now_moment := private.now_moment();
  if p_date < (now_moment at time zone 'Asia/Beirut')::date then
    raise exception 'day_past';
  end if;
  -- (slots_guard checks the school day for a new slot only, not for a change.)
  if p_kind <> 'none' and not private.is_school_day(p_date) then
    raise exception 'not_school_day';
  end if;

  select * into slot from public.slots s where s.date = p_date and s.start_time = p_start;
  if slot.id is null then
    if p_kind = 'none' then
      return;  -- already closed
    end if;
    minutes := private.week_slot_minutes(p_date);
    if not exists (select 1 from private.slot_starts g
                    where g.slot_minutes = minutes and g.start_time = p_start) then
      raise exception 'bad_slot_time';
    end if;
    insert into public.slots (date, start_time, end_time, kind, created_at)
    values (p_date, p_start, p_start + minutes * interval '1 minute', p_kind, now_moment);
    return;
  end if;

  if slot.kind = p_kind then
    return;  -- already as she wants it
  end if;
  held := exists (select 1 from public.slot_holds h where h.slot_id = slot.id);
  if held then
    raise exception 'cell_has_booking';
  end if;
  if p_kind = 'none' then
    delete from public.slots s where s.id = slot.id;
  else
    -- Her own choice now: « Annuler » of a copy no longer removes it.
    update public.slots s set kind = p_kind, copy_batch = null where s.id = slot.id;
  end if;
  perform private.drop_long_requests(p_date, now_moment);
end
$$;

-- « Ouvrir toute la journée »: every empty time becomes open, except an empty
-- 7:45, which becomes protected (her time to settle in: the counselor,
-- 2026-12-18; she opens it with set_cell). What is already set stays as it is.
-- Errors: not_signed_in, not_counselor, bad_request, day_past, not_school_day.
create function public.open_day(p_date date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  now_moment timestamptz;
  minutes    int;
begin
  perform private.require_counselor();
  if p_date is null or not isfinite(p_date) then
    raise exception 'bad_request';
  end if;
  perform private.lock_grid_day(p_date);
  now_moment := private.now_moment();
  if p_date < (now_moment at time zone 'Asia/Beirut')::date then
    raise exception 'day_past';
  end if;
  if not private.is_school_day(p_date) then
    raise exception 'not_school_day';
  end if;
  minutes := private.week_slot_minutes(p_date);
  insert into public.slots (date, start_time, end_time, kind, created_at)
  select p_date, g.start_time, g.start_time + minutes * interval '1 minute',
         case when g.start_time = time '07:45' then 'protected' else 'open' end, now_moment
    from private.slot_starts g
   where g.slot_minutes = minutes
     and not exists (select 1 from public.slots s where s.date = p_date and s.start_time = g.start_time);
end
$$;

-- « Fermer toute la journée »: removes the open times nobody has booked.
-- Appointments and protected time stay.
-- Errors: not_signed_in, not_counselor, bad_request, day_past.
create function public.close_day(p_date date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  now_moment timestamptz;
begin
  perform private.require_counselor();
  if p_date is null or not isfinite(p_date) then
    raise exception 'bad_request';
  end if;
  perform private.lock_grid_day(p_date);
  now_moment := private.now_moment();
  if p_date < (now_moment at time zone 'Asia/Beirut')::date then
    raise exception 'day_past';
  end if;
  delete from public.slots s
   where s.date = p_date
     and s.kind = 'open'
     and not exists (select 1 from public.slot_holds h where h.slot_id = s.id);
  perform private.drop_long_requests(p_date, now_moment);
end
$$;

-- --- Her answers -----------------------------------------------------------------------

-- She answers a request (approval mode), or a longer time asked on a booking
-- already confirmed (approval mode off):
--   'accept'       the appointment, at its normal length; a longer time still
--                  waiting is declined
--   'accept_long'  the appointment and the longer time: the next slot is held too
--   'refuse'       the whole request; on a booking already confirmed, only the
--                  longer time (she cancels the appointment with cancel_booking)
-- Sent again, or already so (another of her accounts answered the same way, or
-- the cutoff accepted it): success, nothing written. Answered otherwise
-- meanwhile, or cancelled: already_answered, never a « success » that isn't
-- what she asked. From the day's cutoff on, a waiting request is accepted by
-- itself, so she can no longer answer it: request_expired (she cancels).
-- Returns the booking as it is now.
-- Errors: not_signed_in, not_counselor, bad_request, booking_not_found,
-- already_answered, request_expired, not_requested (« 50 min » with no longer
-- time waiting), long_not_available (and booking_moved, which nothing can
-- cause yet).
create function public.answer_request(p_booking_id uuid, p_answer text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  booking    public.bookings%rowtype;
  next_slot  public.slots%rowtype;
  now_moment timestamptz;
  now_local  timestamp;
  cutoff     time;
  locked     boolean;
begin
  perform private.require_counselor();
  if p_booking_id is null or p_answer is null or p_answer not in ('accept', 'accept_long', 'refuse') then
    raise exception 'bad_request';
  end if;
  booking := private.lock_booking(p_booking_id);
  now_moment := private.now_moment();
  now_local := now_moment at time zone 'Asia/Beirut';
  select t.cutoff_time into cutoff from public.settings t where t.id;
  locked := private.is_locked(booking.date, now_local, cutoff);

  -- Already as she asks. Past the cutoff, a request still « pending » counts
  -- as accepted at its normal length, and a longer time as declined.
  if (p_answer = 'refuse' and booking.status = 'refused')
     or (p_answer = 'accept_long' and booking.status = 'confirmed' and booking.long_status = 'granted')
     or (p_answer = 'accept'
         and (booking.status = 'confirmed' or (booking.status = 'pending' and locked))
         and (booking.long_status is null or booking.long_status = 'dropped'
              or (booking.long_status = 'requested' and locked))) then
    return private.counselor_booking_answer(booking, now_local, cutoff);
  end if;
  if booking.status not in ('pending', 'confirmed') then
    raise exception 'already_answered';
  end if;
  if locked then
    raise exception 'request_expired';
  end if;

  if p_answer = 'accept_long' then
    if booking.long_status is distinct from 'requested' then
      raise exception 'not_requested';
    end if;
    select * into next_slot from public.slots s
     where s.date = booking.date and s.start_time = booking.end_time;
    if next_slot.id is null
       or next_slot.kind <> 'open'
       or not private.is_long_pair(booking.start_time, next_slot.start_time)
       or exists (select 1 from public.slot_holds h where h.slot_id = next_slot.id) then
      raise exception 'long_not_available';
    end if;
    -- One statement, so the hold check passes even if it runs at once.
    with b as (
      update public.bookings b
         set status = 'confirmed', long_status = 'granted', end_time = next_slot.end_time,
             updated_at = now_moment
       where b.id = booking.id
      returning *),
    h as (
      insert into public.slot_holds (slot_id, booking_id, position)
      select next_slot.id, b.id, 2 from b)
    select * into booking from b;
  elsif booking.status = 'confirmed' and booking.long_status is distinct from 'requested' then
    -- Nothing waits for « accept » or « refuse » any more.
    raise exception 'already_answered';
  else
    -- (A refused request frees its slot: trigger bookings_free_holds.)
    update public.bookings b
       set status = case when p_answer = 'refuse' and b.status = 'pending' then 'refused' else 'confirmed' end,
           long_status = case when b.long_status = 'requested' then 'dropped' else b.long_status end,
           updated_at = now_moment
     where b.id = booking.id
    returning * into booking;
  end if;

  -- (M4: queue one e-mail to the student here: accepted or refused, with the
  -- length, or « Votre rendez-vous passe à 50 minutes ».)
  return private.counselor_booking_answer(booking, now_local, cutoff);
end
$$;

-- She cancels an appointment or a request, at any time until the session
-- starts, before or after the cutoff. p_close_slot: true closes every slot it
-- held, false leaves them open for others.
-- A booking no longer active (a retry, or the student cancelled first) is
-- returned as it is, nothing written and no slot closed: cancelled_by says who
-- did it, and slot_id is empty only if its slot is closed.
-- Errors: not_signed_in, not_counselor, bad_request, booking_not_found,
-- session_started (and booking_moved, which nothing can cause yet).
create function public.cancel_booking(p_booking_id uuid, p_close_slot boolean)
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
    delete from public.slots s where s.id = any (held);
  end if;
  -- (M4: queue the kind « annulé » e-mail here; none for a meeting recorded in
  -- person, which has no address.)
  select * into booking from public.bookings b where b.id = booking.id;  -- slot_id is empty if closed
  return private.counselor_booking_answer(booking, now_local, cutoff);
end
$$;

-- --- Who may run what -----------------------------------------------------------------
-- Postgres lets everyone run a new function: take it back, then let only
-- signed-in users call the public ones (each checks for her accounts first).
revoke execute on function
  private.require_counselor(),
  private.lock_grid_day(date),
  private.lock_booking(uuid),
  private.week_slot_minutes(date),
  private.drop_long_requests(date, timestamptz),
  private.bookings_for_counselor(date),
  private.counselor_booking_answer(public.bookings, timestamp, time),
  public.counselor_slots(date),
  public.counselor_bookings(date),
  public.counselor_students(date),
  public.set_cell(date, time, text),
  public.open_day(date),
  public.close_day(date),
  public.answer_request(uuid, text),
  public.cancel_booking(uuid, boolean)
  from public, anon, authenticated, service_role;

grant execute on function
  public.counselor_slots(date),
  public.counselor_bookings(date),
  public.counselor_students(date),
  public.set_cell(date, time, text),
  public.open_day(date),
  public.close_day(date),
  public.answer_request(uuid, text),
  public.cancel_booking(uuid, boolean)
  to authenticated;
