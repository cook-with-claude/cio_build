-- The e-mails' waiting list and the timed job's first step (M4, section [C]
-- step 1; Codex checkpoints #5 and #4; docs/architecture.md 5, 7.5, 9 and 10).
--
--   private.outbox       one note per e-mail to send: a kind, and a booking or a day.
--                        Never a name, an address or a text
--   private.lists_sent   the days whose « Liste définitive » was put in it
--   private.job_state    when the timed job last ran, and last went well
--   private.tick()       the timed job: closes the days past their cutoff, accepts
--                        the requests still waiting, puts her list in the outbox
--
-- Two functions change: private.settle_day (a request accepted at the cutoff
-- queues its confirmation) and private.clear_day (what still waits to leave for
-- an appointment it cancels is taken back).
--
-- NOTHING IS SENT, AND NOTHING RUNS BY ITSELF YET: no function reads the outbox,
-- and no schedule calls private.tick(). Her own actions already fill the outbox
-- (a new cutoff hour, a day cancelled, a closure, a calendar import), so rows wait
-- in it before the sender exists. The sender must therefore read each booking or
-- day again and drop what is no longer true or is over (architecture 10).
--
-- Not here yet: the e-mails of the students' and of her own actions, the
-- sending, the reminder, the year-end deletion.

-- --- The waiting list ----------------------------------------------------------------
-- A row is written in the same transaction as the change it tells about: both are
-- saved, or neither. Its id never changes, so that a sender can recognise an
-- e-mail it has already sent.
--   queued   waiting, not to be tried before next_try_at
--   claimed  a sender is on it, until claimed_until (then it is free again)
--   sent     gone; failed: given up
-- All moments are instants: a Beirut wall-clock time comes twice the night the
-- clocks go back. A new kind of e-mail: a migration that adds it to the two
-- checks. The row goes with its booking.
create table private.outbox (
  id            uuid primary key default gen_random_uuid(),
  kind          text not null check (kind in ('booking_confirmed', 'final_list')),
  booking_id    uuid references public.bookings (id) on delete cascade,
  day           date,
  state         text not null default 'queued' check (state in ('queued', 'claimed', 'sent', 'failed')),
  claimed_until timestamptz,
  attempts      int not null default 0 check (attempts >= 0),
  next_try_at   timestamptz not null,
  created_at    timestamptz not null,
  -- About one booking, or about one day (her e-mails about a whole day).
  constraint outbox_target check (
    case when kind in ('final_list') then day is not null and booking_id is null
         else booking_id is not null and day is null end),
  constraint outbox_claim check ((state = 'claimed') = (claimed_until is not null)),
  -- The same e-mail is never queued twice.
  constraint outbox_once_per_booking unique (booking_id, kind),
  constraint outbox_once_per_day unique (day, kind)
);

-- The days whose « Liste définitive » was queued. It outlives the outbox row, and
-- says « queued once », not « received ».
create table private.lists_sent (
  day       date primary key,
  queued_at timestamptz not null
);

-- For the alarm (architecture 12). What went wrong in the last run, empty if it
-- went well: the days it couldn't do, and the 5-character code of the last error.
-- Never the message: Postgres can put a whole refused row in it, a student's
-- words included (rule 2).
create table private.job_state (
  job          text primary key check (job in ('tick')),
  last_run     timestamptz not null,
  last_success timestamptz,
  last_error   text check (last_error ~ '^[0-9A-Z]{5}$'),
  failed_days  date[] not null default '{}',
  constraint job_state_failure check ((last_error is null) = (failed_days = '{}'))
);

alter table private.outbox     enable row level security;
alter table private.lists_sent enable row level security;
alter table private.job_state  enable row level security;
revoke all on table private.outbox, private.lists_sent, private.job_state
  from public, anon, authenticated, service_role;

-- Who the e-mails come from. Empty until the school's mailbox exists; written by
-- the runbook, never in this public repo. On the school's own domain, like her
-- notification address. (The maintainers' addresses aren't stored: the alarm of
-- architecture 12 is an outside service that keeps them itself.)
alter table private.config add column sender_email text
  check (sender_email = lower(btrim(sender_email)) and sender_email ~ '^[^@[:space:]]+@[^@[:space:]]+$'
         and split_part(sender_email, '@', 2) = allowed_domain);

-- --- Queueing, and taking back ----------------------------------------------------------

-- The one way in for an e-mail to a student about a booking. Nothing is queued for
-- a meeting given in person (no address), nor once the session has started: it
-- would arrive after it. The caller holds the day's lock. The outbox is always
-- written last (the order of the locks: architecture 7.5).
create function private.queue_booking_email(p_kind text, p_booking uuid, at_moment timestamptz)
returns void
language sql
volatile
set search_path = ''
as $$
  insert into private.outbox (kind, booking_id, next_try_at, created_at)
  select p_kind, b.id, at_moment, at_moment
    from public.bookings b
   where b.id = p_booking
     and b.student_id is not null
     and b.date + b.start_time > at_moment at time zone 'Asia/Beirut'
  on conflict (booking_id, kind) do nothing
$$;

-- The function of 20261223000000, plus the confirmations. Same rules: the one
-- place where a closed day is written down; run twice, it changes nothing the
-- second time; the caller checks that the day is closed, and holds the settings
-- lock.
-- Each request accepted here queues the normal confirmation. A longer time
-- declined queues nothing: that student already has their confirmation.
create or replace function private.settle_day(d date, p_closed_at timestamptz, at_moment timestamptz)
returns void
language plpgsql
volatile
set search_path = ''
as $$
declare
  accepted uuid[];
begin
  perform private.lock_day(d);
  insert into private.days_closed (day, closed_at, list_due_at)
  select d, p_closed_at, p_closed_at + interval '5 minutes'
   where private.is_school_day(d)
      or exists (select 1 from public.bookings b where b.date = d and b.status in ('pending', 'confirmed'))
  on conflict (day) do nothing;
  with a as (
    update public.bookings b
       set status = 'confirmed',
           auto_accepted = true,
           long_status = case when b.long_status = 'requested' then 'dropped' else b.long_status end,
           updated_at = at_moment
     where b.date = d and b.status = 'pending'
    returning b.id)
  select array_agg(a.id) into accepted from a;
  update public.bookings b
     set long_status = 'dropped',
         updated_at = at_moment
   where b.date = d and b.status = 'confirmed' and b.long_status = 'requested';
  perform private.queue_booking_email('booking_confirmed', x.id, at_moment) from unnest(accepted) x (id);
end
$$;

-- The function of 20261223100000, plus one step: what still waits to leave for an
-- appointment cancelled here is taken back, the confirmation settle_day may have
-- queued a moment ago included. Otherwise the student would read « confirmé » for
-- an appointment cancelled in the same second. (An e-mail a sender is already on
-- is its business: it reads the booking again just before sending, architecture 10.)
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
  delete from private.outbox o where o.booking_id = any (cancelled) and o.state = 'queued';
  -- (Step 2: queue the kind « annulé » e-mail for each here, after that deletion;
  -- none for a meeting given in person.)
  return coalesce(cardinality(cancelled), 0);
end
$$;

-- --- The timed job ------------------------------------------------------------------------
-- Asks « what is due now, in Beirut, and not done yet? », so a run that was missed
-- is caught up by the next one, and a second run does nothing more. For each day,
-- in date order:
--   - past its cutoff, it is settled (private.settle_day). Today, tomorrow and
--     the day after are the only days to come that can be. A day gone by where
--     something still waits is settled too, so nothing waits for ever: no e-mail
--     leaves for it (private.queue_booking_email);
--   - its « Liste définitive » is queued once its time has passed. That time is the
--     one recorded in days_closed, whatever the calendar or her cutoff hour have
--     become since. Never for a day gone by.
-- One day that fails doesn't stop the others: all of that day is undone, it is
-- noted in private.job_state, and the next run tries again.
-- It shares the settings lock and takes every day's lock before reading the clock,
-- like her own actions (architecture 7.5). A day someone holds for more than 2
-- seconds is left for the next run, and the next ones get a tenth of a second:
-- « Annuler la journée » and her settings wait for this job meanwhile, and give up
-- after 8. If the settings themselves are held, the run stops there and writes
-- nothing: last_run then grows old, which the alarm must look at too.
-- Only the scheduler will call it: it checks no account.
create function private.tick()
returns void
language plpgsql
volatile
set search_path = ''
set lock_timeout = '2s'
as $$
declare
  cutoff     time;
  today      date;
  days       date[];
  d          date;
  now_moment timestamptz;
  failure    text;
  failed     date[] := '{}';
begin
  -- The checks usually made at commit (a booking's holds) run at once here:
  -- otherwise one broken booking would undo every day, not only its own.
  set constraints all immediate;
  perform 1 from public.settings where id for share;
  select t.cutoff_time into cutoff from public.settings t where t.id;
  -- One day more than needed, in case midnight passes while waiting.
  today := private.now_local()::date;
  days := array(
    select b.date from public.bookings b
     where b.date < today and (b.status = 'pending' or (b.status = 'confirmed' and b.long_status = 'requested'))
    union
    select today + n from generate_series(0, 3) n
    order by 1);
  foreach d in array days loop
    begin
      perform private.lock_day(d);
    exception when lock_not_available then
      failure := sqlstate;
      failed := failed || d;
      perform set_config('lock_timeout', '100ms', true);  -- until the end of this run
    end;
  end loop;
  now_moment := private.now_moment();
  today := (now_moment at time zone 'Asia/Beirut')::date;

  foreach d in array days loop
    continue when d = any (failed);
    begin
      perform private.settle_if_closed(d, cutoff, now_moment);
      insert into private.lists_sent (day, queued_at)
      select c.day, now_moment
        from private.days_closed c
       where c.day = d and d >= today and c.list_due_at <= now_moment
      on conflict (day) do nothing;
      if found then
        insert into private.outbox (kind, day, next_try_at, created_at)
        values ('final_list', d, now_moment, now_moment)
        on conflict (day, kind) do nothing;
      end if;
    exception when others then
      failure := sqlstate;
      failed := failed || d;
    end;
  end loop;

  insert into private.job_state as j (job, last_run, last_success, last_error, failed_days)
  values ('tick', now_moment, case when failure is null then now_moment end, failure, failed)
  on conflict (job) do update
    set last_run = excluded.last_run,
        last_success = coalesce(excluded.last_success, j.last_success),
        last_error = excluded.last_error,
        failed_days = excluded.failed_days;
end
$$;

-- Postgres lets everyone run a new function; these are for the database itself.
-- (settle_day and clear_day keep the rights they had.)
revoke execute on function
  private.queue_booking_email(text, uuid, timestamptz),
  private.tick()
  from public, anon, authenticated, service_role;
