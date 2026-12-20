-- A student books a slot and cancels their own booking (M1, Codex checkpoint #4;
-- docs/architecture.md sections 6, 7.2-7.5).
--
--   public.book_slot(slot, topic, topic_other, long_reason, long_reason_other, request_id)
--   public.cancel_my_booking(booking, reason)
--
-- The only two functions a signed-in student can call so far. They run with the
-- owner's rights (security definer), take the caller from auth.uid() (never from
-- an argument), and check every booking rule themselves (rule 9). A refusal is a
-- fixed error code (architecture 7.4) that the app turns into one French
-- sentence; no message ever holds a name or an address.
--
-- Each call follows the same order (architecture 6 and 7.5):
--   1. who is calling;
--   2. the locks, always in this order: settings (shared) -> the day -> the
--      student's profile -> the booking -> slots;
--   3. the clock, read ONCE after the locks (private.now_local()), so a call
--      that waited for a lock sees the time after the wait (7.1, Codex #4 S7);
--   4. the rules; 5. the writes.
-- The day lock makes every booking action on one day run one after the other,
-- so two students taking the same slot never both pass the "free" check; the
-- slot_holds primary key stays the final guard.
--
-- Not here yet: the e-mails (the outbox comes in M4: a booking, a request and a
-- late cancellation will each queue one row here, in the same transaction), her
-- calendar busy times (M4b), the counselor's functions and the reads
-- (my_bookings, list_bookable_slots).

-- --- Helpers (private: never callable from the browser) --------------------------

-- The day lock (architecture 7.5): every function that changes bookings, holds
-- or slots of day d takes it first (several days: in date order). The one-number
-- form of the advisory lock, a separate key space from the two-number locks of
-- the triggers (week, account).
create function private.lock_day(d date)
returns void
language sql
volatile
set search_path = ''
as $$
  select pg_advisory_xact_lock((d - date '2000-01-03')::bigint)
$$;

-- The school year a class must be set for to book today: the year `today`
-- belongs to, or in the summer the coming one (as private.toussaint_end). Null
-- when no listed year comes: then nobody can book (and no day is a school day).
create function private.current_school_year(today date)
returns text
language sql
stable
set search_path = ''
as $$
  select y.name
    from private.school_years y
   where today <= y.last_day
   order by y.last_day
   limit 1
$$;

-- A booking's status as everyone must see it (architecture 7.2): a request
-- still pending on a day past its cutoff is already accepted, even if the tick
-- hasn't written it yet (the database was paused, the tick is late).
create function private.effective_status(status text, d date, now_local timestamp, cutoff time)
returns text
language sql
stable
set search_path = ''
as $$
  select case
           when status = 'pending' and private.is_locked(d, now_local, cutoff) then 'confirmed'
           else status
         end
$$;

-- How a student can cancel a session starting at `start` on day d, at
-- `now_local` (the twin of cancellationKind in src/lib/rules.js; shared
-- examples in test/cancel-cases.json):
--   'free'  before the day's cutoff: the slot reopens for others
--   'late'  from the cutoff until the session starts: a reason from the fixed
--           list, the slot closes, she is told at once
--   'none'  once the session has started (or a value is missing)
create function private.cancellation_kind(d date, start time, now_local timestamp, cutoff time)
returns text
language sql
stable
set search_path = ''
as $$
  select case
           when d is null or start is null or now_local is null then 'none'
           when now_local >= d + start then 'none'
           when private.is_locked(d, now_local, cutoff) then 'late'
           else 'free'
         end
$$;

-- What both functions send back: the booking as it is now, with its effective
-- status (a retry after a lost reply gets the booking as it is now, not the
-- first answer: Codex 2026-12-08). Only the student's own booking, and only
-- what their screen shows.
create function private.booking_answer(b public.bookings, now_local timestamp, cutoff time)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', b.id,
    'status', private.effective_status(b.status, b.date, now_local, cutoff),
    'auto_accepted', b.auto_accepted
                     or (b.status = 'pending' and private.is_locked(b.date, now_local, cutoff)),
    'date', b.date,
    'start_time', to_char(b.start_time, 'HH24:MI'),
    'end_time', to_char(b.end_time, 'HH24:MI'),
    'topic', b.topic,
    'topic_other', b.topic_other,
    'long_status', case
                     when b.long_status = 'requested' and private.is_locked(b.date, now_local, cutoff)
                       then 'dropped'
                     else b.long_status
                   end,
    'cancelled_by', b.cancelled_by,
    'late_reason', b.late_reason
  )
$$;

-- --- The table's second lock for « one upcoming booking » ---------------------------
-- A student never has two active bookings whose sessions haven't ended (Q10,
-- 2026-12-04: they can book again from the end of their session). book_slot
-- checks it first; this trigger refuses it even for a row written past the
-- functions (rule 9). It locks the student's profile first, so two
-- transactions adding a booking for the same student run one after the other
-- and the second sees the first. It only runs when a booking becomes active
-- for a student (a new booking): accepting or settling a request keeps it
-- active and doesn't come here, so the lock order (profile before booking)
-- holds everywhere.
create function private.bookings_one_upcoming()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  now_local timestamp;
begin
  if tg_op = 'UPDATE' and old.status in ('pending', 'confirmed')
     and old.student_id is not distinct from new.student_id then
    return new;
  end if;
  perform 1 from public.profiles p where p.id = new.student_id for update;
  now_local := private.now_local();
  if new.date + new.end_time > now_local
     and exists (select 1 from public.bookings o
                  where o.student_id = new.student_id
                    and o.id <> new.id
                    and o.status in ('pending', 'confirmed')
                    and o.date + o.end_time > now_local) then
    raise exception 'one_booking_limit';
  end if;
  return new;
end
$$;

create trigger bookings_one_upcoming
  before insert or update of status, student_id on public.bookings
  for each row
  when (new.student_id is not null and new.status in ('pending', 'confirmed'))
  execute function private.bookings_one_upcoming();

-- --- book_slot ------------------------------------------------------------------------
-- A student books an open, free slot (approval mode on: a request, accepted
-- automatically at the cutoff if she doesn't answer; off: confirmed at once).
-- With a long_reason they also ask for a longer appointment (the next 25-minute
-- slot, only with her yes; that slot stays bookable by others meanwhile).
--
-- Safe to send twice (7.5): the app picks one request_id per tap. The same id
-- again returns that booking as it is now and writes nothing; a second tap on
-- the same slot (another id) returns the booking already there.
--
-- Errors, in the order they are checked: not_signed_in, maintenance,
-- request_id_required, slot_not_available (unknown slot), no_profile,
-- not_a_student, class_unknown, slot_not_available (not open, or taken: the
-- same answer, so nothing about her schedule leaks), day_closed,
-- not_school_day, same_week_closed, too_far, terminale_only, one_booking_limit,
-- too_many_bookings, topic_invalid, other_text_invalid, long_reason_invalid,
-- long_not_available.
create function public.book_slot(
  p_slot_id           uuid,
  p_topic             text,
  p_topic_other       text,
  p_long_reason       text,
  p_long_reason_other text,
  p_request_id        uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid         uuid := auth.uid();
  slot_day    date;
  settings    public.settings%rowtype;
  profile     public.profiles%rowtype;
  slot        public.slots%rowtype;
  next_slot   public.slots%rowtype;
  existing    public.bookings%rowtype;
  booking     public.bookings%rowtype;
  now_local   timestamp;
  now_moment  timestamptz;
  block       text;
  topic_other text := nullif(btrim(p_topic_other), '');
  long_other  text := nullif(btrim(p_long_reason_other), '');
begin
  -- 1. Who is calling.
  if uid is null then
    raise exception 'not_signed_in';
  end if;
  if p_request_id is null then
    raise exception 'request_id_required';
  end if;

  -- A retry of a tap whose reply was lost: that booking as it is now. Checked
  -- before anything about the slot, which may be gone since (checked again
  -- under the locks below, for a retry sent while the first call still runs).
  select * into existing from public.bookings b
   where b.student_id = uid and b.request_id = p_request_id;
  if found then
    select * into settings from public.settings where id;
    return private.booking_answer(existing, private.now_local(), settings.cutoff_time);
  end if;

  -- The maintenance switch (architecture 12): no new booking while it is on
  -- (a retry of one made before still gets its answer, above). Cancelling
  -- stays possible. No config row yet (a new environment) = off.
  if exists (select 1 from private.config c where c.maintenance) then
    raise exception 'maintenance';
  end if;

  -- A slot's day never changes (slots_guard), so it can be read before the
  -- day lock. An unknown slot gets the same answer as a taken one.
  select s.date into slot_day from public.slots s where s.id = p_slot_id;
  if not found then
    raise exception 'slot_not_available';
  end if;

  -- 2. The locks: settings (shared), the day, the student's profile.
  select * into settings from public.settings where id for share;
  perform private.lock_day(slot_day);
  select * into profile from public.profiles p where p.id = uid for update;
  if not found then
    raise exception 'no_profile';
  end if;
  -- The slot, and for a longer appointment the one right after it (the last
  -- locks: a wait here also comes before the clock).
  select * into slot from public.slots s where s.id = p_slot_id for update;
  if found and p_long_reason is not null then
    select * into next_slot from public.slots s
     where s.date = slot.date and s.start_time = slot.end_time
       for update;
  end if;

  -- 3. The clock, once, after the locks.
  now_local := private.now_local();
  now_moment := now_local at time zone 'Asia/Beirut';

  -- 4. The rules.
  select * into existing from public.bookings b
   where b.student_id = uid and b.request_id = p_request_id;
  if found then
    return private.booking_answer(existing, now_local, settings.cutoff_time);
  end if;
  -- A second tap on the same slot: the booking already there.
  select * into existing from public.bookings b
   where b.student_id = uid and b.slot_id = p_slot_id and b.status in ('pending', 'confirmed');
  if found then
    return private.booking_answer(existing, now_local, settings.cutoff_time);
  end if;

  if exists (select 1 from private.counselors c where c.user_id = uid) then
    raise exception 'not_a_student';
  end if;
  if profile.class_name is null
     or profile.class_year is distinct from private.current_school_year(now_local::date) then
    raise exception 'class_unknown';
  end if;

  -- Open and free, checked before the time rules: a protected, taken or
  -- unknown slot all give the same answer.
  if slot.id is null
     or slot.kind <> 'open'
     or exists (select 1 from public.slot_holds h where h.slot_id = slot.id) then
    raise exception 'slot_not_available';
  end if;

  -- Every time rule, at the moment read after the locks (a dialog opened
  -- before the cutoff and confirmed after it is refused: Codex #4 S7). The
  -- hour and horizon come from the settings row, never from the caller.
  block := private.booking_block(slot.date, now_local, settings.cutoff_time,
                                 settings.booking_horizon_weeks, profile.level);
  if block is not null then
    raise exception '%', case block
      when 'closed'         then 'day_closed'
      when 'not-school-day' then 'not_school_day'
      when 'same-week'      then 'same_week_closed'
      when 'too-far'        then 'too_far'
      when 'no-level'       then 'class_unknown'
      when 'terminale-only' then 'terminale_only'
      else 'slot_not_available'
    end;
  end if;

  -- One upcoming booking: no other active booking whose session hasn't
  -- ended (a pending request counts too). The trigger checks it again.
  if exists (select 1 from public.bookings b
              where b.student_id = uid
                and b.status in ('pending', 'confirmed')
                and b.date + b.end_time > now_local) then
    raise exception 'one_booking_limit';
  end if;

  -- At most 5 bookings in 24 hours, cancelled ones included (choice 18,
  -- 2026-12-04), so nobody can flood the e-mails.
  if (select count(*) from public.bookings b
       where b.student_id = uid
         and b.created_at > now_moment - interval '24 hours') >= 5 then
    raise exception 'too_many_bookings';
  end if;

  -- The topic: from the student's own level list; « Autre » with 1-25
  -- characters of their own, and words only with « Autre » (rule 2).
  if p_topic is null
     or not exists (select 1 from private.topics t where t.level = profile.level and t.topic = p_topic) then
    raise exception 'topic_invalid';
  end if;
  if (p_topic = 'autre') <> (topic_other is not null)
     or not coalesce(private.is_clean_text(topic_other, 25), true) then
    raise exception 'other_text_invalid';
  end if;

  -- A longer appointment: a reason from the fixed list; « autre » with 1-30
  -- characters (rule 2); no words without a reason.
  if p_long_reason is null then
    if long_other is not null then
      raise exception 'long_reason_invalid';
    end if;
  else
    if p_long_reason not in ('plusieurs_sujets', 'dossier', 'decision', 'autre')
       or (p_long_reason = 'autre') <> (long_other is not null)
       or not coalesce(private.is_clean_text(long_other, 30), true) then
      raise exception 'long_reason_invalid';
    end if;
    -- Only if the next slot (same day, starting at this one's end, between
    -- the same bells, in a 25-minute week) is open and free right now.
    if next_slot.id is null
       or slot.end_time - slot.start_time <> interval '25 minutes'
       or not private.is_long_pair(slot.start_time, next_slot.start_time)
       or next_slot.kind <> 'open'
       or exists (select 1 from public.slot_holds h where h.slot_id = next_slot.id) then
      raise exception 'long_not_available';
    end if;
  end if;

  -- 5. The writes: the booking and its hold in one statement, so the
  -- commit-time hold check passes even if a caller runs it at once
  -- (set constraints all immediate).
  begin
    with b as (
      insert into public.bookings (
        student_id, slot_id, date, start_time, end_time, topic, topic_other, status,
        long_status, long_reason, long_reason_other, request_id, created_at, updated_at)
      values (
        uid, slot.id, slot.date, slot.start_time, slot.end_time, p_topic, topic_other,
        case when settings.approval_mode then 'pending' else 'confirmed' end,
        case when p_long_reason is not null then 'requested' end, p_long_reason, long_other,
        p_request_id, now_moment, now_moment)
      returning *),
    h as (
      insert into public.slot_holds (slot_id, booking_id, position)
      select b.slot_id, b.id, 1 from b)
    select * into booking from b;
  exception when unique_violation then
    -- Only past the day lock (a row written by hand): the hold's key still
    -- decides, and the loser is told the slot is taken.
    raise exception 'slot_not_available';
  end;

  -- This slot may be the extra 25 minutes another student asked for: that
  -- request can no longer be granted, and « dropped » is final (architecture
  -- 7.2, Codex 2026-12-18 S6 and B4). Their 25-minute booking stays.
  -- (This locks another booking after the slots, against the usual order: safe
  -- because every function that writes this day's bookings holds the day
  -- lock, so no other transaction can be holding that row.)
  update public.bookings o
     set long_status = 'dropped', updated_at = now_moment
   where o.date = slot.date
     and o.long_status = 'requested'
     and o.status in ('pending', 'confirmed')
     and o.end_time = slot.start_time
     and private.is_long_pair(o.start_time, slot.start_time);

  -- (M4: queue the « demande envoyée » or confirmation e-mail here.)
  return private.booking_answer(booking, now_local, settings.cutoff_time);
end
$$;

-- --- cancel_my_booking ----------------------------------------------------------------
-- A student cancels their own booking, always possible until the session
-- starts (rule 4):
--   before the cutoff: free; the slot (both slots of a 50-minute appointment)
--     reopens for others; a reason sent anyway is not stored (rule 2);
--   after the cutoff: a reason from the fixed list (« Malade », « Contrôle ou
--     examen », « Conflit avec un cours », « Autre »), and the slot closes
--     (her free time); she is told at once (M4). A request still pending on
--     such a day counts as accepted (effective status), so it is late too.
-- Someone else's booking and a booking that doesn't exist get the same answer,
-- so a guessed id reveals nothing. Cancelling a booking that is no longer
-- active (a retry after a lost reply, or she cancelled it first) returns it as
-- it is, writing nothing.
--
-- Errors: not_signed_in, booking_not_found, session_started, reason_required
-- (and booking_moved, which nothing can cause yet: see below).
create function public.cancel_my_booking(p_booking_id uuid, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid         uuid := auth.uid();
  booking_day date;
  settings    public.settings%rowtype;
  booking     public.bookings%rowtype;
  held        uuid[];
  now_local   timestamp;
  now_moment  timestamptz;
  kind        text;
begin
  if uid is null then
    raise exception 'not_signed_in';
  end if;

  -- The day of the caller's own booking (a booking's day never changes once
  -- written), to take the day lock before the row lock.
  select b.date into booking_day from public.bookings b
   where b.id = p_booking_id and b.student_id = uid;
  if not found then
    raise exception 'booking_not_found';
  end if;

  select * into settings from public.settings where id for share;
  perform private.lock_day(booking_day);
  -- The booking, found by its id AND the caller in the same locked lookup.
  select * into booking from public.bookings b
   where b.id = p_booking_id and b.student_id = uid
     for update;
  if not found then
    raise exception 'booking_not_found';
  end if;
  -- Nothing moves a booking to another day today; if something ever does
  -- (move_booking, after the pilot), the lock taken was the wrong day's.
  if booking.date <> booking_day then
    raise exception 'booking_moved';
  end if;

  now_local := private.now_local();
  now_moment := now_local at time zone 'Asia/Beirut';

  if booking.status not in ('pending', 'confirmed') then
    return private.booking_answer(booking, now_local, settings.cutoff_time);
  end if;

  kind := private.cancellation_kind(booking.date, booking.start_time, now_local, settings.cutoff_time);
  if kind = 'none' then
    raise exception 'session_started';
  end if;
  if kind = 'late' and (p_reason is null or p_reason not in ('malade', 'controle', 'cours', 'autre')) then
    raise exception 'reason_required';
  end if;

  select array_agg(h.slot_id) into held from public.slot_holds h where h.booking_id = booking.id;

  -- Its holds go in the same statement (trigger bookings_free_holds).
  -- A request still pending on a day past its cutoff was already accepted
  -- (effective status): it is stored that way, at 25 minutes, as the tick
  -- would have.
  update public.bookings b
     set status = 'cancelled',
         cancelled_by = 'student',
         late_reason = case when kind = 'late' then p_reason end,
         auto_accepted = b.auto_accepted or (kind = 'late' and b.status = 'pending'),
         long_status = case when kind = 'late' and b.long_status = 'requested' then 'dropped' else b.long_status end,
         updated_at = now_moment
   where b.id = booking.id
  returning * into booking;

  if kind = 'late' then
    -- The slot closes: past the cutoff nobody else could book it, and it
    -- becomes her free time (no row = closed).
    delete from public.slots s where s.id = any (held);
    -- (M4: queue the late-cancellation notice to her here.)
  end if;

  return private.booking_answer(booking, now_local, settings.cutoff_time);
end
$$;

-- --- Who may run what -----------------------------------------------------------------
-- Postgres lets everyone run a new function: take it back, then let only
-- signed-in users run the two student functions (each checks who is calling).
revoke execute on function
  private.lock_day(date),
  private.current_school_year(date),
  private.effective_status(text, date, timestamp, time),
  private.cancellation_kind(date, time, timestamp, time),
  private.booking_answer(public.bookings, timestamp, time),
  private.bookings_one_upcoming(),
  public.book_slot(uuid, text, text, text, text, uuid),
  public.cancel_my_booking(uuid, text)
  from public, anon, authenticated, service_role;

grant execute on function
  public.book_slot(uuid, text, text, text, text, uuid),
  public.cancel_my_booking(uuid, text)
  to authenticated;
