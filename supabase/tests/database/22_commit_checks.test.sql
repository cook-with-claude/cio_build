-- The commit-time hold checks, run the way the app will run them (Codex
-- checkpoint #2, 2026-12-20, B1).
-- The browser calls a server function that runs with the owner's rights
-- (security definer). On Postgres 17, a deferred check runs as whoever is the
-- current user when it fires: at commit, after the function has returned, that
-- is the student's own role. So the checks must work, and still refuse a
-- broken booking, while the student is the current user. The other test files
-- run everything as the owner, which hides this.
-- The functions in test_helpers stand in for book_slot and cancel_my_booking
-- (next steps); they exist only inside this test's transaction.
-- Fake data only (rule 6).
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(10);

-- Deferred, as in a real transaction (the other files switch to immediate).
set constraints all deferred;

-- --- Fake data, written as the owner ----------------------------------------------

-- (Written past sign-in, whose triggers are switched off for this statement
-- only: 50_sign_in tests them.)
set local session_replication_role = replica;
insert into auth.users (id, email) values
  ('00000000-0000-4000-8000-00000000000a', 'eleve.test1@example.test');
set local session_replication_role = origin;
insert into public.profiles (id, email, full_name, class_name, level, class_year) values
  ('00000000-0000-4000-8000-00000000000a', 'eleve.test1@example.test', 'Élève Test 1', 'Terminale B', 'terminale', '2026-2027');
insert into public.slots (id, date, start_time, end_time, kind) values
  ('a0000000-0000-4000-8000-000000000001', '2027-01-11', '08:40', '09:05', 'open'),
  ('a0000000-0000-4000-8000-000000000002', '2027-01-11', '09:05', '09:30', 'open');

create schema test_helpers;

create function test_helpers.book(p_slot uuid, p_booking uuid) returns void
language plpgsql security definer set search_path = '' as $f$
begin
  insert into public.bookings (id, student_id, slot_id, date, start_time, end_time, topic, status, request_id)
  select p_booking, '00000000-0000-4000-8000-00000000000a', s.id, s.date, s.start_time, s.end_time,
         'parcoursup', 'confirmed', gen_random_uuid()
    from public.slots s where s.id = p_slot;
  insert into public.slot_holds (slot_id, booking_id, position) values (p_slot, p_booking, 1);
end
$f$;

create function test_helpers.cancel(p_booking uuid) returns void
language plpgsql security definer set search_path = '' as $f$
begin
  update public.bookings set status = 'cancelled', cancelled_by = 'student', late_reason = 'malade'
   where id = p_booking;
end
$f$;

-- A buggy server function: removes the hold of a booking that stays active.
create function test_helpers.break_hold(p_booking uuid) returns void
language plpgsql security definer set search_path = '' as $f$
begin
  delete from public.slot_holds where booking_id = p_booking;
end
$f$;

grant usage on schema test_helpers to authenticated;
grant execute on all functions in schema test_helpers to authenticated;

select ok(
  (select bool_and(p.prosecdef)
     from pg_proc p
    where p.oid in ('private.bookings_holds_check'::regproc, 'private.slot_holds_check'::regproc)),
  'the two commit-time checks run with the owner''s rights'
);

-- Guards for the next deferred check someone adds (an outbox, a job table...).
select is_empty(
  $$ select t.tgname::text
       from pg_trigger t
       join pg_class c on c.oid = t.tgrelid
       join pg_namespace n on n.oid = c.relnamespace
       join pg_proc p on p.oid = t.tgfoid
      where n.nspname in ('public', 'private')
        and t.tgdeferrable and not t.tgisinternal
        and not p.prosecdef $$,
  'every deferred check in public and private runs with the owner''s rights (else it fails at the student''s commit)'
);
select is_empty(
  $$ select c.relname::text
       from pg_class c join pg_namespace n on n.oid = c.relnamespace
      where n.nspname in ('public', 'private') and c.relforcerowsecurity $$,
  'no table forces row-level security on its owner (the checks read the tables as the owner)'
);

-- --- Student A, signed in -----------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "00000000-0000-4000-8000-00000000000a", "role": "authenticated"}', true);

select lives_ok($$ select test_helpers.book('a0000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001') $$,
  'a student books through a server function');
select lives_ok($$ set constraints all immediate $$,
  'its commit-time checks pass while the student is the current user (Postgres 17)');

set constraints all deferred;
select lives_ok($$ select test_helpers.cancel('b0000000-0000-4000-8000-000000000001') $$,
  'the student cancels through a server function');
select lives_ok($$ set constraints all immediate $$,
  'the cancellation''s commit-time checks pass while the student is the current user');

set constraints all deferred;
select lives_ok($$ select test_helpers.book('a0000000-0000-4000-8000-000000000002', 'b0000000-0000-4000-8000-000000000002') $$,
  'a second booking through a server function');
select lives_ok($$ select test_helpers.break_hold('b0000000-0000-4000-8000-000000000002') $$,
  'a buggy function removes its hold (nothing is checked before commit)');
select throws_ok($$ set constraints all immediate $$, 'P0001', 'booking_holds_invalid',
  'at commit, the broken booking is still refused while the student is the current user');

reset role;

select * from finish();
rollback;
