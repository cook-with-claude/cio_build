-- Hand-written checks of the time rules (M1, Codex checkpoint #4;
-- supabase/migrations/20261220100000_time_rules.sql). The shared examples
-- (30_rule_cases, generated) check the answers day by day; these check what
-- the JS side has no equivalent for: the live clock, a closed day staying
-- closed, missing values, and how the functions are declared.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(41);

-- --- The clock ------------------------------------------------------------------

-- now_local() reads the live clock, not the start of the transaction (7.1: a
-- booking that waited for a lock must see the time after the wait).
select pg_sleep(0.3);
select ok(
  private.now_local() - (now() at time zone 'Asia/Beirut') >= interval '0.3 seconds',
  'now_local() reads the live clock, not the start of the transaction'
);

-- ...and it is Beirut time (Codex #4 S8): the clock in UTC plus Beirut's
-- offset right now, read from the time-zone list (another path than
-- "at time zone"), to within 2 seconds either way. A clock an hour off fails.
select ok(
  (select utc_offset from pg_timezone_names where name = 'Asia/Beirut') in (interval '2 hours', interval '3 hours'),
  'Beirut is UTC+2 or UTC+3 right now'
);
select ok(
  abs(extract(epoch from private.now_local() - (clock_timestamp() at time zone 'UTC'))
      - (select extract(epoch from utc_offset) from pg_timezone_names where name = 'Asia/Beirut')) < 2,
  'now_local() is UTC plus Beirut''s offset right now, within 2 seconds'
);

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

-- Only now_moment() reads the clock (now_local() is Beirut's time read from
-- it, Codex #4 B2): every rule takes "now" as an argument, so book_slot reads
-- it once, after its locks, for every rule of the call.
select is_empty(
  $$ select p.proname
       from pg_proc p
       join pg_namespace n on n.oid = p.pronamespace
      where n.nspname in ('private', 'public')
        and p.proname <> 'now_moment'
        and p.prosrc ~* '(now\s*\(|current_date|current_time|localtime|clock_timestamp|statement_timestamp|transaction_timestamp|timeofday)' $$,
  'no function but now_moment reads the clock (book_slot and the tick will pass it on too)'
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
select is(private.same_week_closed(null, '2027-01-11 10:00', '13:35'), true, 'no day: same week closed');
select is(private.same_week_closed('2027-01-20', '2027-01-11 10:00', null), true,
  'no cutoff hour, even for a day of a later week: closed');
select is(private.within_horizon('2027-01-14', '2027-01-11 10:00', null), false, 'no horizon: not within it');
select is(private.within_horizon('2027-01-14', null, 2), false, 'no moment: not within the horizon');
select is(private.level_blocked(null, '2027-01-11 10:00'), true, 'no level: blocked');
select is(private.level_blocked('cm2', '2027-01-11 10:00'), true, 'an unknown level: blocked');
select is(private.level_blocked('terminale', null), true, 'no moment: blocked');
select is(private.booking_block('2027-01-14', '2027-01-11 10:00', '13:35', 2, 'Terminale'), 'no-level',
  'booking_block with a level spelled differently refuses');
select is(private.booking_block('2027-01-14', '2027-01-11 10:00', null, 2, 'terminale'), 'closed',
  'booking_block with no cutoff hour refuses');
select is(private.booking_block('2027-01-14', '2027-01-11 10:00', '13:35', null, 'terminale'), 'too-far',
  'booking_block with no horizon refuses');
select is(private.booking_block('2027-01-14', '2027-01-11 10:00', '13:35', 2, 'terminale'), null,
  'and with every value given, the same day is bookable');

-- --- Toussaint ------------------------------------------------------------------------

select is(private.toussaint_end('2026-09-14'), '2026-11-01'::date, 'the 2026-2027 break ends on Sunday 1 November');
select is(private.toussaint_end('2027-06-30'), '2026-11-01'::date, 'the same school year until its last day');
-- After the last listed year, whichever it is (Codex #4 S3: true even once
-- next year's calendar is added).
select is(private.toussaint_end((select max(last_day) from private.school_years) + 15), null::date,
  'after the last listed year (next calendar not added yet): no break known');
select is(private.level_blocked('premiere', ((select max(last_day) from private.school_years) + 15) + time '10:00'), false,
  'so no restriction then');
-- With the next year listed (a fictional one, rolled back): the summer before
-- it takes that year's break, so Première waits again.
insert into private.school_years (name, first_day, last_day, toussaint_end)
values ('2098-2099', '2098-09-15', '2099-06-25', '2098-11-02');
select is(private.toussaint_end('2098-07-15'), '2098-11-02'::date, 'in the summer, the coming listed year''s break');
select is(private.level_blocked('premiere', '2098-07-15 10:00'), true, 'so Première waits in that summer');
delete from private.school_years where name = '2098-2099';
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
      where n.nspname in ('private', 'public')
        and not exists (select 1 from pg_depend d
                         where d.classid = 'pg_proc'::regclass and d.objid = p.oid and d.deptype = 'e')
        and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c = 'search_path=""') $$,
  'every function in private and public fixes an empty search_path'
);

select results_eq(
  $$ select p.proname::text collate "default"
       from pg_proc p
       join pg_namespace n on n.oid = p.pronamespace
      where n.nspname in ('private', 'public') and p.prosecdef
      order by 1 $$,
  $$ values ('add_in_person_booking'), ('answer_request'), ('before_user_created'), ('book_slot'),
            ('bookings_holds_check'), ('calendar_guard'), ('cancel_booking'), ('cancel_day'), ('cancel_my_booking'), ('choose_my_class'),
            ('close_day'), ('copy_previous_week'), ('counselor_bookings'), ('counselor_slots'),
            ('delete_my_timetable'), ('identities_guard'), ('link_counselor'), ('list_bookable_slots'), ('list_classes'),
            ('list_days_off'), ('my_bookings'), ('my_role'),
            ('open_day'), ('save_my_timetable'), ('set_cell'), ('slot_holds_check'), ('undo_copy'), ('update_settings'),
            ('users_delete_guard'), ('users_guard'), ('users_profile') $$,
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
