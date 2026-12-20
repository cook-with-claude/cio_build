-- The time rules (M1, Codex checkpoint #4; docs/architecture.md 7.1–7.3,
-- docs/rules.md rule 4): when a student may book a day.
--
--   no same-day booking      the day is after today
--   cutoff                   closed from the cutoff hour exactly 2 calendar days
--                            before (weekends and holidays included), or once the
--                            day is recorded in private.days_closed
--   same-week rule           a day of the current Monday–Sunday week only before
--                            the cutoff hour
--   horizon                  up to today + 7 × weeks (2 weeks: today + 14 days)
--   Terminale only           until the last day of the Toussaint break
--
-- src/lib/rules.js gives the same answers; test/rule-cases.json holds the
-- shared examples and supabase/tests/database/30_rule_cases.test.sql (generated)
-- runs them here.
--
-- How "now" works (7.1): only private.now_local() reads the clock, and it
-- reads the live clock (clock_timestamp), not the start of the transaction.
-- Every rule function takes that moment as an argument, so book_slot (next
-- step) reads it once, after its locks, and every rule in the call sees the
-- same moment. Times are Beirut wall-clock times ("timestamp", no zone), like
-- the date and time columns of slots and bookings.
--
-- A missing value never lets a booking through: each rule treats a null as
-- "blocked" (or "not within the horizon").
--
-- All private: the browser never calls these, book_slot and the other server
-- functions do. They run with the caller's rights (no security definer).

-- The database clock, in Beirut, read at the moment of the call.
create function private.now_local()
returns timestamp
language sql
volatile
set search_path = ''
as $$
  select clock_timestamp() at time zone 'Asia/Beirut'
$$;

-- The moment day d closes: its cutoff hour, exactly 2 calendar days before.
-- Day d's « Liste définitive » is due 5 minutes later (the tick, M4).
create function private.lock_moment(d date, cutoff time)
returns timestamp
language sql
immutable
parallel safe
set search_path = ''
as $$
  select (d - 2) + cutoff
$$;

-- Closed for students: today and past days, from the cutoff moment on, or
-- already recorded as closed (so moving the cutoff later never reopens a day
-- whose list went out).
create function private.is_locked(d date, now_local timestamp, cutoff time)
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce(
           d <= now_local::date
           or now_local >= private.lock_moment(d, cutoff)
           or exists (select 1 from private.days_closed c where c.day = d),
           true)
$$;

-- Same-week rule: a day of the current week can be booked only before the
-- cutoff hour (her « Heure limite », 13:35 by default).
create function private.same_week_closed(d date, now_local timestamp, cutoff time)
returns boolean
language sql
immutable
parallel safe
set search_path = ''
as $$
  select case
           when d is null or now_local is null or cutoff is null then true
           else private.week_start(d) = private.week_start(now_local::date)
                and now_local::time >= cutoff
         end
$$;

-- Horizon: up to today + 7 × weeks days (2 weeks by default).
create function private.within_horizon(d date, now_local timestamp, weeks int)
returns boolean
language sql
immutable
parallel safe
set search_path = ''
as $$
  select coalesce(d <= now_local::date + 7 * weeks, false)
$$;

-- The last day of the Toussaint break of the school year `today` belongs to;
-- in the summer, of the coming year (like toussaintEnd in src/lib/dates.js).
-- Null when no listed year comes: no restriction is known.
create function private.toussaint_end(today date)
returns date
language sql
stable
set search_path = ''
as $$
  select y.toussaint_end
    from private.school_years y
   where today <= y.last_day
   order by y.last_day
   limit 1
$$;

-- Until the last day of the Toussaint break (included), only Terminale
-- students can book. A level that isn't one of the three is blocked.
create function private.level_blocked(level text, now_local timestamp)
returns boolean
language sql
stable
set search_path = ''
as $$
  select case
           when now_local is null then true
           when level = 'terminale' then false
           when level in ('premiere', 'seconde')
             -- no Toussaint break known (next year's calendar missing): no restriction
             then coalesce(now_local::date <= private.toussaint_end(now_local::date), false)
           else true
         end
$$;

-- Why a student of `level` can't book day d at `now_local`, or null if they
-- can: the first reason that applies, in this order (the same order as
-- studentBookingBlock in src/lib/rules.js):
--   'closed', 'not-school-day', 'same-week', 'too-far',
--   'no-level' (no level, or not one of the three: book_slot refuses an
--   account with no class for this year before, with class_unknown),
--   'terminale-only'.
-- Dates, the calendar and the hour are public, so the reason reveals nothing
-- about her schedule. Whether the slot itself is open and free is checked
-- first by book_slot (slot_not_available), not here.
create function private.booking_block(
  d date, now_local timestamp, cutoff time, horizon_weeks int, level text)
returns text
language sql
stable
set search_path = ''
as $$
  select case
           when private.is_locked(d, now_local, cutoff) then 'closed'
           when not coalesce(private.is_school_day(d), false) then 'not-school-day'
           when private.same_week_closed(d, now_local, cutoff) then 'same-week'
           when not private.within_horizon(d, now_local, horizon_weeks) then 'too-far'
           when level is null or level not in ('terminale', 'premiere', 'seconde') then 'no-level'
           when private.level_blocked(level, now_local) then 'terminale-only'
         end
$$;

-- Postgres lets everyone run a new function; these are for the database itself.
revoke execute on function
  private.now_local(),
  private.lock_moment(date, time),
  private.is_locked(date, timestamp, time),
  private.same_week_closed(date, timestamp, time),
  private.within_horizon(date, timestamp, int),
  private.toussaint_end(date),
  private.level_blocked(text, timestamp),
  private.booking_block(date, timestamp, time, int, text)
  from public, anon, authenticated, service_role;
