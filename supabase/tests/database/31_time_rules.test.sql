-- Hand-written checks of the time rules (M1, Codex checkpoint #4;
-- supabase/migrations/20261220100000_time_rules.sql). The shared examples
-- (30_rule_cases, generated) check the answers day by day; these check what
-- the JS side has no equivalent for: the live clock, a closed day staying
-- closed, missing values, and how the functions are declared.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(36);

-- --- The clock ------------------------------------------------------------------

-- now_local() reads the live clock, not the start of the transaction (7.1: a
-- booking that waited for a lock must see the time after the wait).
select pg_sleep(0.3);
select ok(
  private.now_local() - (now() at time zone 'Asia/Beirut') >= interval '0.3 seconds',
  'now_local() reads the live clock, not the start of the transaction'
);

-- Beirut time whatever the session's time zone (Supabase sessions run in UTC).
set local timezone = 'Pacific/Kiritimati';
select ok(
  abs(extract(epoch from private.now_local() - (clock_timestamp() at time zone 'Asia/Beirut'))) < 1,
  'now_local() is Beirut time, whatever the session time zone'
);
reset timezone;

select is(
  ('2027-03-28T10:35:00Z'::timestamptz at time zone 'Asia/Beirut'),
  '2027-03-28 13:35'::timestamp,
  'the database knows Beirut summer time (UTC+3 from 28 March 2027)'
);
select is(
  ('2026-10-24T21:30:00Z'::timestamptz at time zone 'Asia/Beirut'),
  '2026-10-24 23:30'::timestamp,
  'and its end (back to UTC+2 on 25 October 2026, the hour 23:00-00:00 seen twice)'
);

-- Only now_local() reads the clock: every rule takes "now" as an argument, so
-- book_slot reads it once, after its locks, for every rule of the call.
select is_empty(
  $$ select p.proname
       from pg_proc p
       join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'private'
        and p.proname in ('lock_moment', 'is_locked', 'same_week_closed', 'within_horizon',
                          'toussaint_end', 'level_blocked', 'booking_block')
        and p.prosrc ~* '(now\s*\(|current_date|current_time|localtime|clock_timestamp|statement_timestamp|transaction_timestamp|timeofday)' $$,
  'no rule function reads the clock itself'
);

-- --- The cutoff moment -------------------------------------------------------------

select is(private.lock_moment('2027-01-18', '13:35'), '2027-01-16 13:35'::timestamp,
  'Monday closes on Saturday at the cutoff hour');
select is(private.lock_moment('2027-01-19', '15:00'), '2027-01-17 15:00'::timestamp,
  'Tuesday closes on Sunday');
select is(private.lock_moment('2027-01-01', '13:35'), '2026-12-30 13:35'::timestamp,
  'across a year end');

-- --- A closed day stays closed (7.3) ------------------------------------------------
-- Wednesday 20 January 2027 closes on Monday 18 at 13:35. If she then moves
-- the hour to 18:00, it would reopen until 18:00, but its list has gone out:
-- once recorded in days_closed, it stays closed.

select is(private.is_locked('2027-01-20', '2027-01-18 14:00', '18:00'), false,
  'without a record, moving the hour later would reopen the day');
insert into private.days_closed (day, closed_at, list_due_at)
values ('2027-01-20', '2027-01-18 13:35+02', '2027-01-18 13:40+02');
select is(private.is_locked('2027-01-20', '2027-01-18 14:00', '18:00'), true,
  'a day recorded as closed stays closed when the hour moves later');
select is(private.booking_block('2027-01-20', '2027-01-18 14:00', '18:00', 2, 'terminale'), 'closed',
  'and booking_block says closed');
select is(private.is_locked('2027-01-20', '2027-01-15 10:00', '13:35'), true,
  'a recorded day is closed whatever the moment');

-- --- Missing values never let a booking through --------------------------------------

select is(private.is_locked(null, '2027-01-11 10:00', '13:35'), true, 'no day: locked');
select is(private.is_locked('2027-01-14', null, '13:35'), true, 'no moment: locked');
select is(private.is_locked('2027-01-14', '2027-01-11 10:00', null), true, 'no cutoff hour: locked');
select is(private.same_week_closed('2027-01-14', '2027-01-11 10:00', null), true, 'no cutoff hour: same week closed');
select is(private.same_week_closed('2027-01-14', null, '13:35'), true, 'no moment: same week closed');
select is(private.within_horizon('2027-01-14', '2027-01-11 10:00', null), false, 'no horizon: not within it');
select is(private.within_horizon('2027-01-14', null, 2), false, 'no moment: not within the horizon');
select is(private.level_blocked(null, '2027-01-11 10:00'), true, 'no level: blocked');
select is(private.level_blocked('cm2', '2027-01-11 10:00'), true, 'an unknown level: blocked');
select is(private.level_blocked('terminale', null), true, 'no moment: blocked');
select is(private.booking_block('2027-01-14', '2027-01-11 10:00', '13:35', 2, null), 'terminale-only',
  'booking_block with no level refuses');
select is(private.booking_block('2027-01-14', '2027-01-11 10:00', null, 2, 'terminale'), 'closed',
  'booking_block with no cutoff hour refuses');
select is(private.booking_block('2027-01-14', '2027-01-11 10:00', '13:35', null, 'terminale'), 'too-far',
  'booking_block with no horizon refuses');
select is(private.booking_block('2027-01-14', '2027-01-11 10:00', '13:35', 2, 'terminale'), null,
  'and with every value given, the same day is bookable');

-- --- Toussaint ------------------------------------------------------------------------

select is(private.toussaint_end('2026-09-14'), '2026-11-01'::date, 'the 2026-2027 break ends on Sunday 1 November');
select is(private.toussaint_end('2027-06-30'), '2026-11-01'::date, 'the same school year until its last day');
select is(private.toussaint_end('2027-07-15'), null::date, 'next year''s calendar not added yet: none known');
select is(private.level_blocked('premiere', '2027-07-15 10:00'), false, 'so no restriction in that summer');
select is(private.level_blocked('seconde', '2026-11-01 23:59'), true, 'blocked until the end of the last day of the break');
select is(private.level_blocked('seconde', '2026-11-02 00:00'), false, 'free from the next day');

-- --- How the functions are declared --------------------------------------------------

select results_eq(
  $$ select p.proname::text collate "default", p.provolatile::text
       from pg_proc p
       join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'private'
        and p.proname in ('now_local', 'lock_moment', 'is_locked', 'same_week_closed', 'within_horizon',
                          'toussaint_end', 'level_blocked', 'booking_block')
      order by 1 $$,
  $$ values ('booking_block', 's'), ('is_locked', 's'), ('level_blocked', 's'), ('lock_moment', 'i'),
            ('now_local', 'v'), ('same_week_closed', 'i'), ('toussaint_end', 's'), ('within_horizon', 'i') $$,
  'the clock is volatile; rules reading tables are stable, never immutable (a new days_closed row is always seen)'
);

select is_empty(
  $$ select p.oid::regprocedure::text
       from pg_proc p
       join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'private'
        and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c = 'search_path=""') $$,
  'every function in private fixes an empty search_path'
);

select results_eq(
  $$ select p.proname::text collate "default"
       from pg_proc p
       join pg_namespace n on n.oid = p.pronamespace
      where n.nspname in ('private', 'public') and p.prosecdef
      order by 1 $$,
  $$ values ('bookings_holds_check'), ('slot_holds_check') $$,
  'only the listed functions run with the owner''s rights (security definer)'
);

select is_empty(
  $$ select p.oid::regprocedure::text
       from pg_proc p
       join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'private'
        and (has_function_privilege('anon', p.oid, 'execute')
             or has_function_privilege('authenticated', p.oid, 'execute')
             or has_function_privilege('service_role', p.oid, 'execute')) $$,
  'no browser or API role can run a time function (or any private function)'
);

select * from finish();
rollback;
