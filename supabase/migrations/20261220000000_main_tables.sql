-- The main tables and their access rules (M1, Codex checkpoint #2;
-- docs/architecture.md sections 5 and 6).
--
-- What the browser may do here: a signed-in user reads their own profile, their
-- own timetable and the settings. Nothing else, and no writes at all: every
-- change will go through a server function that checks the rules (the next
-- steps). Signed-out visitors get nothing.
--
-- The tables themselves refuse a broken row, even one written past the
-- functions (rule 9's second lock): bell grid, school days, one appointment
-- per slot, the allowed shapes of a booking, and free text only where rule 2
-- allows it, with its length.
--
-- Not here yet: browser-callable functions (book_slot, my_bookings,
-- list_bookable_slots...), sign-in (the profile trigger and the hook) and the
-- counselor's reads (they need is_counselor(), Codex #3), the time rules
-- (cutoff, same week: Codex #4), the outbox and job tables (M4), the calendar
-- tables (M4b).

-- --- Locks ------------------------------------------------------------------------
-- Two triggers below take a transaction lock (released at commit) with the
-- two-number form of pg_advisory_xact_lock, so they never meet the one-number
-- day lock of architecture 7.5:
--   (1, days since 2000-01-03)  a week's slot length (slots_guard), taken after the day locks;
--   (2, hash of the user id)    an account's counselor link vs its class (counselors_guard, profiles_guard).
-- After the wait, the trigger's next query sees what the other transaction
-- committed: each query of a plpgsql function takes a fresh snapshot at the
-- default isolation level (read committed), which every function here uses.
-- A function run in repeatable read or serializable would not see it: don't.

-- --- Helpers (private: never callable from the browser) ------------------------

-- Free text that rule 2 allows (« Autre », a typed name...): 1 to max_chars
-- characters, no space or line break at either end, no control character and
-- no invisible character (zero-width spaces, direction marks, tag characters,
-- variation selectors, blank fillers...),
-- so nothing hidden can be stored. Null means "no text" and passes; whether
-- text is required is checked separately.
create function private.is_clean_text(t text, max_chars int)
returns boolean
language sql
immutable
parallel safe
set search_path = ''
as $$
  select char_length(t) between 1 and max_chars
     and t !~ '^[[:space:]\u00A0\u1680\u2000-\u200A\u202F\u205F\u3000]'
     and t !~ '[[:space:]\u00A0\u1680\u2000-\u200A\u202F\u205F\u3000]$'
     and t !~ '[\u0001-\u001F\u007F-\u009F\u00AD\u034F\u0600-\u0605\u061C\u06DD\u070F\u115F\u1160\u17B4\u17B5\u180B-\u180F\u200B-\u200F\u2028-\u202E\u2060-\u206F\u2800\u3164\uFE00-\uFE0F\uFEFF\uFFA0\uFFF0-\uFFFB\U000110BD\U000110CD\U0001BCA0-\U0001BCA3\U0001D173-\U0001D17A\U000E0000-\U000E0FFF]'
     -- at most two combining accents in a row (French needs one): no "stacked" text
     and t !~ '[\u0300-\u036F\u1AB0-\u1AFF\u1DC0-\u1DFF\u20D0-\u20FF\uFE20-\uFE2F]{3}'
$$;

-- The Monday of d's week (weeks run Monday-Sunday; architecture 7.3).
create function private.week_start(d date)
returns date
language sql
immutable
parallel safe
set search_path = ''
as $$
  select d - (extract(isodow from d)::int - 1)
$$;

-- A school day: Monday to Friday, inside a listed school year, and not a day
-- off (holiday, break or closure). A date outside every listed year is never a
-- school day (architecture 7.2): if next year's calendar is missing, nothing
-- can be opened until it is added.
create function private.is_school_day(d date)
returns boolean
language sql
stable
set search_path = ''
as $$
  select extract(isodow from d) between 1 and 5
     and exists (select 1 from private.school_years y where d between y.first_day and y.last_day)
     and not exists (select 1 from private.days_off o where o.day = d)
$$;

-- --- public.profiles: one row per signed-in CPF account ------------------------
-- Filled by the sign-in trigger (Codex #3 step). Class and level are written
-- only by private.assign_class (architecture 4.2); counselor accounts never get
-- one.
create table public.profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  email       text not null unique
              check (email = lower(btrim(email)) and email ~ '^[^@[:space:]]+@[^@[:space:]]+$'),
  full_name   text not null check (private.is_clean_text(full_name, 200)),
  class_name  text check (private.is_clean_text(class_name, 20)),
  level       text check (level in ('terminale', 'premiere', 'seconde')),
  class_year  text check (class_year ~ '^\d{4}-\d{4}$'),  -- the school year the class was set for
  created_at  timestamptz not null default now(),
  -- A class always comes with its level and school year, or none of them.
  check ((class_name is null) = (level is null) and (level is null) = (class_year is null))
);

-- --- public.settings: the counselor's settings, exactly one row ----------------
create table public.settings (
  id                    boolean primary key default true check (id),
  slot_minutes          int not null default 25 check (slot_minutes in (15, 20, 25, 30, 45)),
  cutoff_time           time not null default '13:35'  -- the counselor, 2026-12-18
                        check (cutoff_time in ('12:00', '13:00', '13:35', '14:00', '15:00', '16:00',
                                               '17:00', '18:00', '19:00', '20:00')),
  approval_mode         boolean not null default true, -- the counselor, 2026-12-18
  booking_horizon_weeks int not null default 2 check (booking_horizon_weeks = 2),  -- a decided rule, not a setting
  updated_at            timestamptz not null default now()
);
insert into public.settings default values;

-- --- public.slots: her open and protected time (no row = closed) ---------------
create table public.slots (
  id          uuid primary key default gen_random_uuid(),
  date        date not null,
  start_time  time not null,
  end_time    time not null,
  kind        text not null check (kind in ('open', 'protected')),
  copy_batch  uuid,          -- « Copier la semaine précédente »: one id per click, for « Annuler »
  created_at  timestamptz not null default now(),
  check (start_time < end_time),
  -- Never two slots at the same time.
  constraint slots_no_overlap exclude using gist (tsrange(date + start_time, date + end_time) with &&)
);
create index slots_copy_batch on public.slots (copy_batch) where copy_batch is not null;

-- A new slot sits on the bell grid for its length, on a school day, and has the
-- same length as the other slots of its week (Monday-Sunday). A slot's day and
-- time never change afterwards (she closes it and opens another), and a slot
-- that an appointment holds stays open.
-- The counselor functions choose the week's length; this trigger is the second
-- lock. It locks the week first, so two transactions opening the first slots of
-- an empty week (on different days) can't pick two lengths (Codex 2026-12-20 S1).
create function private.slots_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  week_monday date;
begin
  if tg_op = 'UPDATE' then
    if (new.id, new.date, new.start_time, new.end_time)
       is distinct from (old.id, old.date, old.start_time, old.end_time) then
      raise exception 'bad_slot_time';
    end if;
    if new.kind <> 'open' and exists (select 1 from public.slot_holds h where h.slot_id = new.id) then
      raise exception 'cell_has_booking';
    end if;
    return new;
  end if;

  if not private.is_school_day(new.date) then
    raise exception 'not_school_day';
  end if;

  if not exists (
    select 1 from private.slot_starts s
     where s.start_time = new.start_time
       and new.start_time + s.slot_minutes * interval '1 minute' = new.end_time
  ) then
    raise exception 'bad_slot_time';
  end if;

  week_monday := private.week_start(new.date);
  perform pg_advisory_xact_lock(1, week_monday - date '2000-01-03');
  if exists (
    select 1 from public.slots o
     where o.date between week_monday and week_monday + 6
       and o.end_time - o.start_time <> new.end_time - new.start_time
  ) then
    raise exception 'bad_slot_time';
  end if;

  return new;
end
$$;

create trigger slots_guard
  before insert or update on public.slots
  for each row execute function private.slots_guard();

-- --- public.bookings: one row per appointment ----------------------------------
-- An ordinary booking holds one slot; a granted longer appointment holds two
-- (public.slot_holds). start_time/end_time are the WHOLE appointment.
create table public.bookings (
  id                uuid primary key default gen_random_uuid(),
  source            text not null default 'online' check (source in ('online', 'in_person')),
  student_id        uuid references public.profiles (id) on delete cascade,  -- empty for an in-person meeting
  in_person_name    text,          -- in person only, optional: the name she typed (rule 2, 40 characters)
  slot_id           uuid references public.slots (id) on delete set null,   -- its first slot
  date              date not null, -- a copy of the time, kept for the lists and late
  start_time        time not null, -- cancellations after the slot is closed
  end_time          time not null,
  topic             text,          -- online: required, from the student's level list; in person: optional
  topic_other       text,          -- only with « Autre »: 1-25 characters (rule 2)
  status            text not null check (status in ('pending', 'confirmed', 'refused', 'cancelled')),
  auto_accepted     boolean not null default false,  -- a request still pending at the cutoff
  long_status       text check (long_status in ('requested', 'granted', 'dropped')),
  long_reason       text check (long_reason in ('plusieurs_sujets', 'dossier', 'decision', 'autre')),
  long_reason_other text,          -- only with « autre »: 1-30 characters (rule 2)
  late_reason       text check (late_reason in ('malade', 'controle', 'cours', 'autre')),
  cancelled_by      text check (cancelled_by in ('student', 'counselor')),
  reminder_sent_at  timestamptz,
  request_id        uuid not null, -- one per tap, chosen by the app: a retry books nothing new
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  check (start_time < end_time),

  -- « Autre » and its words come together ("is not distinct from", so an empty
  -- topic can't carry words).
  check ((topic is not distinct from 'autre') = (topic_other is not null)),
  check (private.is_clean_text(topic_other, 25)),

  -- An active booking always has its slot.
  check (status not in ('pending', 'confirmed') or slot_id is not null),

  -- Longer appointment: ordinary (no status, no reason, no words) | a fixed
  -- reason (no words) | « autre » with 1-30 characters. Online only.
  check ((long_status is null) = (long_reason is null)),
  check ((long_reason is not distinct from 'autre') = (long_reason_other is not null)),
  check (private.is_clean_text(long_reason_other, 30)),
  check (long_status is null or source = 'online'),
  check (long_status is distinct from 'granted' or status in ('confirmed', 'cancelled')),

  -- Who cancelled, and why (a late-cancellation reason only from the student).
  -- "is not distinct from": with "=", a reason on a booking nobody cancelled
  -- (cancelled_by empty) would give "unknown", which a check lets through
  -- (Codex 2026-12-20 B2).
  check ((status = 'cancelled') = (cancelled_by is not null)),
  check (late_reason is null or cancelled_by is not distinct from 'student'),
  check (not auto_accepted or (source = 'online' and status in ('confirmed', 'cancelled'))),

  -- In-person meetings: no account, no request step, no student's own words.
  check ((source = 'online') = (student_id is not null)),
  check (source = 'in_person' or topic is not null),
  check (source = 'online' or (topic is distinct from 'autre' and late_reason is null
         and status in ('confirmed', 'cancelled') and cancelled_by is distinct from 'student')),
  check (source = 'in_person' or in_person_name is null),
  check (private.is_clean_text(in_person_name, 40))
);

-- A retry with the same request id finds the first booking instead of booking
-- again. In-person meetings have no student id, so they get their own index.
create unique index one_booking_per_request on public.bookings (student_id, request_id);
create unique index one_in_person_per_request on public.bookings (request_id) where student_id is null;
create index bookings_slot_id on public.bookings (slot_id);
create index bookings_date on public.bookings (date);

-- The topic comes from the list: the student's own level for an online
-- booking, any level for an in-person one (« autre » is refused there by the
-- table). book_slot checks this first; this trigger is the second lock.
create function private.bookings_topic_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.topic is null then
    return new;
  end if;
  if new.source = 'online' and new.student_id is not null then
    if not exists (select 1 from public.profiles p
                     join private.topics t on t.level = p.level and t.topic = new.topic
                    where p.id = new.student_id) then
      raise exception 'topic_invalid';
    end if;
  elsif not exists (select 1 from private.topics t where t.topic = new.topic) then
    raise exception 'topic_invalid';
  end if;
  return new;
end
$$;

create trigger bookings_topic_guard
  before insert or update of topic, student_id, source on public.bookings
  for each row execute function private.bookings_topic_guard();

-- --- public.slot_holds: which slots each active appointment occupies -----------
-- The primary key is the database's guarantee that a slot has at most one
-- appointment (ordinary, 50 minutes or in person).
create table public.slot_holds (
  slot_id     uuid primary key references public.slots (id) on delete restrict,  -- a held slot can't be removed
  booking_id  uuid not null references public.bookings (id) on delete cascade,
  position    smallint not null check (position in (1, 2)),                      -- 2 = the extra 25 minutes
  unique (booking_id, position)
);

-- When a booking stops being active (cancelled, refused), its slots are freed
-- in the same statement.
create function private.bookings_free_holds()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  delete from public.slot_holds h where h.booking_id = new.id;
  return null;
end
$$;

-- (Normally the hold check runs at commit, long after this. If constraints are
-- set to immediate, both run at the end of the statement, in name order, so
-- this one is named to come first.)
create trigger bookings_free_holds
  after update of status on public.bookings
  for each row
  when (old.status in ('pending', 'confirmed') and new.status not in ('pending', 'confirmed'))
  execute function private.bookings_free_holds();

-- Two 25-minute slots in a row between the same bells: the only shape of a
-- longer appointment (the counselor, 2026-12-18). first_start and next_start
-- are both 25-minute starts of one bell period, next_start right after.
create function private.is_long_pair(first_start time, next_start time)
returns boolean
language sql
stable
set search_path = ''
as $$
  select next_start = first_start + interval '25 minutes'
     and exists (select 1
                   from private.slot_starts a
                   join private.slot_starts c
                     on c.slot_minutes = a.slot_minutes and c.period_start = a.period_start
                  where a.slot_minutes = 25
                    and a.start_time = first_start
                    and c.start_time = next_start)
$$;

-- Checked at commit: an active booking holds position 1 = its own slot (open,
-- same day and start); a granted longer appointment also holds position 2, the
-- next 25-minute slot in the same bell period, and ends with it; otherwise it
-- ends with its first slot and holds nothing else. A longer appointment still
-- waiting for her answer must be possible on the bell grid: a 25-minute first
-- slot whose next 25-minute start is in the same bell period (whether that next
-- slot is open and free is book_slot's check, at the time). An inactive booking
-- holds nothing. The functions do all this; this is the second lock.
create function private.check_booking_holds(p_booking uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  b      public.bookings%rowtype;
  first  public.slots%rowtype;
  second public.slots%rowtype;
  has_first  boolean;
  has_second boolean;
begin
  select * into b from public.bookings where id = p_booking;
  if not found then
    return;  -- deleted (its holds went with it)
  end if;

  if b.status not in ('pending', 'confirmed') then
    if exists (select 1 from public.slot_holds h where h.booking_id = p_booking) then
      raise exception 'booking_holds_invalid';
    end if;
    return;
  end if;

  -- "for share": a change to the slot (protecting it) waits for this
  -- booking's commit and then sees its hold, and the other way round.
  select s.* into first
    from public.slot_holds h join public.slots s on s.id = h.slot_id
   where h.booking_id = p_booking and h.position = 1
     for share of s;
  has_first := found;
  select s.* into second
    from public.slot_holds h join public.slots s on s.id = h.slot_id
   where h.booking_id = p_booking and h.position = 2
     for share of s;
  has_second := found;

  if not has_first
     or first.id is distinct from b.slot_id
     or first.kind <> 'open'
     or first.date <> b.date
     or first.start_time <> b.start_time then
    raise exception 'booking_holds_invalid';
  end if;

  if b.long_status = 'granted' then
    if not has_second
       or second.kind <> 'open'
       or second.date <> first.date
       or second.start_time <> first.end_time
       or b.end_time <> second.end_time
       or first.end_time - first.start_time <> interval '25 minutes'
       or second.end_time - second.start_time <> interval '25 minutes'
       or not private.is_long_pair(first.start_time, second.start_time) then
      raise exception 'booking_holds_invalid';
    end if;
  elsif has_second or b.end_time <> first.end_time then
    raise exception 'booking_holds_invalid';
  elsif b.long_status = 'requested'
        and (first.end_time - first.start_time <> interval '25 minutes'
             or not private.is_long_pair(first.start_time, first.end_time)) then
    raise exception 'booking_holds_invalid';
  end if;
end
$$;

-- The two commit-time checks run with the owner's rights (security definer).
-- On Postgres 17 a deferred check runs as whoever is the current user at
-- commit: once a server function (security definer) has returned, that is the
-- student's own role, which may not read these tables or run
-- check_booking_holds. Without this, every booking made through a function
-- would fail at commit (Codex 2026-12-20 B1; Postgres 18 changed the rule).
-- Trigger functions can't be called directly, and no browser role may run
-- them (revoked at the end).
create function private.bookings_holds_check()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.check_booking_holds(new.id);
  return null;
end
$$;

create constraint trigger bookings_holds_check
  after insert or update on public.bookings
  deferrable initially deferred
  for each row execute function private.bookings_holds_check();

create function private.slot_holds_check()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op in ('UPDATE', 'DELETE') then
    perform private.check_booking_holds(old.booking_id);
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    perform private.check_booking_holds(new.booking_id);
  end if;
  return null;
end
$$;

create constraint trigger slot_holds_check
  after insert or update or delete on public.slot_holds
  deferrable initially deferred
  for each row execute function private.slot_holds_check();

-- A timetable grid holds no words (rule 2), in exactly one shape:
--   { "Q1": W, "Q2": W }                 both week types, nothing else
--   W = { "1": D, ..., "5": D }          Monday (1) to Friday (5), nothing else
--   D = { "07:45": true, ... }           some of the 8 school periods, keyed by
--                                        their start (exactly the starts of PERIODS
--                                        in src/lib/timetable.js; a unit test there
--                                        compares the two), true = class,
--                                        false = free, null = « À vérifier » (a
--                                        reading the student hasn't checked yet,
--                                        kept so the demo's « N à vérifier » badge
--                                        still shows on another device)
-- Keys are only a week type, a weekday number or a period start, and values
-- only yes / no / to check, so no subject, teacher, room or note fits anywhere
-- (Codex 2026-12-20 B3). The largest such grid is about 2 KB, so no size cap is
-- needed. save_my_timetable builds this shape; this is the second lock. CASE
-- keeps each test from running on the wrong JSON type.
create function private.is_timetable_grid(g jsonb)
returns boolean
language sql
immutable
parallel safe
set search_path = ''
as $$
  select case
    when jsonb_typeof(g) is distinct from 'object' then false
    when not (g ?& array['Q1', 'Q2'] and g - 'Q1' - 'Q2' = '{}'::jsonb) then false
    else not exists (
      select 1 from jsonb_each(g) w
       where case
         when jsonb_typeof(w.value) <> 'object' then true
         when not (w.value ?& array['1', '2', '3', '4', '5']
                   and w.value - '1' - '2' - '3' - '4' - '5' = '{}'::jsonb) then true
         else exists (
           select 1 from jsonb_each(w.value) d
            where case
              when jsonb_typeof(d.value) <> 'object' or d.value = '{}'::jsonb then true
              else exists (select 1 from jsonb_each(d.value) p
                            where p.key <> all (array['07:45', '08:40', '10:05', '11:00',
                                                      '11:55', '12:50', '13:35', '14:30'])  -- PERIODS
                               or jsonb_typeof(p.value) not in ('boolean', 'null'))
            end)
       end)
  end
$$;

-- --- public.timetables: the student's own class / no-class grid ----------------
-- Only which periods they have class, per week type (rule 2): never the PDF,
-- subjects, teachers or rooms. The table refuses any other shape
-- (is_timetable_grid above).
create table public.timetables (
  student_id  uuid primary key references public.profiles (id) on delete cascade,
  school_year text not null check (school_year ~ '^\d{4}-\d{4}$'),
  weeks       jsonb not null check (private.is_timetable_grid(weeks)),
  updated_at  timestamptz not null default now()
);

-- --- private: the server's own tables -------------------------------------------

-- The counselor accounts (architecture 4.3): addresses stored by a runbook line
-- before her first sign-in; the user id filled in once that account signs in.
create table private.counselors (
  email      text primary key
             check (email = lower(btrim(email)) and email ~ '^[^@[:space:]]+@[^@[:space:]]+$'),
  user_id    uuid unique references auth.users (id) on delete set null,
  created_at timestamptz not null default now()
);

-- A stored address never changes, and a linked user id is never replaced by a
-- different one (remove the row and add the new address instead).
create function private.counselors_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and new.email <> old.email then
    raise exception 'counselor_email_locked';
  end if;
  if tg_op = 'UPDATE' and old.user_id is not null and new.user_id is not null
     and new.user_id <> old.user_id then
    raise exception 'counselor_user_id_locked';
  end if;
  if new.user_id is not null then
    -- The account lock: linking it here and giving it a class (profiles_guard)
    -- never run at the same time, so each sees the other (Codex 2026-12-20 S2).
    perform pg_advisory_xact_lock(2, hashtext(new.user_id::text));
    -- Only the account with exactly this address can be linked to it.
    if not exists (select 1 from auth.users u
                    where u.id = new.user_id and lower(u.email) = new.email) then
      raise exception 'counselor_email_mismatch';
    end if;
    -- And only an address on the school's domain: a runbook typo (a personal
    -- address) can never become a counselor account. So the config row is
    -- written before any account is linked (security audit, 2026-12-20).
    if not exists (select 1 from private.config c
                    where split_part(new.email, '@', 2) = c.allowed_domain) then
      raise exception 'counselor_domain';
    end if;
    -- Counselor accounts never have a class (the runbook clears it first).
    if exists (select 1 from public.profiles p
                where p.id = new.user_id and p.class_name is not null) then
      raise exception 'counselor_has_class';
    end if;
  end if;
  return new;
end
$$;

create trigger counselors_guard
  before insert or update on private.counselors
  for each row execute function private.counselors_guard();

-- And the other way round: a counselor account's profile never gets a class,
-- so it can never book as a student (architecture 4.3).
create function private.profiles_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.class_name is not null then
    perform pg_advisory_xact_lock(2, hashtext(new.id::text));  -- the account lock (counselors_guard)
    if exists (select 1 from private.counselors c where c.user_id = new.id) then
      raise exception 'counselor_has_class';
    end if;
  end if;
  return new;
end
$$;

create trigger profiles_guard
  before insert or update of class_name on public.profiles
  for each row execute function private.profiles_guard();

-- The server's settings for this environment, one row, written by the runbook
-- (the real values never go in the repo). Her e-mails go to one counselor
-- account only, which can't be removed while it is named here, and which is on
-- the school's own domain: a typo can't send students' names outside
-- (Codex 2026-12-20 S3). The maintainers' and sender addresses come with the
-- e-mails (M4).
create table private.config (
  id                     boolean primary key default true check (id),
  allowed_domain         text not null
                         check (allowed_domain ~ '^[a-z0-9-]+(\.[a-z0-9-]+)+$'),
  counselor_notify_email text not null references private.counselors (email) on delete restrict,
  maintenance            boolean not null default false,
  updated_at             timestamptz not null default now(),
  check (split_part(counselor_notify_email, '@', 2) = allowed_domain)
);

-- Days whose cutoff has passed: a closed day stays closed, and its « Liste
-- définitive » time doesn't move, even if she changes the cutoff hour later
-- (architecture 7.3). Written by the tick and update_settings.
create table private.days_closed (
  day         date primary key,
  closed_at   timestamptz not null,
  list_due_at timestamptz not null
);

-- Her « Annuler les rendez-vous de la journée » clicks: a retry of the same
-- click (same request id) changes nothing (architecture 8).
create table private.day_cancellations (
  request_id uuid primary key,
  day        date not null,
  created_at timestamptz not null default now()
);

-- --- Rights and row-level security --------------------------------------------
-- Never "force" row-level security on these tables: the commit-time checks and
-- the guards read them as the owner, who skips it (22_commit_checks checks it).

alter table public.profiles   enable row level security;
alter table public.settings   enable row level security;
alter table public.slots      enable row level security;
alter table public.bookings   enable row level security;
alter table public.slot_holds enable row level security;
alter table public.timetables enable row level security;
alter table private.counselors        enable row level security;
alter table private.config            enable row level security;
alter table private.days_closed       enable row level security;
alter table private.day_cancellations enable row level security;

-- Supabase hands every new table in public to the API roles: take it all back.
-- service_role too: server work uses a direct database connection
-- (architecture 6), so a leaked service key reads nothing here.
revoke all on public.profiles, public.settings, public.slots, public.bookings,
              public.slot_holds, public.timetables
  from public, anon, authenticated, service_role;
revoke all on all tables in schema private from public, anon, authenticated, service_role;

-- Then only these reads, filtered by the policies below.
grant select on public.profiles, public.settings, public.timetables to authenticated;

-- (select auth.uid()) is worked out once per query, not once per row.
create policy profiles_select_own on public.profiles
  for select to authenticated
  using (id = (select auth.uid()));

create policy timetables_select_own on public.timetables
  for select to authenticated
  using (student_id = (select auth.uid()));

-- Every signed-in account with a profile (students and counselor accounts)
-- reads the settings; an account with no profile reads nothing
-- (architecture 4.1, lock 3).
create policy settings_select_with_profile on public.settings
  for select to authenticated
  using (exists (select 1 from public.profiles p where p.id = (select auth.uid())));

-- No read right on bookings is granted (reads go through my_bookings() and
-- counselor_bookings(), later). This policy is the second lock: if a right
-- were ever granted by mistake, a student would still see only their own
-- bookings, never another student's or an in-person meeting.
create policy bookings_select_own on public.bookings
  for select to authenticated
  using (student_id = (select auth.uid()));

-- slots and slot_holds: no right and no policy. Students will see only
-- « Disponible » slots through list_bookable_slots(); the counselor's reads
-- come with her role (Codex #3 step).

-- Postgres lets everyone run a new function; these are for the database itself.
revoke execute on function
  private.is_clean_text(text, int),
  private.is_school_day(date),
  private.slots_guard(),
  private.bookings_topic_guard(),
  private.bookings_free_holds(),
  private.check_booking_holds(uuid),
  private.bookings_holds_check(),
  private.slot_holds_check(),
  private.counselors_guard(),
  private.profiles_guard(),
  private.week_start(date),
  private.is_timetable_grid(jsonb),
  private.is_long_pair(time, time)
  from public, anon, authenticated, service_role;
