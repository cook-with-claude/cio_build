-- book_slot and cancel_my_booking, called the way the browser will call them:
-- as a signed-in student (role authenticated, their id in the token), one rule
-- at a time (M1, Codex checkpoint #4; docs/architecture.md 6, 7.2-7.5, 14).
-- The races between two connections are in 41_booking_races.
--
-- The clock: inside this test's transaction only (rolled back at the end),
-- private.now_moment() is replaced by one that returns the moment in the
-- setting test.now, so each check runs at a chosen time: a Beirut time
-- ('2027-01-11 10:00'), or an instant ending in Z for the hour Beirut lives
-- twice in October. The real one is checked in 31_time_rules.
--
-- Fake data only (rule 6). Dates from the official 2026-2027 calendar:
-- Mon 2027-01-11 is "today" for most checks; Wed 13, Thu 14, Fri 15 and the
-- next week are school days; the week of Mon 18 has 30-minute slots, the
-- others 25.
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(132);

-- Each statement's commit-time checks run at its end, so a broken hold shows
-- where it happens.
set constraints all immediate;

create or replace function private.now_moment()
returns timestamptz
language sql
volatile
set search_path = ''
as $$
  select case when current_setting('test.now') ~ 'Z$' then current_setting('test.now')::timestamptz
              else current_setting('test.now')::timestamp at time zone 'Asia/Beirut' end
$$;

select set_config('test.now', '2027-01-11 10:00', true);

-- --- Fake people --------------------------------------------------------------------
-- a1 A, b2 B, 09 I, 10 J, 11 K, 12 L, 13 M, 14 N, aa P, b3 Q, b4 R, b5 S, b6 T,
-- f7 U, c4 V: Terminale, class set for 2026-2027 (V's address is also stored
-- as a counselor's, not linked yet)
-- c3 C: Première; d4 D: no class yet; 08 H: a class from last year
-- e5 E: a counselor account; f6 F: a student who booked a lot; 07 G: no profile
-- ee X: an address off the school's domain (sign-in refuses it: the database checks it too)

-- (Written past sign-in, whose triggers are switched off for this statement
-- only: 50_sign_in tests them.)
set local session_replication_role = replica;
insert into auth.users (id, email)
select ('00000000-0000-4000-8000-0000000000' || k)::uuid, 'eleve.' || k || '@example.test'
  from unnest(array['a1', 'b2', 'c3', 'd4', 'f6', '07', '08', '09', '10', '11', '12', '13', '14', 'aa',
                    'b3', 'b4', 'b5', 'b6', 'f7', 'c4']) k;
insert into auth.users (id, email) values ('00000000-0000-4000-8000-0000000000ee', 'externe.ee@autre.test');
insert into auth.users (id, email) values ('00000000-0000-4000-8000-0000000000e5', 'conseillere.test@example.test');
set local session_replication_role = origin;

insert into public.profiles (id, email, full_name, class_name, level, class_year)
select ('00000000-0000-4000-8000-0000000000' || k)::uuid, 'eleve.' || k || '@example.test',
       'Élève Test ' || k, 'Terminale B', 'terminale', '2026-2027'
  from unnest(array['a1', 'b2', 'f6', '09', '10', '11', '12', '13', '14', 'aa', 'b3', 'b4', 'b5', 'b6', 'f7', 'c4']) k;
insert into public.profiles (id, email, full_name, class_name, level, class_year) values
  ('00000000-0000-4000-8000-0000000000c3', 'eleve.c3@example.test', 'Élève Test C', 'Première A', 'premiere', '2026-2027'),
  ('00000000-0000-4000-8000-0000000000d4', 'eleve.d4@example.test', 'Élève Test D', null, null, null),
  ('00000000-0000-4000-8000-000000000008', 'eleve.08@example.test', 'Élève Test H', 'Terminale A', 'terminale', '2025-2026'),
  ('00000000-0000-4000-8000-0000000000e5', 'conseillere.test@example.test', 'Conseillère Test', null, null, null),
  ('00000000-0000-4000-8000-0000000000ee', 'externe.ee@autre.test', 'Externe Test', 'Terminale B', 'terminale', '2026-2027');

-- The runbook's order: her address, the config row, then the link.
insert into private.counselors (email) values ('conseillere.test@example.test'), ('eleve.c4@example.test');
insert into private.config (allowed_domain, counselor_notify_email) values ('example.test', 'conseillere.test@example.test');
update private.counselors set user_id = '00000000-0000-4000-8000-0000000000e5' where email = 'conseillere.test@example.test';

-- --- Her slots ----------------------------------------------------------------------
insert into public.slots (id, date, start_time, end_time, kind) values
  ('a1000000-0000-4000-8000-000000000001', '2027-01-11', '08:40', '09:05', 'open'),       -- today
  ('a1000000-0000-4000-8000-000000000002', '2027-01-12', '08:40', '09:05', 'open'),       -- tomorrow
  ('a1000000-0000-4000-8000-000000000003', '2027-01-13', '08:40', '09:05', 'open'),
  ('a1000000-0000-4000-8000-000000000004', '2027-01-13', '09:05', '09:30', 'open'),       -- last of its bell period
  ('a1000000-0000-4000-8000-000000000005', '2027-01-13', '10:05', '10:30', 'open'),
  ('a1000000-0000-4000-8000-000000000006', '2027-01-13', '10:30', '10:55', 'open'),       -- the one after it
  ('a1000000-0000-4000-8000-000000000019', '2027-01-13', '11:00', '11:25', 'open'),
  ('a1000000-0000-4000-8000-000000000007', '2027-01-14', '08:40', '09:05', 'open'),
  ('a1000000-0000-4000-8000-000000000008', '2027-01-14', '10:05', '10:30', 'protected'),
  ('a1000000-0000-4000-8000-000000000010', '2027-01-14', '13:35', '14:00', 'open'),
  ('a1000000-0000-4000-8000-000000000011', '2027-01-14', '14:00', '14:25', 'protected'),
  ('a1000000-0000-4000-8000-000000000020', '2027-01-14', '11:00', '11:25', 'open'),
  ('a1000000-0000-4000-8000-000000000015', '2027-01-14', '14:30', '14:55', 'open'),
  ('a1000000-0000-4000-8000-000000000009', '2027-01-15', '08:40', '09:05', 'open'),
  ('a1000000-0000-4000-8000-000000000016', '2027-01-15', '10:05', '10:30', 'open'),
  ('a1000000-0000-4000-8000-000000000017', '2027-01-15', '10:30', '10:55', 'open'),
  ('a1000000-0000-4000-8000-000000000012', '2027-01-18', '08:40', '09:10', 'open'),       -- a 30-minute week
  ('a1000000-0000-4000-8000-000000000018', '2027-01-19', '08:40', '09:10', 'open'),
  ('a1000000-0000-4000-8000-000000000021', '2027-01-20', '08:40', '09:10', 'open'),
  ('a1000000-0000-4000-8000-000000000022', '2027-01-15', '13:35', '14:00', 'open'),
  ('a1000000-0000-4000-8000-000000000023', '2027-01-15', '14:00', '14:25', 'open'),       -- held by a walk-in below
  ('a1000000-0000-4000-8000-000000000024', '2027-01-13', '13:35', '14:00', 'open'),
  ('a1000000-0000-4000-8000-000000000025', '2027-01-13', '14:00', '14:25', 'open'),
  ('a1000000-0000-4000-8000-000000000026', '2027-01-25', '08:40', '09:05', 'open'),
  ('a1000000-0000-4000-8000-000000000027', '2027-01-25', '09:05', '09:30', 'open'),
  ('a1000000-0000-4000-8000-000000000028', '2027-01-27', '08:40', '09:05', 'open'),
  ('a1000000-0000-4000-8000-000000000030', '2027-01-27', '10:05', '10:30', 'open'),
  ('a1000000-0000-4000-8000-000000000031', '2027-01-27', '10:30', '10:55', 'open'),       -- the one after it
  ('a1000000-0000-4000-8000-000000000032', '2027-01-28', '10:05', '10:30', 'open'),
  ('a1000000-0000-4000-8000-000000000033', '2027-01-28', '10:30', '10:55', 'open'),       -- the one after it
  ('a1000000-0000-4000-8000-000000000029', '2026-11-03', '08:40', '09:05', 'open'),       -- after the October clock change
  ('a1000000-0000-4000-8000-000000000013', '2027-01-26', '08:40', '09:05', 'open'),       -- beyond the horizon
  ('a1000000-0000-4000-8000-000000000014', '2026-10-21', '08:40', '09:05', 'open');       -- before the Toussaint break ends

-- --- Who may call ------------------------------------------------------------------------

set local role anon;
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'parcoursup', null, null, null, gen_random_uuid()) $$,
  '42501', null, 'signed out (anon): book_slot can''t even be called');
select throws_ok($$ select public.cancel_my_booking(gen_random_uuid(), null) $$,
  '42501', null, 'signed out (anon): cancel_my_booking can''t even be called');
reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"role": "authenticated"}', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'not_signed_in', 'a token without a user: not_signed_in');
select throws_ok($$ select public.cancel_my_booking(gen_random_uuid(), null) $$,
  'P0001', 'not_signed_in', 'cancelling without a user: not_signed_in');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000007", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000007', 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'no_profile', 'an account with no profile: no_profile');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000e5", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000007', 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'not_a_student', 'a counselor account can''t book: not_a_student');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000c4", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot(gen_random_uuid(), 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'slot_not_available', 'a counselor address not linked yet: still a student''s account (only the slot is refused)');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000d4", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000007', 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'class_unknown', 'a student whose class isn''t known: class_unknown');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000008", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000007', 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'class_unknown', 'a class set for last school year: class_unknown');

-- An address off the school's domain, with a profile and a class (it should
-- never get one: the database refuses it on its own, Codex #4 B4), and a
-- booking written for it by hand: nothing about the booking comes back.
reset role;
with b as (
  insert into public.bookings (student_id, date, start_time, end_time, topic, status, cancelled_by, request_id)
  values ('00000000-0000-4000-8000-0000000000ee', '2027-01-14', '08:40', '09:05', 'sat', 'cancelled', 'student',
          'cee00000-0000-4000-8000-000000000001')
  returning id)
select set_config('test.ee_booking', (select id::text from b), true);
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000ee", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000007', 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'not_school_account', 'an address off the school''s domain can''t book: not_school_account');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000007', 'parcoursup', null, null, null,
                                             'cee00000-0000-4000-8000-000000000001') $$,
  'P0001', 'not_school_account', 'nor get its booking back through a retry');
select throws_ok(format('select public.cancel_my_booking(%L, null)', current_setting('test.ee_booking')),
  'P0001', 'not_school_account', 'nor cancel it');

-- A refusal about the caller doesn't depend on the slot sent (Codex #4 B5).
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000d4", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot(gen_random_uuid(), 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'class_unknown', 'no class yet, an unknown slot: class_unknown, as for a real one');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000008', 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'class_unknown', 'no class yet, her protected time: class_unknown too');

-- --- Student A, Monday 11 January 10:00 ----------------------------------------------------

select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000a1", "role": "authenticated"}', true);

select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'parcoursup', null, null, null, null) $$,
  'P0001', 'request_id_required', 'no request id: refused');
select throws_ok($$ select public.book_slot(gen_random_uuid(), 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'slot_not_available', 'an unknown slot: slot_not_available');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000008', 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'slot_not_available', 'her protected time: slot_not_available (the same answer, nothing leaks)');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000001', 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'day_closed', 'today: day_closed (no same-day booking)');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000002', 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'day_closed', 'tomorrow (Tuesday closed on Sunday at 13:35): day_closed');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000013', 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'too_far', 'Tuesday 26, beyond today + 14 days: too_far');

select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', null, null, null, null, gen_random_uuid()) $$,
  'P0001', 'topic_invalid', 'no topic: topic_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'inconnu', null, null, null, gen_random_uuid()) $$,
  'P0001', 'topic_invalid', 'a topic not in any list: topic_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'specialites', null, null, null, gen_random_uuid()) $$,
  'P0001', 'topic_invalid', 'a Première/Seconde topic for a Terminale student: topic_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'autre', null, null, null, gen_random_uuid()) $$,
  'P0001', 'other_text_invalid', '« Autre » with no words: other_text_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'autre', '   ', null, null, gen_random_uuid()) $$,
  'P0001', 'other_text_invalid', '« Autre » with spaces only: other_text_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'autre', repeat('a', 26), null, null, gen_random_uuid()) $$,
  'P0001', 'other_text_invalid', '« Autre » with 26 characters: other_text_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'autre', E'Stage\nété', null, null, gen_random_uuid()) $$,
  'P0001', 'other_text_invalid', '« Autre » with a line break: other_text_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'autre', E'Sta\u200Bge', null, null, gen_random_uuid()) $$,
  'P0001', 'other_text_invalid', '« Autre » with an invisible character: other_text_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'parcoursup', 'Bonjour', null, null, gen_random_uuid()) $$,
  'P0001', 'other_text_invalid', 'words with a topic from the list: other_text_invalid (rule 2)');

select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000003', 'parcoursup', null, null, null,
                           'c1000000-0000-4000-8000-000000000001')->>'status'),
  'pending', 'A books Wednesday 08:40: a request (approval mode is on by default)');
reset role;
select results_eq(
  $$ select status, source, date, start_time, end_time, topic, created_at
       from public.bookings where student_id = '00000000-0000-4000-8000-0000000000a1' $$,
  $$ values ('pending'::text, 'online'::text, date '2027-01-13', time '08:40', time '09:05', 'parcoursup'::text,
             '2027-01-11 10:00+02'::timestamptz) $$,
  'the booking is stored with its time copied, and the moment of the call (race 5 in 41 shows it is read after the locks)');
select ok(exists (select 1 from public.slot_holds h join public.bookings b on b.id = h.booking_id
                   where b.student_id = '00000000-0000-4000-8000-0000000000a1'
                     and h.slot_id = 'a1000000-0000-4000-8000-000000000003' and h.position = 1),
  'it holds its slot');
set local role authenticated;

select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000003', 'parcoursup', null, null, null,
                           'c1000000-0000-4000-8000-000000000001')->>'status'),
  'pending', 'the same request again (a lost reply): the same booking, as it is now');
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000007', 'sat', null, null, null,
                           'c1000000-0000-4000-8000-000000000001')->>'date'),
  '2027-01-13', 'a retry is recognised by its request id before anything about the slot');
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000003', 'parcoursup', null, null, null,
                           'c1000000-0000-4000-8000-000000000002')->>'start_time'),
  '08:40', 'a second tap on the same slot (another request id): the booking already there');
reset role;
select is((select count(*)::int from public.bookings where student_id = '00000000-0000-4000-8000-0000000000a1'), 1,
  'after three calls, still one booking');
set local role authenticated;
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000007', 'parcoursup', null, null, null, gen_random_uuid()) $$,
  'P0001', 'one_booking_limit', 'a second upcoming booking: one_booking_limit (a request counts)');

-- --- Student B -------------------------------------------------------------------------------

select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000b2", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'slot_not_available', 'B on A''s slot: slot_not_available');
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000007', 'autre', '  Stage d''été  ', null, null,
                           'c2000000-0000-4000-8000-000000000001')->>'topic_other'),
  'Stage d''été', 'B books Thursday 08:40 with « Autre »: spaces around the words are trimmed');
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000007', 'autre', 'Stage d''été', null, null,
                           'c2000000-0000-4000-8000-000000000002')->>'status'),
  'pending', 'B taps again (another request id): the booking already there');
-- B tries A's booking: the same answer as a booking that doesn't exist.
reset role;
create temporary table ids as
  select id, student_id from public.bookings where student_id in ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000b2');
grant select on ids to authenticated;
set local role authenticated;
select throws_ok(
  format('select public.cancel_my_booking(%L, null)',
         (select id from ids where student_id = '00000000-0000-4000-8000-0000000000a1')),
  'P0001', 'booking_not_found', 'B cancels A''s booking: booking_not_found');
select throws_ok($$ select public.cancel_my_booking(gen_random_uuid(), null) $$,
  'P0001', 'booking_not_found', 'B cancels a booking that doesn''t exist: the same answer');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000019', 'sat', null, null, null,
                                             'c1000000-0000-4000-8000-000000000001') $$,
  'P0001', 'one_booking_limit', 'B sends A''s request id: B''s own rules answer, never A''s booking');
reset role;
select is((select status from public.bookings where student_id = '00000000-0000-4000-8000-0000000000a1'), 'pending',
  'A''s booking is untouched');
set local role authenticated;

-- --- Longer appointments (I, J, K) ---------------------------------------------------------------

select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000009", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000004', 'sat', null, 'dossier', null, gen_random_uuid()) $$,
  'P0001', 'long_not_available', 'longer time on the last slot of a bell period (09:05, next at 09:30 crosses 09:35): long_not_available');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000010', 'sat', null, 'dossier', null, gen_random_uuid()) $$,
  'P0001', 'long_not_available', 'longer time when the next slot is protected: long_not_available');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000019', 'sat', null, 'dossier', null, gen_random_uuid()) $$,
  'P0001', 'long_not_available', 'longer time when there is no next slot (closed): long_not_available');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000005', 'sat', null, 'inconnu', null, gen_random_uuid()) $$,
  'P0001', 'long_reason_invalid', 'a longer-time reason not in the list: long_reason_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000005', 'sat', null, 'autre', null, gen_random_uuid()) $$,
  'P0001', 'long_reason_invalid', '« autre » longer-time reason with no words: long_reason_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000005', 'sat', null, 'autre', repeat('b', 31), gen_random_uuid()) $$,
  'P0001', 'long_reason_invalid', '« autre » longer-time reason with 31 characters: long_reason_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000005', 'sat', null, 'autre', '   ', gen_random_uuid()) $$,
  'P0001', 'long_reason_invalid', '« autre » longer-time reason with spaces only: long_reason_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000005', 'sat', null, 'autre', E'Trois\ndossiers', gen_random_uuid()) $$,
  'P0001', 'long_reason_invalid', '« autre » longer-time reason with a line break: long_reason_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000005', 'sat', null, 'autre', E'Trois dos\u200Bsiers', gen_random_uuid()) $$,
  'P0001', 'long_reason_invalid', '« autre » longer-time reason with an invisible character: long_reason_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000005', 'sat', null, 'dossier', 'Trois dossiers', gen_random_uuid()) $$,
  'P0001', 'long_reason_invalid', 'words with a fixed longer-time reason: long_reason_invalid');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000005', 'sat', null, null, 'Trois dossiers', gen_random_uuid()) $$,
  'P0001', 'long_reason_invalid', 'longer-time words without asking for a longer time: long_reason_invalid');
reset role;
select is_empty($$ select 1 from public.bookings where student_id = '00000000-0000-4000-8000-000000000009'
                   union all select 1 from public.slot_holds where slot_id = 'a1000000-0000-4000-8000-000000000005' $$,
  'after these refusals nothing is stored: no booking, and Wednesday 10:05 is still free');
set local role authenticated;
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000005', 'sat', null, 'autre', 'Trois dossiers',
                           'c9000000-0000-4000-8000-000000000001')->>'long_status'),
  'requested', 'I books Wednesday 10:05 and asks for 50 minutes (10:30 is open and free)');
reset role;
select ok(not exists (select 1 from public.slot_holds where slot_id = 'a1000000-0000-4000-8000-000000000006'),
  'the next slot is not held: others can still book it');
set local role authenticated;

select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000010", "role": "authenticated"}', true);
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000006', 'sat', null, null, null,
                           'c1000000-0000-4000-8000-000000000010')->>'status'),
  'pending', 'J books 10:30, the slot I asked for as extra time');
reset role;
select results_eq(
  $$ select status, long_status, long_reason, long_reason_other from public.bookings
      where student_id = '00000000-0000-4000-8000-000000000009' $$,
  $$ values ('pending'::text, 'dropped'::text, 'autre'::text, 'Trois dossiers'::text) $$,
  'I''s longer time can no longer be granted: dropped; the 25-minute request stays');
set local role authenticated;

-- F: the next slot is already taken (a walk-in she recorded), then a granted
-- 50 minutes cancelled before the cutoff.
reset role;
with b as (
  insert into public.bookings (source, slot_id, date, start_time, end_time, status, request_id)
  values ('in_person', 'a1000000-0000-4000-8000-000000000023', '2027-01-15', '14:00', '14:25', 'confirmed', gen_random_uuid())
  returning id, slot_id)
insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000f6", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000022', 'sat', null, 'dossier', null, gen_random_uuid()) $$,
  'P0001', 'long_not_available', 'longer time when the next slot is taken: long_not_available');
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000024', 'sat', null, 'decision', null,
                           'cf600000-0000-4000-8000-000000000002')->>'long_status'),
  'requested', 'F asks for 50 minutes on Wednesday 13:35');
reset role;
with b as (
  update public.bookings set long_status = 'granted', status = 'confirmed', end_time = '14:25'
   where request_id = 'cf600000-0000-4000-8000-000000000002'
  returning id)
insert into public.slot_holds (slot_id, booking_id, position)
select 'a1000000-0000-4000-8000-000000000025', id, 2 from b;
select set_config('test.f_booking', (select id::text from public.bookings where request_id = 'cf600000-0000-4000-8000-000000000002'), true);
set local role authenticated;
select is(
  (select public.cancel_my_booking(current_setting('test.f_booking')::uuid, null) ->> 'status'),
  'cancelled', 'F cancels the granted 50 minutes before the cutoff');
reset role;
select ok(
  (select count(*) = 2 from public.slots
    where id in ('a1000000-0000-4000-8000-000000000024', 'a1000000-0000-4000-8000-000000000025') and kind = 'open')
  and not exists (select 1 from public.slot_holds
                   where slot_id in ('a1000000-0000-4000-8000-000000000024', 'a1000000-0000-4000-8000-000000000025')),
  'a free cancellation of 50 minutes reopens both slots');
set local role authenticated;

select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000011", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000012', 'sat', null, 'dossier', null, gen_random_uuid()) $$,
  'P0001', 'long_not_available', 'longer time in a 30-minute week: long_not_available (only two 25-minute slots make 50)');

-- Approval mode off: confirmed at once.
reset role;
update public.settings set approval_mode = false;
set local role authenticated;
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000016', 'sat', null, null, null,
                           'c1100000-0000-4000-8000-000000000001')->>'status'),
  'confirmed', 'approval mode off: K''s booking is confirmed at once');
reset role;
update public.settings set approval_mode = true;

-- Maintenance switch on: no new booking, but cancelling stays possible.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000b6", "role": "authenticated"}', true);
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000021', 'sat', null, null, null,
                           'cb600000-0000-4000-8000-000000000001')->>'status'),
  'pending', 'T books Wednesday 20 at 08:40');
reset role;
select set_config('test.t_booking', (select id::text from public.bookings where student_id = '00000000-0000-4000-8000-0000000000b6'), true);
update private.config set maintenance = true;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000012", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000017', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'maintenance', 'maintenance switch on: maintenance');
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000b6", "role": "authenticated"}', true);
select is(
  (select public.cancel_my_booking(current_setting('test.t_booking')::uuid, null) ->> 'status'),
  'cancelled', 'maintenance switch on: T can still cancel (the slot reopens)');
reset role;
update private.config set maintenance = false;

-- A school closure added after her slots were opened (its guard switched off:
-- the day still has an appointment, which a real closure cancels first).
set local session_replication_role = replica;
insert into private.days_off (day, label, source) values ('2027-01-15', 'Fermeture test', 'closure');
set local session_replication_role = origin;
set local role authenticated;
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000009', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'not_school_day', 'a day closed by the school after the slot was opened: not_school_day');

-- N books Thursday 14:30 (cancelled later, on a recorded closure).
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000014", "role": "authenticated"}', true);
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000015', 'metiers', null, null, null,
                           'c1400000-0000-4000-8000-000000000001')->>'status'),
  'pending', 'N books Thursday 14:30');
select is(
  (select count(*)::int from (select public.book_slot('a1000000-0000-4000-8000-000000000015', 'metiers', null, null, null,
                                                      gen_random_uuid()) from generate_series(1, 10)) t),
  10, 'N taps 10 more times (new ids each time): 10 answers');
reset role;
select is((select count(*)::int from private.booking_retries r join public.bookings b on b.id = r.booking_id
            where b.student_id = '00000000-0000-4000-8000-000000000014'), 5,
  'only 5 of those ids are kept (no unlimited rows)');
set local role authenticated;

-- --- Première student C, before and after the Toussaint break -------------------------------------

select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000c3", "role": "authenticated"}', true);
select set_config('test.now', '2026-10-19 10:00', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000014', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'terminale_only', 'a Première student before the end of the Toussaint break: terminale_only');
select set_config('test.now', '2027-01-11 10:00', true);
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000020', 'specialites', null, null, null,
                           'cc300000-0000-4000-8000-000000000001')->>'status'),
  'pending', 'the same student in January, with a Première topic: booked');

-- --- Around the cutoff (13:35), Monday 11 January ------------------------------------------------

select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000012", "role": "authenticated"}', true);
select set_config('test.now', '2027-01-11 13:34:59', true);
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000004', 'sat', null, null, null,
                           'c1200000-0000-4000-8000-000000000001')->>'status'),
  'pending', 'at 13:34:59, Wednesday can still be booked');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000013", "role": "authenticated"}', true);
select set_config('test.now', '2027-01-11 13:35', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000019', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'day_closed', 'at 13:35 (a dialog opened before, confirmed now), Wednesday: day_closed (Codex #4 S7)');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000010', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'same_week_closed', 'at 13:35, Thursday of this week: same_week_closed');
-- On a closed day every slot gets the day's answer: a free one, a taken one
-- and her protected time can't be told apart (Codex #4 B5).
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'day_closed', 'at 13:35, A''s slot on Wednesday: day_closed, as for a free one');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000007', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'same_week_closed', 'at 13:35, B''s slot on Thursday: same_week_closed, as for a free one');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000008', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'same_week_closed', 'at 13:35, her protected time on Thursday: same_week_closed too');
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000012', 'sat', null, null, null,
                           'c1300000-0000-4000-8000-000000000001')->>'status'),
  'pending', 'at 13:35, Monday of next week can still be booked');

-- A request on a day past its cutoff reads as accepted, before the tick writes it.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000a1", "role": "authenticated"}', true);
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000003', 'parcoursup', null, null, null,
                           'c1000000-0000-4000-8000-000000000001') - 'id' - 'date' - 'start_time' - 'end_time'),
  '{"status": "confirmed", "auto_accepted": true, "topic": "parcoursup", "topic_other": null,
    "long_status": null, "cancelled_by": null, "late_reason": null}'::jsonb,
  'after the cutoff, A''s waiting request reads as confirmed, accepted automatically (effective status)');
reset role;
update public.bookings set long_status = 'requested' where student_id = '00000000-0000-4000-8000-000000000009';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000009", "role": "authenticated"}', true);
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000005', 'sat', null, 'autre', 'Trois dossiers',
                           'c9000000-0000-4000-8000-000000000001')->>'long_status'),
  'dropped', 'and a longer time still waiting there reads as dropped (the cutoff settles it at 25 minutes)');

-- --- Cancelling ------------------------------------------------------------------------------------

-- B, Monday 13:00: Thursday's cutoff is Tuesday 13:35, so free.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000b2", "role": "authenticated"}', true);
select set_config('test.now', '2027-01-11 13:00', true);
select is(
  (select public.cancel_my_booking((select id from ids where student_id = '00000000-0000-4000-8000-0000000000b2'), 'malade')
     ->> 'status'),
  'cancelled', 'B cancels before the cutoff');
reset role;
select results_eq(
  $$ select b.status, b.cancelled_by, b.late_reason, b.slot_id from public.bookings b
      where b.student_id = '00000000-0000-4000-8000-0000000000b2' $$,
  $$ values ('cancelled'::text, 'student'::text, null::text, 'a1000000-0000-4000-8000-000000000007'::uuid) $$,
  'free cancellation: no reason stored, even one sent anyway (rule 2)');
select ok(exists (select 1 from public.slots where id = 'a1000000-0000-4000-8000-000000000007' and kind = 'open')
          and not exists (select 1 from public.slot_holds where slot_id = 'a1000000-0000-4000-8000-000000000007'),
  'the slot is open and free again for others');
select set_config('test.updated', (select updated_at::text from public.bookings where student_id = '00000000-0000-4000-8000-0000000000b2'), true);
set local role authenticated;
select is(
  (select public.cancel_my_booking((select id from ids where student_id = '00000000-0000-4000-8000-0000000000b2'), null)
     ->> 'cancelled_by'),
  'student', 'cancelling again (a lost reply): success, the booking as it is');
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000007', 'autre', 'Stage d''été', null, null,
                           'c2000000-0000-4000-8000-000000000001')->>'status'),
  'cancelled', 'B''s booking tap retried after the cancellation: « annulé », not « confirmé »');
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000007', 'autre', 'Stage d''été', null, null,
                           'c2000000-0000-4000-8000-000000000002')->>'status'),
  'cancelled', 'B''s second tap retried after the cancellation: the cancelled booking too, never a new one (Codex #4 B1)');
reset role;
select is((select updated_at::text from public.bookings where student_id = '00000000-0000-4000-8000-0000000000b2'),
  current_setting('test.updated'), 'and nothing is written the second time');
select ok((select count(*) = 1 from public.bookings where student_id = '00000000-0000-4000-8000-0000000000b2')
          and not exists (select 1 from public.slot_holds where slot_id = 'a1000000-0000-4000-8000-000000000007'),
  'B still has one booking, cancelled, and the slot is free');

-- A, Monday 13:40: Wednesday closed at 13:35, so a late cancellation (the
-- waiting request counts as accepted).
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000a1", "role": "authenticated"}', true);
select set_config('test.now', '2027-01-11 13:40', true);
select throws_ok(
  format('select public.cancel_my_booking(%L, null)', (select id from ids where student_id = '00000000-0000-4000-8000-0000000000a1')),
  'P0001', 'reason_required', 'after the cutoff, no reason: reason_required');
select throws_ok(
  format('select public.cancel_my_booking(%L, %L)', (select id from ids where student_id = '00000000-0000-4000-8000-0000000000a1'), 'fatigue'),
  'P0001', 'reason_required', 'after the cutoff, a reason not in the list: reason_required');
select throws_ok(
  format('select public.cancel_my_booking(%L, %L)', (select id from ids where student_id = '00000000-0000-4000-8000-0000000000a1'), 'Malade'),
  'P0001', 'reason_required', 'the reasons are ids, not the screen''s words: reason_required');
select is(
  (select public.cancel_my_booking((select id from ids where student_id = '00000000-0000-4000-8000-0000000000a1'), 'controle')
     - 'id' - 'date' - 'start_time' - 'end_time'),
  '{"status": "cancelled", "auto_accepted": true, "topic": null, "topic_other": null,
    "long_status": null, "cancelled_by": "student", "late_reason": null}'::jsonb,
  'with « Contrôle ou examen »: cancelled late; the topic and the reason aren''t sent back (rule 2)');
reset role;
select results_eq(
  $$ select b.status, b.cancelled_by, b.late_reason, b.slot_id from public.bookings b
      where b.student_id = '00000000-0000-4000-8000-0000000000a1' $$,
  $$ values ('cancelled'::text, 'student'::text, 'controle'::text, null::uuid) $$,
  'late cancellation: the reason is kept, the booking keeps its time');
select is((select auto_accepted from public.bookings where student_id = '00000000-0000-4000-8000-0000000000a1'), true,
  'the request it was is stored as accepted automatically, as the student saw it');
select ok(not exists (select 1 from public.slots where id = 'a1000000-0000-4000-8000-000000000003'),
  'and the slot closes (her free time: no row)');
select is((select start_time from public.bookings where student_id = '00000000-0000-4000-8000-0000000000a1'), '08:40'::time,
  'the cancelled booking keeps its own copy of the time for her list');
set local role authenticated;
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000003', 'parcoursup', null, null, null,
                           'c1000000-0000-4000-8000-000000000001')->>'status'),
  'cancelled', 'A''s booking tap retried after the late cancellation deleted its slot: the cancelled booking');
reset role;

-- L, Wednesday 09:05: the session has started.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000012", "role": "authenticated"}', true);
select set_config('test.now', '2027-01-13 09:04:59', true);
reset role;
select set_config('test.l_booking', (select id::text from public.bookings where student_id = '00000000-0000-4000-8000-000000000012'), true);
set local role authenticated;
select set_config('test.now', '2027-01-13 09:05', true);
select throws_ok(
  format('select public.cancel_my_booking(%L, %L)', current_setting('test.l_booking'), 'malade'),
  'P0001', 'session_started', 'from the session''s start: session_started');
select set_config('test.now', '2027-01-13 09:04:59', true);
select is(
  (select public.cancel_my_booking(current_setting('test.l_booking')::uuid, 'malade') ->> 'status'),
  'cancelled', 'one second before, still possible (late, with a reason)');

-- K's appointment granted at 50 minutes (by hand here; her answer_request comes
-- later), then cancelled late: both slots close.
reset role;
with b as (
  update public.bookings set long_status = 'granted', long_reason = 'dossier', end_time = '10:55'
   where student_id = '00000000-0000-4000-8000-000000000011'
  returning id)
insert into public.slot_holds (slot_id, booking_id, position)
select 'a1000000-0000-4000-8000-000000000017', id, 2 from b;
select set_config('test.k_booking', (select id::text from public.bookings where student_id = '00000000-0000-4000-8000-000000000011'), true);
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000011", "role": "authenticated"}', true);
select set_config('test.now', '2027-01-14 18:00', true);
select is(
  (select public.cancel_my_booking(current_setting('test.k_booking')::uuid, 'cours') ->> 'status'),
  'cancelled', 'K cancels the 50-minute appointment late');
reset role;
select ok(not exists (select 1 from public.slots
                       where id in ('a1000000-0000-4000-8000-000000000016', 'a1000000-0000-4000-8000-000000000017')),
  'both of its slots close');

-- --- One upcoming booking ends with the session ---------------------------------------------------

-- J holds Wednesday 10:30-10:55.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000010", "role": "authenticated"}', true);
select set_config('test.now', '2027-01-13 10:54:59', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000018', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'one_booking_limit', 'during their session (10:54:59): one_booking_limit');
select set_config('test.now', '2027-01-13 10:55', true);
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000018', 'sat', null, null, null,
                           'c1000000-0000-4000-8000-000000000011')->>'status'),
  'pending', 'from the end of their session (10:55): the next booking is allowed (Q10)');

-- P holds a 50-minute session, Monday 25, 08:40-09:30 (granted).
reset role;
with b as (
  insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status,
                               long_status, long_reason, request_id)
  values ('00000000-0000-4000-8000-0000000000aa', 'a1000000-0000-4000-8000-000000000026', '2027-01-25', '08:40', '09:30',
          'sat', 'confirmed', 'granted', 'dossier', gen_random_uuid())
  returning id)
insert into public.slot_holds (slot_id, booking_id, position)
select 'a1000000-0000-4000-8000-000000000026'::uuid, id, 1 from b
union all
select 'a1000000-0000-4000-8000-000000000027'::uuid, id, 2 from b;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000aa", "role": "authenticated"}', true);
select set_config('test.now', '2027-01-25 09:29:59', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000028', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'one_booking_limit', 'during the second half of a 50-minute session (09:29:59): one_booking_limit');
select set_config('test.now', '2027-01-25 09:30', true);
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000028', 'sat', null, null, null,
                           'caa00000-0000-4000-8000-000000000001')->>'status'),
  'pending', 'from its end (09:30): allowed');
select set_config('test.now', '2027-01-13 10:55', true);

-- The table's own lock, past the functions (a buggy server function).
reset role;
select throws_ok($$
  with b as (
    insert into public.bookings (student_id, slot_id, date, start_time, end_time, topic, status, request_id)
    values ('00000000-0000-4000-8000-000000000010', 'a1000000-0000-4000-8000-000000000019',
            '2027-01-13', '11:00', '11:25', 'sat', 'confirmed', gen_random_uuid())
    returning id, slot_id)
  insert into public.slot_holds (slot_id, booking_id, position) select slot_id, id, 1 from b
$$, 'P0001', 'one_booking_limit', 'written straight into the table, a second upcoming booking is refused too');
select lives_ok($$
  insert into public.bookings (student_id, date, start_time, end_time, topic, status, cancelled_by, request_id)
  values ('00000000-0000-4000-8000-000000000010', '2027-01-14', '11:00', '11:25', 'sat', 'cancelled', 'counselor', gen_random_uuid())
$$, 'a cancelled row for the same student is not counted');
select throws_ok($$
  update public.bookings set date = '2027-01-21'
   where student_id = '00000000-0000-4000-8000-000000000010' and date = '2027-01-13'
$$, 'P0001', 'one_booking_limit',
  'J''s ended session moved straight in the table to a later day, while J holds another: refused too (Codex #4 S1)');
select ok(
  exists (select 1 from pg_trigger where tgname = 'bookings_one_upcoming' and tgenabled = 'O'),
  'the « one upcoming booking » trigger is on');

-- --- The 24-hour limit ------------------------------------------------------------------------------

-- F booked and cancelled five times in the last 24 hours.
insert into public.bookings (student_id, date, start_time, end_time, topic, status, cancelled_by, request_id, created_at)
select '00000000-0000-4000-8000-0000000000f6', '2027-01-14', '08:40', '09:05', 'sat', 'cancelled', 'student',
       gen_random_uuid(), timestamptz '2027-01-13 11:00+02' - g * interval '1 hour'
  from generate_series(1, 5) g;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000f6", "role": "authenticated"}', true);
select set_config('test.now', '2027-01-13 11:00', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000021', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'too_many_bookings', 'a sixth booking within 24 hours, cancelled ones counted: too_many_bookings');
reset role;
update public.bookings set created_at = timestamptz '2027-01-12 11:00+02'
 where student_id = '00000000-0000-4000-8000-0000000000f6' and created_at = timestamptz '2027-01-13 06:00+02';
set local role authenticated;
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000021', 'sat', null, null, null,
                           'cf600000-0000-4000-8000-000000000001')->>'status'),
  'pending', 'once the oldest is exactly 24 hours old: allowed');
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000021', 'sat', null, null, null,
                           'cf600000-0000-4000-8000-000000000001')->>'status'),
  'pending', 'a retry of that booking is not counted as a new one');

-- The night Lebanon goes back to winter time (Sat 24 to Sun 25 October 2026),
-- 23:00-00:00 happens twice: 20:30 UTC and 21:30 UTC both read 23:30 in
-- Beirut. U booked and cancelled five times on Friday at 23:45 (20:45 UTC).
-- At the first 23:30, only 23 h 45 min have passed (Codex #4 B2).
reset role;
insert into public.bookings (student_id, date, start_time, end_time, topic, status, cancelled_by, request_id, created_at)
select '00000000-0000-4000-8000-0000000000f7', '2026-11-03', '08:40', '09:05', 'sat', 'cancelled', 'student',
       gen_random_uuid(), timestamptz '2026-10-23 20:45Z'
  from generate_series(1, 5);
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000f7", "role": "authenticated"}', true);
select set_config('test.now', '2026-10-24T20:30:00Z', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000029', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'too_many_bookings', 'at the first 23:30 of 24 October (20:30 UTC), less than 24 hours: too_many_bookings');
select set_config('test.now', '2026-10-24T21:30:00Z', true);
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000029', 'sat', null, null, null,
                           'cf700000-0000-4000-8000-000000000001')->>'status'),
  'pending', 'at the second 23:30 (21:30 UTC), 24 h 45 min: allowed');
reset role;
select is((select created_at from public.bookings where request_id = 'cf700000-0000-4000-8000-000000000001'),
  timestamptz '2026-10-24 21:30Z', 'and it is stored at the real instant, not an hour off');
set local role authenticated;
select set_config('test.now', '2027-01-13 11:00', true);

-- --- Longer appointments: more cases (Monday 25 January 10:00) -------------------------------------

-- Q asks for 50 minutes on Wednesday 27 at 10:05; R takes 10:30; R cancels:
-- Q's longer time stays dropped (Codex #4 S6).
select set_config('test.now', '2027-01-25 10:00', true);
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000b3", "role": "authenticated"}', true);
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000030', 'sat', null, 'dossier', null,
                           'cb300000-0000-4000-8000-000000000001')->>'long_status'),
  'requested', 'Q asks for 50 minutes on Wednesday 27, 10:05');
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000b4", "role": "authenticated"}', true);
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000031', 'sat', null, null, null,
                           'cb400000-0000-4000-8000-000000000001')->>'status'),
  'pending', 'R takes 10:30');
reset role;
select set_config('test.r_booking', (select id::text from public.bookings where student_id = '00000000-0000-4000-8000-0000000000b4'), true);
set local role authenticated;
select is(
  (select public.cancel_my_booking(current_setting('test.r_booking')::uuid, null) ->> 'status'),
  'cancelled', 'R cancels before the cutoff: 10:30 is free again');
reset role;
select is((select long_status from public.bookings where student_id = '00000000-0000-4000-8000-0000000000b3'), 'dropped',
  'Q''s longer time stays dropped (« dropped » is final)');

-- Approval mode off: a longer request is confirmed at 25 minutes, its longer
-- time still waiting for her (Codex #4 S6); cancelled before the cutoff, the
-- waiting longer time is stored as dropped (Codex #4 S8).
update public.settings set approval_mode = false;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000b5", "role": "authenticated"}', true);
select is(
  (select public.book_slot('a1000000-0000-4000-8000-000000000032', 'sat', null, 'plusieurs_sujets', null,
                           'cb500000-0000-4000-8000-000000000001') - 'id' - 'date' - 'topic' - 'topic_other'
                                                                   - 'cancelled_by' - 'late_reason'),
  '{"status": "confirmed", "auto_accepted": false, "start_time": "10:05", "end_time": "10:30",
    "long_status": "requested"}'::jsonb,
  'approval mode off, 50 minutes asked: confirmed at 25 minutes, the longer time waiting for her');
reset role;
update public.settings set approval_mode = true;
select set_config('test.s_booking', (select id::text from public.bookings where student_id = '00000000-0000-4000-8000-0000000000b5'), true);
set local role authenticated;
select is(
  (select public.cancel_my_booking(current_setting('test.s_booking')::uuid, null) ->> 'long_status'),
  'dropped', 'S cancels before the cutoff: the waiting longer time is stored as dropped');
reset role;
select is((select long_status from public.bookings where student_id = '00000000-0000-4000-8000-0000000000b5'), 'dropped',
  'and stored so');

-- --- A day recorded as closed stays closed when she moves the hour later ---------------------------

reset role;
insert into private.days_closed (day, closed_at, list_due_at)
values ('2027-01-14', '2027-01-12 13:35+02', '2027-01-12 13:40+02');
update public.settings set cutoff_time = '15:00';
set local role authenticated;
select set_config('test.now', '2027-01-12 14:00', true);
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000014", "role": "authenticated"}', true);
reset role;
select set_config('test.n_booking', (select id::text from public.bookings where student_id = '00000000-0000-4000-8000-000000000014'), true);
set local role authenticated;
select throws_ok(
  format('select public.cancel_my_booking(%L, null)', current_setting('test.n_booking')),
  'P0001', 'reason_required', 'Thursday was recorded closed at 13:35 on Tuesday: with the hour at 15:00, at 14:00 it is still a late cancellation');
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-000000000012", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000010', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'day_closed', 'and booking it is refused: day_closed (a closed day never reopens)');
reset role;
update public.settings set cutoff_time = '13:35';

-- --- No config row: nobody (a new environment before the runbook) -----------------------------------

delete from private.config;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-8000-0000000000a1", "role": "authenticated"}', true);
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000018', 'sat', null, null, null, gen_random_uuid()) $$,
  'P0001', 'not_school_account', 'no config row: nobody can book');
select throws_ok($$ select public.book_slot('a1000000-0000-4000-8000-000000000003', 'parcoursup', null, null, null,
                                             'c1000000-0000-4000-8000-000000000001') $$,
  'P0001', 'not_school_account', 'nor get a booking back through a retry');
select throws_ok(
  format('select public.cancel_my_booking(%L, null)', (select id from ids where student_id = '00000000-0000-4000-8000-0000000000a1')),
  'P0001', 'not_school_account', 'nor cancel');
reset role;

-- --- Nothing leaks ---------------------------------------------------------------------------------

select is_empty(
  $$ select k from jsonb_object_keys(private.booking_answer(
                     (select b from public.bookings b where b.student_id is not null limit 1), '2027-01-11 10:00', '13:35')) k
      where k not in ('id', 'status', 'auto_accepted', 'date', 'start_time', 'end_time', 'topic', 'topic_other',
                        'long_status', 'cancelled_by', 'late_reason') $$,
  'the answer holds only the booking''s own fields: no student id, name, class or e-mail');

select * from finish();
rollback;
