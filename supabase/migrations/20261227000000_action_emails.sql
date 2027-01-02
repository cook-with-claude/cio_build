-- Each action puts its e-mail in the waiting list (M4, section [C] step 2; Codex
-- checkpoints #5 and #4; docs/jobs-and-emails.md « Step 2 », docs/emails.md).
--
--   a student books, or cancels late       public.book_slot, public.cancel_my_booking
--   she answers, or cancels one            public.answer_request, public.cancel_booking
--   her whole day, a closure, a holiday    private.clear_day
--
-- And an account can't be deleted while one of them must still leave
-- (private.users_delete_guard).
--
-- The e-mail is written in the same transaction as the change, last, so there is
-- never one without the other, and an action sent twice (which changes nothing the
-- second time) queues nothing more.
--
-- NOTHING IS SENT, AND NOTHING RUNS BY ITSELF YET: no function reads the outbox, and
-- no schedule calls private.tick(). Until the sender exists, cancelling a day or
-- closing the school still tells nobody.

-- --- The kinds of e-mail ----------------------------------------------------------------
-- One kind per text of docs/emails.md. About one booking, to the student:
--   request_sent        a request, approval mode on
--   booking_confirmed   an appointment at once (approval mode off), or a request the
--                       cutoff accepted
--   request_accepted    she accepts a request, at 25 or 50 minutes
--   request_refused     she refuses it
--   booking_extended    an appointment already confirmed goes to 50 minutes
--   booking_cancelled   she cancels it
--   day_cancelled       she cancels her whole day (the text doesn't send the student
--                       to her office: she may be away)
--   closure_cancelled   the school closes, or the day becomes a holiday
-- About one booking, to her:
--   late_cancellation   a student cancelled after the cutoff
-- About a day, to her:
--   final_list          « Liste définitive »
--   closure_notice      a closure or a new holiday cancelled something that day
alter table private.outbox
  drop constraint outbox_kind_check,
  drop constraint outbox_target,
  add constraint outbox_kind_check check (kind in (
    'request_sent', 'booking_confirmed', 'request_accepted', 'request_refused', 'booking_extended',
    'booking_cancelled', 'day_cancelled', 'closure_cancelled', 'late_cancellation',
    'final_list', 'closure_notice')),
  add constraint outbox_target check (
    case when kind in ('final_list', 'closure_notice') then day is not null and booking_id is null
         else booking_id is not null and day is null end);

-- --- Queueing, and taking back --------------------------------------------------------------

-- What still waits to leave about a booking is no longer true. An e-mail a sender
-- is already on is its business: it reads the booking again just before sending
-- (architecture 10).
create function private.take_back_emails(p_booking uuid)
returns void
language sql
volatile
set search_path = ''
as $$
  delete from private.outbox o where o.booking_id = p_booking and o.state = 'queued'
$$;

-- The function of 20261226000000, plus one step: only the latest news waits. An
-- e-mail about a booking takes back the ones before it that haven't left, even if
-- it isn't queued itself (no address, or the session has started): no « demande
-- envoyée » after the answer, no « confirmé » after « annulé ». So every text must
-- say all the student needs.
-- Call it once per real change, never for an action that changed nothing.
create or replace function private.queue_booking_email(p_kind text, p_booking uuid, at_moment timestamptz)
returns void
language sql
volatile
set search_path = ''
as $$
  select private.take_back_emails(p_booking);
  insert into private.outbox (kind, booking_id, next_try_at, created_at)
  select p_kind, b.id, at_moment, at_moment
    from public.bookings b
   where b.id = p_booking
     and b.student_id is not null
     and b.date + b.start_time > at_moment at time zone 'Asia/Beirut'
  on conflict (booking_id, kind) do nothing
$$;

-- The same student books the same time again: the « annulé » or the refusal that
-- hasn't left yet is about an appointment they have again, and read last it would
-- seem to cancel the new one (Nadim, 2026-12-30). Never her own notice of a late
-- cancellation. Another time, or one a sender is already on: both leave.
create function private.take_back_replaced_emails(p_new_booking uuid)
returns void
language sql
volatile
set search_path = ''
as $$
  delete from private.outbox o
   using public.bookings old, public.bookings new
   where new.id = p_new_booking
     and old.student_id = new.student_id
     and old.id <> new.id
     and old.date = new.date
     and old.start_time = new.start_time
     and old.status in ('cancelled', 'refused')
     and o.booking_id = old.id
     and o.state = 'queued'
     and o.kind in ('booking_cancelled', 'day_cancelled', 'closure_cancelled', 'request_refused')
$$;

-- Her line about a day the school closed. One row per day; the sender makes one
-- e-mail of the lines that wait. What to count for a day: its bookings with
-- cancelled_by = 'school' and updated_at >= created_at.
-- A day closed again after its closure was called off: a line still waiting, and
-- never tried, covers both. Otherwise a new one follows, with a new id (it is
-- another e-mail) and all its tries: a line that has failed four times would leave
-- the new closure only one. It starts from the new closure only if the first line
-- has left; if it failed, was given up, or a sender is on it, it covers both: she
-- may read the first closure twice, never not at all (she alone can tell a student
-- whose meeting was given in person).
create function private.queue_closure_notice(d date, at_moment timestamptz)
returns void
language sql
volatile
set search_path = ''
as $$
  insert into private.outbox as o (kind, day, next_try_at, created_at)
  values ('closure_notice', d, at_moment, at_moment)
  on conflict (day, kind) do update
    set id = excluded.id,
        state = 'queued',
        claimed_until = null,
        attempts = 0,
        next_try_at = excluded.next_try_at,
        created_at = case when o.state = 'sent' then excluded.created_at else o.created_at end
    where o.state <> 'queued' or o.attempts > 0
$$;

-- --- An account whose e-mails must still leave ----------------------------------------------
-- The e-mails that say an appointment is cancelled or refused, and haven't gone.
-- (A « confirmé » a sender was on when the student cancelled has nothing left to
-- say.) One that failed five times counts too: it is sent again by hand, or its
-- person told. Once the session's time has passed, none of them matters any more.
create function private.emails_to_wait_for(account uuid)
returns setof private.outbox
language sql
volatile
set search_path = ''
as $$
  select o.*
    from private.outbox o
    join public.bookings b on b.id = o.booking_id
   where b.student_id = account
     and b.status in ('cancelled', 'refused')
     and o.kind in ('request_refused', 'booking_cancelled', 'day_cancelled', 'closure_cancelled', 'late_cancellation')
     and o.state in ('queued', 'claimed', 'failed')
     and b.date + b.start_time > private.now_local()
$$;

-- The function of 20261222000000, plus the second check. The appointments go with
-- the account, and their e-mails with them: deleted just after a cancellation, she
-- or the student would never be told.
create or replace function private.users_delete_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform 1 from public.profiles p where p.id = old.id for update;
  -- In this order: a cancellation that commits between the two looks is already
  -- refused by the first (it still saw the appointment).
  if private.has_appointment(old.id) then
    raise exception 'has_appointment';
  end if;
  if exists (select 1 from private.emails_to_wait_for(old.id)) then
    raise exception 'email_waiting';
  end if;
  return old;
end
$$;

-- For a deletion that can't wait (docs/runbook.md): what holds the account, and who
-- must be told by hand first.
create function private.account_emails(address text)
returns table (id uuid, tell text, about text, session timestamp)
language sql
volatile
set search_path = ''
as $$
  select o.id,
         case when o.kind = 'late_cancellation' then 'the counselor' else 'the student' end,
         o.kind,
         b.date + b.start_time
    from private.account_to_change(address) p
   cross join private.emails_to_wait_for(p.id) o
    join public.bookings b on b.id = o.booking_id
   order by 4, 2
$$;

-- Then this, with the ids of the e-mails whose person was told, and only those. In
-- one go with the deletion: an e-mail left out of the list, or queued since it was
-- read, still refuses it (email_waiting), and then nothing has changed.
create function private.delete_account(address text, told uuid[])
returns text
language plpgsql
set search_path = ''
as $$
declare
  profile public.profiles%rowtype := private.account_to_change(address);
begin
  delete from private.outbox o
   using public.bookings b
   where o.id = any (told)
     and b.id = o.booking_id
     and b.student_id = profile.id;
  return private.delete_account(address);
end
$$;

-- --- What a student is answered -------------------------------------------------------------
-- private.booking_answer, with what public.my_bookings leaves out too (rule 2): what
-- it was about, once the appointment is over, refused or cancelled; the reason of a
-- late cancellation, always. (Hers, private.counselor_booking_answer, has its own.)
create function private.student_answer(b public.bookings, now_local timestamp, cutoff time)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select private.booking_answer(b, now_local, cutoff) || jsonb_build_object(
           'topic', case when x.current then b.topic end,
           'topic_other', case when x.current then b.topic_other end,
           'late_reason', null)
    from (select b.status in ('pending', 'confirmed') and b.date + b.end_time > now_local as current) x
$$;

-- The booking a tap has already made, as it is now; null if it made none. The clock
-- first, then the booking, her cutoff hour and the closed days in one look: read one
-- after the other, « confirmé » could be said of a request she has just refused, or
-- that a new hour leaves waiting (Codex #4 S5). A change of hers still being written
-- at that very moment isn't seen: as in public.my_bookings, the next refresh corrects
-- it, and a lock would make students wait on her (architecture 8.4).
create function private.retry_answer(student uuid, request uuid)
returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  now_local timestamp := private.now_local();
begin
  return (select private.student_answer(b, now_local, t.cutoff_time)
            from private.booking_for_request(student, request) b
            left join public.settings t on true
           where b.id is not null);
end
$$;

-- --- A student books: « demande envoyée », or the confirmation ---------------------------
-- The function of 20261221000000 (its rules, and the order of its checks, are
-- explained there), plus the e-mail, and two corrections promised since
-- (docs/architecture.md 8.1):
--   - a retry is answered by private.retry_answer, from one look at the database;
--   - private.drop_long_requests replaces its own copy of that rule.
create or replace function public.book_slot(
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
  config      private.config%rowtype;
  settings    public.settings%rowtype;
  profile     public.profiles%rowtype;
  slot        public.slots%rowtype;
  next_slot   public.slots%rowtype;
  existing    public.bookings%rowtype;
  booking     public.bookings%rowtype;
  now_local   timestamp;
  now_moment  timestamptz;
  refusal     text;
  answer      jsonb;
  block       text;
  topic_other text;
  long_other  text;
begin
  -- 1. Who is calling, before anything about the slot or the request: a
  -- refusal here is the same whatever slot was sent (Codex #4 B4, B5).
  if uid is null then
    raise exception 'not_signed_in';
  end if;
  if p_request_id is null then
    raise exception 'request_id_required';
  end if;
  select * into profile from public.profiles p where p.id = uid;
  refusal := private.account_refusal(profile);
  if refusal is not null then
    raise exception '%', refusal;
  end if;
  topic_other := nullif(private.trim_text(p_topic_other), '');
  long_other := nullif(private.trim_text(p_long_reason_other), '');

  -- A retry of a tap whose reply was lost: that booking as it is now. Checked
  -- before anything about the slot, which may be gone since (checked again
  -- under the locks below, for a retry sent while the first call still runs).
  answer := private.retry_answer(uid, p_request_id);
  if answer is not null then
    return answer;
  end if;

  -- 2. The locks. First the config row, shared (Codex #4 S2): the
  -- maintenance switch (architecture 12) can't be turned on while this call
  -- runs, and a call that comes after the switch sees it. No new booking
  -- while it is on (a retry of one made before still gets its answer, above);
  -- cancelling stays possible.
  select * into config from private.config c for share;

  -- A first look at the class, without the locks, so a student with no class
  -- for this year gets class_unknown whatever slot they send (Codex #4 B5).
  -- The real check is under the locks, at the moment read after them.
  -- A slot's day never changes (slots_guard), so it can be read before the
  -- day lock. An unknown slot gets the same answer as a taken one.
  -- Before any of these refusals, the retry again: the first call may have
  -- finished since the look above, and that student has their appointment.
  select s.date into slot_day from public.slots s where s.id = p_slot_id;
  refusal := case
    when config.maintenance then 'maintenance'
    when profile.class_name is null
      or profile.class_year is distinct from private.current_school_year(private.now_local()::date) then 'class_unknown'
    when slot_day is null then 'slot_not_available'
  end;
  if refusal is not null then
    answer := private.retry_answer(uid, p_request_id);
    if answer is not null then
      return answer;
    end if;
    raise exception '%', refusal;
  end if;

  -- Then settings (shared), the day, the student's profile.
  select * into settings from public.settings where id for share;
  perform private.lock_day(slot_day);
  select * into profile from public.profiles p where p.id = uid for update;
  -- The slot, and for a longer appointment the one right after it (the last
  -- locks: a wait here also comes before the clock).
  select * into slot from public.slots s where s.id = p_slot_id for update;
  if found and p_long_reason is not null then
    select * into next_slot from public.slots s
     where s.date = slot.date and s.start_time = slot.end_time
       for update;
  end if;

  -- 3. The clock, once, after the locks: one instant, and Beirut's time read
  -- from it (Codex #4 B2).
  now_moment := private.now_moment();
  now_local := now_moment at time zone 'Asia/Beirut';

  -- 4. The rules. The caller again, on the locked profile.
  refusal := private.account_refusal(profile);
  if refusal is not null then
    raise exception '%', refusal;
  end if;
  existing := private.booking_for_request(uid, p_request_id);
  if existing.id is not null then
    return private.student_answer(existing, now_local, settings.cutoff_time);
  end if;
  -- A second tap on the same slot: the booking already there, and this
  -- tap's id is kept so its own retry gets the same booking (B1), up to 5
  -- per booking (security audit, 2026-12-21: no unlimited rows).
  select * into existing from public.bookings b
   where b.student_id = uid and b.slot_id = p_slot_id and b.status in ('pending', 'confirmed');
  if found then
    if (select count(*) from private.booking_retries r where r.booking_id = existing.id) < 5 then
      insert into private.booking_retries (student_id, request_id, booking_id)
      values (uid, p_request_id, existing.id)
      on conflict do nothing;
    end if;
    return private.student_answer(existing, now_local, settings.cutoff_time);
  end if;

  if profile.class_name is null
     or profile.class_year is distinct from private.current_school_year(now_local::date) then
    raise exception 'class_unknown';
  end if;

  -- Every time rule of the day, at the moment read after the locks (a dialog
  -- opened before the cutoff and confirmed after it is refused: Codex #4
  -- S7). Before "open and free": a day's rules are the same for all its
  -- slots, so on a closed day a slot still free and a slot taken since give
  -- the same answer (Codex #4 B5). The hour and horizon come from the
  -- settings row, never from the caller.
  block := private.booking_block(slot_day, now_local, settings.cutoff_time,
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

  -- Open and free: a protected, taken or deleted slot all give the same
  -- answer.
  if slot.id is null
     or slot.kind <> 'open'
     or exists (select 1 from public.slot_holds h where h.slot_id = slot.id) then
    raise exception 'slot_not_available';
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
  perform private.drop_long_requests(slot.date, now_moment);

  perform private.take_back_replaced_emails(booking.id);
  perform private.queue_booking_email(
    case when settings.approval_mode then 'request_sent' else 'booking_confirmed' end, booking.id, now_moment);
  return private.student_answer(booking, now_local, settings.cutoff_time);
end
$$;

-- --- A student cancels: a notice to her if it is late ---------------------------------------
-- The function of 20261221000000, plus the e-mail. A booking already cancelled is
-- returned before it, so a second tap neither queues a notice again nor takes
-- back the one waiting.
create or replace function public.cancel_my_booking(p_booking_id uuid, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid         uuid := auth.uid();
  booking_day date;
  profile     public.profiles%rowtype;
  refusal     text;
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
  -- Who is calling, before anything about the booking (Codex #4 B4).
  select * into profile from public.profiles p where p.id = uid;
  refusal := private.account_refusal(profile);
  if refusal is not null then
    raise exception '%', refusal;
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
  -- Its slots and their holds, in a fixed order, the last locks (booking ->
  -- slots): a wait for them also comes before the clock, so a cancellation
  -- that waited past the session's start is refused (Codex #4 B3).
  perform 1 from public.slots s
   where s.id in (select h.slot_id from public.slot_holds h where h.booking_id = booking.id)
   order by s.id
     for update;
  perform 1 from public.slot_holds h
   where h.booking_id = booking.id
   order by h.slot_id
     for update;

  -- The clock, once, after the locks (Codex #4 B2).
  now_moment := private.now_moment();
  now_local := now_moment at time zone 'Asia/Beirut';

  if booking.status not in ('pending', 'confirmed') then
    return private.student_answer(booking, now_local, settings.cutoff_time);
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
  -- would have. A longer time still waiting can never be granted now: it is
  -- stored as dropped, before or after the cutoff (Codex #4 S8); a granted
  -- one stays granted (the booking's length).
  update public.bookings b
     set status = 'cancelled',
         cancelled_by = 'student',
         late_reason = case when kind = 'late' then p_reason end,
         auto_accepted = b.auto_accepted or (kind = 'late' and b.status = 'pending'),
         long_status = case when b.long_status = 'requested' then 'dropped' else b.long_status end,
         updated_at = now_moment
   where b.id = booking.id
  returning * into booking;

  if kind = 'late' then
    -- The slot closes: past the cutoff nobody else could book it, and it
    -- becomes her free time (no row = closed).
    delete from public.slots s where s.id = any (held);
    perform private.queue_booking_email('late_cancellation', booking.id, now_moment);
  else
    -- No e-mail: the student did it themselves, and the time reopens.
    perform private.take_back_emails(booking.id);
  end if;

  return private.student_answer(booking, now_local, settings.cutoff_time);
end
$$;

-- --- Her answer ------------------------------------------------------------------------------
-- The function of 20261222100000, plus the e-mail.
create or replace function public.answer_request(p_booking_id uuid, p_answer text)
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
  waiting    boolean;  -- a request, not yet an appointment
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
  if booking.status not in ('pending', 'confirmed') or booking.long_status = 'granted' then
    raise exception 'already_answered';
  end if;
  if locked then
    raise exception 'request_expired';
  end if;
  if p_answer <> 'refuse' and not private.is_school_day(booking.date) then
    raise exception 'not_school_day';
  end if;

  waiting := booking.status = 'pending';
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

  -- One e-mail to the student. None when she only declines the longer time of an
  -- appointment already confirmed (Nadim, 2026-12-26).
  if waiting then
    perform private.queue_booking_email(
      case when p_answer = 'refuse' then 'request_refused' else 'request_accepted' end, booking.id, now_moment);
  elsif p_answer = 'accept_long' then
    perform private.queue_booking_email('booking_extended', booking.id, now_moment);
  end if;
  return private.counselor_booking_answer(booking, now_local, cutoff);
end
$$;

-- --- She cancels one appointment --------------------------------------------------------------
-- The function of 20261223000000 (not the older one of 20261222100000), plus the
-- e-mail: none for a meeting given in person.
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
  perform private.queue_booking_email('booking_cancelled', booking.id, now_moment);
  select * into booking from public.bookings b where b.id = booking.id;  -- slot_id is empty if closed
  return private.counselor_booking_answer(booking, now_local, cutoff);
end
$$;

-- --- Her whole day, a closure, a new holiday -----------------------------------------------------
-- The function of 20261226000000, plus the e-mails. They all empty a day here, so
-- private.close_days and private.add_holiday need nothing of their own (the « M4 »
-- comment left inside private.close_days is done here).
-- What still waits for an appointment cancelled here, the confirmation settle_day
-- may have queued a moment ago included, is taken back by the « annulé » e-mail
-- (private.queue_booking_email): otherwise the student would read « confirmé » for
-- an appointment cancelled in the same second.
-- To her, one line, only if the school cancelled something (Nadim, 2026-12-08): a
-- meeting given in person counts, only she can tell that student. Nothing when it
-- is her own day: she did it.
-- Its caller's duties are the same: settings held alone, the day's locks, the
-- clock read after them, a day that isn't over, settled first if past its cutoff.
create or replace function private.clear_day(d date, cancelled_by_whom text, at_moment timestamptz)
returns int
language plpgsql
volatile
set search_path = ''
as $$
declare
  now_local timestamp := at_moment at time zone 'Asia/Beirut';
  cancelled uuid[];
begin
  -- (Their holds go in the same statement: trigger bookings_free_holds.)
  with c as (
    update public.bookings b
       set status = 'cancelled',
           cancelled_by = cancelled_by_whom,
           long_status = case when b.long_status = 'requested' then 'dropped' else b.long_status end,
           updated_at = at_moment
     where b.date = d
       and b.status in ('pending', 'confirmed')
       and b.date + b.start_time > now_local
    returning b.id)
  select array_agg(c.id) into cancelled from c;
  perform private.remove_free_times(d);
  perform private.queue_booking_email(
            case when cancelled_by_whom = 'school' then 'closure_cancelled' else 'day_cancelled' end, x.id, at_moment)
     from unnest(cancelled) x (id);
  if cancelled_by_whom = 'school' and cancelled is not null then
    perform private.queue_closure_notice(d, at_moment);
  end if;
  return coalesce(cardinality(cancelled), 0);
end
$$;

-- Postgres lets everyone run a new function; these are for the database itself.
-- (The functions replaced above keep the rights they had.)
revoke execute on function
  private.take_back_emails(uuid),
  private.take_back_replaced_emails(uuid),
  private.emails_to_wait_for(uuid),
  private.account_emails(text),
  private.delete_account(text, uuid[]),
  private.student_answer(public.bookings, timestamp, time),
  private.retry_answer(uuid, uuid),
  private.queue_closure_notice(date, timestamptz)
  from public, anon, authenticated, service_role;
