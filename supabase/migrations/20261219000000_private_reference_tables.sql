-- The `private` schema and its reference tables (M1, docs/architecture.md
-- section 5, "Private tables").
--
-- `private` is never reachable from the browser: it is not in the API's
-- schemas (supabase/config.jsonc) and the browser roles get no right on it.
-- Server functions (security definer) read it on the students' behalf.
--
-- The four tables here hold reference data copied from the app's own files by
-- scripts/reference-data.mjs (npm run gen:reference), which writes a separate
-- migration that fills them. Never fill them by hand, except closures
-- (days_off with source 'closure'), which private.cancel_day will add.

create schema private;

-- Nobody but the owner (and the server functions it defines) may use it.
revoke all on schema private from public, anon, authenticated;

-- Postgres lets everyone run a new function by default, and that default can
-- only be removed for the whole database, not for one schema. So every
-- migration that adds a function in private must revoke it explicitly
-- (revoke execute ... from public, anon, authenticated); the database test
-- 11_reference_data fails on any private function a browser role can run.

-- The official CPF school years (src/data/schoolCalendar.js).
create table private.school_years (
  name          text primary key check (name ~ '^\d{4}-\d{4}$'),
  first_day     date not null,
  last_day      date not null,
  toussaint_end date not null,   -- last day of the break that includes la Toussaint:
                                 -- until then, only Terminale students can book
  check (first_day < last_day),
  check (toussaint_end between first_day and last_day)
);

-- Days without school: holidays and breaks from the calendar, and sudden
-- closures (security, strikes). One row per date, weekends included when a
-- break covers them. A calendar import only adds, changes or removes
-- 'calendar' rows, so a closure survives the next import.
create table private.days_off (
  day         date primary key,
  label       text not null check (length(btrim(label)) between 1 and 80),
  source      text not null check (source in ('calendar', 'closure')),
  school_year text references private.school_years (name),
  -- A calendar day names its school year; a closure never does, so removing
  -- an old year from the calendar can't be blocked by a closure.
  check ((source = 'calendar') = (school_year is not null))
);

-- The topics a student of each level can pick, in the order shown
-- (src/lib/topics.js).
create table private.topics (
  level    text not null check (level in ('terminale', 'premiere', 'seconde')),
  position smallint not null check (position > 0),
  topic    text not null check (topic ~ '^[a-z][a-z-]*$'),
  label    text not null check (length(btrim(label)) between 1 and 60),
  primary key (level, topic),
  -- Checked at the end of the transaction, so a re-ordered list can be loaded.
  unique (level, position) deferrable initially deferred
);

-- Every valid slot start time for each slot length, with the bell period it
-- sits in (src/lib/rules.js: BOOKING_WINDOWS, daySlotTimes). Lunch
-- (11:55-12:25) is between periods, so it never has a start time. "Two slots
-- in a row between the same bells" is a lookup on period_start.
create table private.slot_starts (
  slot_minutes smallint not null check (slot_minutes in (15, 20, 25, 30, 45)),
  start_time   time not null,
  period_start time not null,
  period_end   time not null,
  primary key (slot_minutes, start_time),
  check (period_start < period_end),
  check (start_time >= period_start),
  check (start_time + slot_minutes * interval '1 minute' <= period_end),
  check (period_start >= time '07:45' and period_end <= time '15:00'),
  -- Lunch (11:55-12:25) is never bookable (rule 4).
  check (start_time + slot_minutes * interval '1 minute' <= time '11:55'
         or start_time >= time '12:25')
);

-- Row-level security with no policy: even if a right were granted by mistake
-- later, a browser role would read no row. A second lock behind the schema,
-- against the browser roles only: service_role and the owner bypass it, so
-- server code must not rely on it.
alter table private.school_years enable row level security;
alter table private.days_off enable row level security;
alter table private.topics enable row level security;
alter table private.slot_starts enable row level security;

revoke all on all tables in schema private from public, anon, authenticated;
