-- Who can open an account, what is kept of it, and which role it gets (M1,
-- Codex checkpoint #3; docs/architecture.md section 4).
-- Accounts are written here the way Supabase's sign-in service writes them
-- after a Google sign-in (same columns, same "custom_claims.hd"), as the
-- database owner; 41_booking_races does it as the service's own role.
-- The clock is replaced inside this transaction only, as in 40_book_slot.
-- Fake data only (rule 6).
-- Run with: npm run test:db (needs Docker and a started database).
begin;
create extension if not exists pgtap with schema extensions;

select plan(112);

create or replace function private.now_moment()
returns timestamptz
language sql
volatile
set search_path = ''
as $$ select current_setting('test.now')::timestamp at time zone 'Asia/Beirut' $$;
select set_config('test.now', '2027-01-11 10:00', true);

-- What Google sends for an account of `domain` (null: a personal account).
create function pg_temp.google(full_name text, domain text) returns jsonb language sql as $f$
  select jsonb_strip_nulls(jsonb_build_object(
    'iss', 'https://accounts.google.com', 'sub', '1', 'full_name', full_name, 'name', full_name,
    'email_verified', true, 'picture', 'https://photo.example.test/a.jpg', 'avatar_url', 'https://photo.example.test/a.jpg',
    'custom_claims', case when domain is not null then jsonb_build_object('hd', domain) end))
$f$;
create function pg_temp.uid(k text) returns uuid language sql as $f$
  select ('00000000-0000-4000-a000-0000000000' || k)::uuid
$f$;
-- A first Google sign-in: the account, then the Google identity behind it.
create function pg_temp.sign_up(k text, email text, full_name text, domain text default 'example.test') returns void language sql as $f$
  insert into auth.users (id, email, raw_app_meta_data, raw_user_meta_data)
  values (pg_temp.uid(k), email, '{"provider": "google", "providers": ["google"]}', pg_temp.google(full_name, domain));
  insert into auth.identities (user_id, provider, provider_id, identity_data)
  values (pg_temp.uid(k), 'google', 'g-' || k, pg_temp.google(full_name, domain) || jsonb_build_object('email', email));
$f$;
-- The hook's answer: 'ok' or the refusal's code.
create function pg_temp.hook(email text, provider text, user_meta jsonb) returns text language sql as $f$
  select coalesce(a #>> '{error,message}', case when a = '{}' then 'ok' else a::text end)
    from private.before_user_created(jsonb_build_object('metadata', '{"name": "before-user-created"}'::jsonb, 'user',
           jsonb_build_object('email', email, 'app_metadata', jsonb_build_object('provider', provider), 'user_metadata', user_meta))) a
$f$;
create function pg_temp.act_as(k text) returns void language sql as $f$
  select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(k), 'role', 'authenticated')::text, true)
$f$;

-- --- Before the runbook: nobody ------------------------------------------------------

select is(pg_temp.hook('eleve.un@example.test', 'google', pg_temp.google('Élève Test 1', 'example.test')), 'not_school_account',
  'no config row: the hook refuses everyone');
select throws_ok($$ select pg_temp.sign_up('01', 'eleve.un@example.test', 'Élève Test 1') $$, 'P0001', 'not_school_account',
  'no config row: the trigger refuses everyone too');

insert into private.counselors (email) values ('conseillere.test@example.test'), ('bureau.test@example.test');
insert into private.config (allowed_domain, counselor_notify_email) values ('example.test', 'conseillere.test@example.test');

-- --- The testers' list (on unless the runbook turns it off) -----------------------------

select ok((select testers_only from private.config), 'testers_only is on by default');
select is(pg_temp.hook('eleve.un@example.test', 'google', pg_temp.google('Élève Test 1', 'example.test')), 'testers_only',
  'testers only: a school account that is not on the list is refused');
select throws_ok($$ select pg_temp.sign_up('01', 'eleve.un@example.test', 'Élève Test 1') $$, 'P0001', 'testers_only',
  'testers only: by the trigger too');
insert into private.testers (email) values ('eleve.un@example.test');
select is(pg_temp.hook('Eleve.Un@example.test', 'google', pg_temp.google('Élève Test 1', 'example.test')), 'ok',
  'testers only: an address on the list gets in, whatever its capitals');
select is(pg_temp.hook('eleve.un@gmail.test', 'google', pg_temp.google('Élève Test 1', null)), 'not_school_account',
  'testers only: the school''s domain is still required');
select throws_ok($$ insert into private.testers (email) values ('Testeur@example.test') $$, '23514', null,
  'testers: an address with capitals is refused');
update private.config set testers_only = false;

-- --- The hook and the trigger give the same answer ----------------------------------------

create temporary table doors (what text, email text, provider text, meta jsonb, answer text);
insert into doors values
  ('a school account',                               'eleve.test@example.test',  'google', pg_temp.google('X', 'example.test'), 'ok'),
  ('the domain in capitals (Google''s hd too)',      'eleve.test@EXAMPLE.test',  'google', pg_temp.google('X', 'Example.test'), 'ok'),
  ('a personal account',                             'quelquun@gmail.test',      'google', pg_temp.google('X', null), 'not_school_account'),
  ('another school',                                 'eleve@autre-ecole.test',   'google', pg_temp.google('X', 'autre-ecole.test'), 'not_school_account'),
  ('a personal Google account on a school address',  'ancien@example.test',      'google', pg_temp.google('X', null), 'not_school_account'),
  ('a school address, another school''s hd',         'eleve@example.test',       'google', pg_temp.google('X', 'autre-ecole.test'), 'not_school_account'),
  ('another address, the school''s hd',              'eleve@autre-ecole.test',   'google', pg_temp.google('X', 'example.test'), 'not_school_account'),
  ('a domain that only ends like the school''s',     'eleve@fauxexample.test',   'google', pg_temp.google('X', 'example.test'), 'not_school_account'),
  ('a subdomain',                                    'eleve@sous.example.test',  'google', pg_temp.google('X', 'example.test'), 'not_school_account'),
  ('two @ signs',                                    'x@example.test@evil.test', 'google', pg_temp.google('X', 'example.test'), 'not_school_account'),
  ('an address Google has not verified',             'eleve@example.test',       'google', pg_temp.google('X', 'example.test') || '{"email_verified": false}', 'not_school_account'),
  ('no address',                                     null,                       'google', pg_temp.google('X', 'example.test'), 'not_school_account'),
  ('e-mail and password',                            'eleve@example.test',       'email',  pg_temp.google('X', 'example.test'), 'google_only'),
  ('another sign-in service',                        'eleve@example.test',       'github', pg_temp.google('X', 'example.test'), 'google_only'),
  ('no sign-in service',                             'eleve@example.test',       null,     pg_temp.google('X', 'example.test'), 'google_only'),
  ('nothing from Google',                            'eleve@example.test',       'google', null, 'not_school_account');

select is(pg_temp.hook(email, provider, meta), answer, 'hook: ' || what || ': ' || answer) from doors;

create function pg_temp.insert_answer(email text, provider text, meta jsonb) returns text language plpgsql as $f$
begin
  insert into auth.users (id, email, raw_app_meta_data, raw_user_meta_data)
  values (gen_random_uuid(), email, jsonb_build_object('provider', provider), meta);
  raise exception 'ok';  -- undo it
exception when raise_exception then
  return sqlerrm;
end
$f$;
select is(pg_temp.insert_answer(email, provider, meta), answer, 'trigger: ' || what || ': ' || answer) from doors;

-- A slip in the hook's answer would let people in (anything without "error").
select is(private.before_user_created('{}') #>> '{error,http_code}', '403', 'hook: an empty call is refused, not accepted');

-- --- A student's first sign-in ---------------------------------------------------------------

select lives_ok($$ select pg_temp.sign_up('01', 'Eleve.Un@example.test', E'  Élève\u200B \n Test\u00A01 ') $$, 'a student signs in for the first time');
select results_eq($$ select email, full_name, class_name, level, class_year from public.profiles where id = pg_temp.uid('01') $$,
  $$ values ('eleve.un@example.test', 'Élève Test 1', null::text, null::text, null::text) $$,
  'their profile: address in lowercase, cleaned name, no class yet');
select is((select raw_user_meta_data from auth.users where id = pg_temp.uid('01')), '{"full_name": "Élève Test 1"}'::jsonb,
  'the account keeps the name only (no photo link)');
select is((select identity_data - 'email' from auth.identities where user_id = pg_temp.uid('01')),
  '{"iss": "https://accounts.google.com", "sub": "1", "email_verified": true, "custom_claims": {"hd": "example.test"}}'::jsonb,
  'the Google identity keeps no name and no photo link');

-- --- Names: a strange one never blocks a sign-in -------------------------------------------------

select is(private.clean_name('Élève Test 1', 'a@example.test'), 'Élève Test 1', 'name: a normal name is unchanged');
select is(private.clean_name('Jean-Élie D''Test', 'a@example.test'), 'Jean-Élie D''Test', 'name: hyphens and apostrophes stay');
select is(private.clean_name('منحة تجربة', 'a@example.test'), 'منحة تجربة', 'name: Arabic stays');
select is(private.clean_name(E'E\u0301le\u0300ve', 'a@example.test'), 'Élève', 'name: separate accents are joined to their letter');
select is(private.clean_name(null, 'eleve.test-2@example.test'), 'eleve test 2', 'name: none: made from the address');
select is(private.clean_name(E' \u200B\t', 'eleve.test@example.test'), 'eleve test', 'name: only invisible characters: made from the address');
select is(private.clean_name(E'q\u0323\u0307\u0308\u030A', 'eleve.test@example.test'), 'eleve test', 'name: stacked accents: made from the address');
select is(private.clean_name(null, '._.@example.test'), 'Compte CPF', 'name: nothing usable at all');
select is(char_length(private.clean_name(repeat('ab ', 300), 'a@example.test')), 200, 'name: cut at 200 characters');
select is(private.clean_name(repeat('a', 199) || ' b', 'a@example.test'), repeat('a', 199), 'name: no space left at the cut');
-- Every character of Unicode's first plane (nearly all writing) that a name could hold, one by one.
select is_empty($$
  select to_hex(n) from generate_series(1, 65535) n
   where n not between 55296 and 57343
     and not private.is_clean_text(private.clean_name('a' || chr(n) || 'b', 'x@example.test'), 200) $$,
  'name: whatever the character, the result is a name the table accepts');

-- --- An account never changes ------------------------------------------------------------------------

select throws_ok($$ update auth.users set email = 'autre@example.test' where id = pg_temp.uid('01') $$,
  'P0001', 'account_locked', 'locked: the address can''t change');
select throws_ok($$ update auth.users set email_change = 'autre@example.test' where id = pg_temp.uid('01') $$,
  'P0001', 'account_locked', 'locked: a change of address can''t even be asked for');
select throws_ok($$ update auth.users set encrypted_password = 'x' where id = pg_temp.uid('01') $$,
  'P0001', 'account_locked', 'locked: no password');
select throws_ok($$ update auth.users set phone = '96170000000' where id = pg_temp.uid('01') $$,
  'P0001', 'account_locked', 'locked: no phone');
select throws_ok($$ update auth.users set phone_change = '96170000000' where id = pg_temp.uid('01') $$,
  'P0001', 'account_locked', 'locked: no phone waiting either');
select throws_ok($$ update auth.users set recovery_token = 'x' where id = pg_temp.uid('01') $$,
  'P0001', 'account_locked', 'locked: no sign-in link or password reset by e-mail');
select throws_ok($$ update auth.users set confirmation_token = 'x' where id = pg_temp.uid('01') $$,
  'P0001', 'account_locked', 'locked: no confirmation link by e-mail');
select throws_ok($$ update auth.users set reauthentication_token = 'x' where id = pg_temp.uid('01') $$,
  'P0001', 'account_locked', 'locked: no code by e-mail');
select lives_ok($$ update auth.users set raw_user_meta_data = '{"note": "texte libre", "picture": "x"}', last_sign_in_at = now(),
                          email_change = '', recovery_token = '' where id = pg_temp.uid('01') $$,
  'a later sign-in is not blocked');
select is((select raw_user_meta_data from auth.users where id = pg_temp.uid('01')), '{"full_name": "Élève Test 1"}'::jsonb,
  'and the free "metadata" (text, photo) is not stored');
select throws_ok($$ update public.profiles set email = 'conseillere.test@example.test' where id = pg_temp.uid('01') $$,
  'P0001', 'profile_email_mismatch', 'a profile''s address is always its account''s');

select throws_ok($$ insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
                    values (gen_random_uuid(), pg_temp.uid('01'), 'texte libre', 'totp', 'unverified', now(), now()) $$,
  'P0001', 'account_locked', 'locked: no authenticator app (its name would be free text)');
select throws_ok($$ insert into auth.webauthn_credentials (user_id, credential_id, public_key) values (pg_temp.uid('01'), 'x', 'x') $$,
  'P0001', 'account_locked', 'locked: no passkey');
insert into auth.audit_log_entries (id, payload) values (gen_random_uuid(), '{"actor_username": "eleve.un@example.test"}');
select is_empty($$ select 1 from auth.audit_log_entries $$, 'the audit table, which copies names and addresses, stays empty');

-- --- The Google account behind it, at each sign-in -----------------------------------------------------

select lives_ok($$ update auth.identities set last_sign_in_at = now(),
                          identity_data = pg_temp.google('Autre Nom', 'example.test') || '{"email": "eleve.renomme@example.test"}'
                    where user_id = pg_temp.uid('01') $$,
  'signing in again, even after IT renamed the address, works');
select ok((select not identity_data ?| array['name', 'full_name', 'picture', 'avatar_url'] from auth.identities where user_id = pg_temp.uid('01')),
  'and still stores no name and no photo link there');
select throws_ok($$ update auth.identities set identity_data = pg_temp.google('X', null) where user_id = pg_temp.uid('01') $$,
  'P0001', 'not_school_account', 'an account that left the school''s Google can''t sign in again');
select throws_ok($$ insert into auth.identities (user_id, provider, provider_id, identity_data)
                    values (pg_temp.uid('01'), 'google', 'g-autre', pg_temp.google('X', 'example.test')) $$,
  'P0001', 'account_conflict', 'an address given to someone else doesn''t give them the old account');
select throws_ok($$ insert into auth.identities (user_id, provider, provider_id, identity_data)
                    values (pg_temp.uid('01'), 'github', 'x', pg_temp.google('X', 'example.test')) $$,
  'P0001', 'google_only', 'no other sign-in service can be attached');

-- --- Roles ------------------------------------------------------------------------------------------------

select lives_ok($$ select pg_temp.sign_up('c1', 'Conseillere.Test@example.test', 'Conseillère Test') $$,
  'the counselor signs in for the first time, her address stored beforehand (with other capitals)');
select is((select user_id from private.counselors where email = 'conseillere.test@example.test'), pg_temp.uid('c1'),
  'her account is linked at once');
select lives_ok($$ select pg_temp.sign_up('02', 'conseillere.test2@example.test', 'Élève Test 2') $$, 'an address close to hers');

set local role authenticated;
select pg_temp.act_as('c1');
select is(public.my_role(), 'counselor', 'my_role: she is a counselor from her first sign-in');
select throws_ok($$ select public.choose_my_class('Terminale T') $$, 'P0001', 'not_a_student', 'she can''t pick a class');
select throws_ok($$ select * from public.list_classes() $$, 'P0001', 'not_a_student', 'nor see the class picker''s list');
select pg_temp.act_as('01');
select is(public.my_role(), 'student', 'my_role: a student is a student');
select pg_temp.act_as('02');
select is(public.my_role(), 'student', 'my_role: a close address is a student''s');
select set_config('request.jwt.claims',
  json_build_object('sub', pg_temp.uid('01'), 'role', 'authenticated', 'email', 'conseillere.test@example.test',
                    'user_metadata', json_build_object('role', 'counselor'))::text, true);
select is(public.my_role(), 'student', 'my_role: nothing else in the token counts, only the account');
select set_config('request.jwt.claims', '{"role": "authenticated"}', true);
select throws_ok($$ select public.my_role() $$, 'P0001', 'not_signed_in', 'my_role: no user id: not_signed_in');
select pg_temp.act_as('ff');
select throws_ok($$ select public.my_role() $$, 'P0001', 'no_profile', 'my_role: a deleted account''s token: no_profile');
reset role;

-- The runbook stored her second address after that account signed in: hers
-- already, and linked by the runbook line, class cleared.
insert into private.classes (name, level) values
  ('Seconde T', 'seconde'), ('Première T', 'premiere'), ('Terminale T', 'terminale'), ('Terminale S', 'terminale');
select pg_temp.sign_up('03', 'orientation.test@example.test', 'Orientation Test');
select private.assign_class(pg_temp.uid('03'), 'Terminale T', '2027-01-11');
insert into private.counselors (email) values ('orientation.test@example.test');
select pg_temp.act_as('03');
set local role authenticated;
select is(public.my_role(), 'counselor', 'my_role: an address stored but not linked yet is already a counselor''s');
reset role;
select results_eq($$ select * from private.link_counselors() $$,
  $$ values ('bureau.test@example.test', false, null), ('conseillere.test@example.test', true, 'Conseillère Test'),
            ('orientation.test@example.test', true, 'Orientation Test') $$,
  'link_counselors: links the existing account and says whose it is; an address that never signed in waits');
select ok((select class_name is null and level is null and class_year is null from public.profiles where id = pg_temp.uid('03')),
  'link_counselors: and clears the class it had picked');
select lives_ok($$ select * from private.link_counselors() $$, 'link_counselors: running it again is harmless');
select throws_ok($$ select private.assign_class(pg_temp.uid('03'), 'Terminale T', '2027-01-11') $$, 'P0001', 'not_a_student',
  'assign_class: never a class for a counselor account');

-- A student had an address, IT renamed them, and the address became a
-- counselor's: the student keeps their account and never gets her role.
select pg_temp.sign_up('04', 'accueil.test@example.test', 'Élève Test 4');
update auth.identities set identity_data = identity_data || '{"email": "eleve.quatre@example.test"}' where user_id = pg_temp.uid('04');
insert into private.counselors (email) values ('accueil.test@example.test');
select pg_temp.act_as('04');
set local role authenticated;
select is(public.my_role(), 'student', 'a renamed student doesn''t become a counselor through their old address');
reset role;
select is((select linked from private.link_counselors() where address = 'accueil.test@example.test'), false,
  'and link_counselors doesn''t link them');
-- She keeps the role if IT renames her own address.
update auth.identities set identity_data = identity_data || '{"email": "conseillere.renommee@example.test"}' where user_id = pg_temp.uid('c1');
select pg_temp.act_as('c1');
set local role authenticated;
select is(public.my_role(), 'counselor', 'a counselor whose address IT renamed keeps her role');
reset role;

create temporary table year_days as select first_day, last_day from private.school_years where name = '2026-2027';
grant select on pg_temp.year_days to authenticated;

-- --- The class, once per school year (option c) ---------------------------------------------------------------

set local role authenticated;
select pg_temp.act_as('01');
select results_eq($$ select * from public.list_classes() $$,
  $$ values ('Terminale S', 'terminale'), ('Terminale T', 'terminale'), ('Première T', 'premiere'), ('Seconde T', 'seconde') $$,
  'list_classes: the fixed list, Terminale first');
select throws_ok($$ select public.choose_my_class('Terminale Z') $$, 'P0001', 'class_invalid', 'a class that isn''t on the list is refused');
select throws_ok($$ select public.choose_my_class(null) $$, 'P0001', 'class_invalid', 'so is no class');
select is(public.choose_my_class('Seconde T'), '{"class_name": "Seconde T", "level": "seconde", "class_year": "2026-2027"}'::jsonb,
  'a student picks their class: the level comes with it');
select is(public.choose_my_class('Seconde T') ->> 'class_name', 'Seconde T', 'the same class again (a double tap) changes nothing');
select throws_ok($$ select public.choose_my_class('Terminale T') $$, 'P0001', 'class_already_set',
  'another class is refused: a Seconde student can''t become a Terminale');
reset role;
select private.assign_class(pg_temp.uid('01'), 'Première T', '2027-01-11');
select is((select class_name || '/' || level from public.profiles where id = pg_temp.uid('01')), 'Première T/premiere',
  'the runbook can correct a mistake');
update public.profiles set class_year = '2025-2026' where id = pg_temp.uid('01');
set local role authenticated;
select is(public.choose_my_class('Terminale T') ->> 'class_year', '2026-2027', 'a class from last year is picked again');
select pg_temp.act_as('02');
select set_config('test.now', (select first_day - 1 || ' 10:00' from pg_temp.year_days), true);
select throws_ok($$ select public.choose_my_class('Terminale T') $$, 'P0001', 'no_school_year',
  'before the first day of school: too early (in summer they would pick last year''s class)');
select set_config('test.now', (select last_day + 1 || ' 10:00' from pg_temp.year_days), true);
select throws_ok($$ select public.choose_my_class('Terminale T') $$, 'P0001', 'no_school_year', 'after the last day: too late');
select set_config('test.now', (select first_day || ' 07:00' from pg_temp.year_days), true);
select is(public.choose_my_class('Seconde T') ->> 'class_year', '2026-2027', 'from the first day on, it works');
select set_config('test.now', '2035-01-10 10:00', true);
select throws_ok($$ select public.choose_my_class('Terminale T') $$, 'P0001', 'no_school_year', 'no listed school year: no class');
select set_config('test.now', '2027-01-11 10:00', true);
select set_config('request.jwt.claims', '{"role": "authenticated"}', true);
select throws_ok($$ select public.choose_my_class('Terminale T') $$, 'P0001', 'not_signed_in', 'choose_my_class: no user id');
select throws_ok($$ select * from public.list_classes() $$, 'P0001', 'not_signed_in', 'list_classes: no user id');
reset role;
set local role anon;
select throws_ok($$ select public.choose_my_class('Terminale T') $$, '42501', null, 'signed out: no class');
select throws_ok($$ select public.my_role() $$, '42501', null, 'signed out: no role');
reset role;

-- The school's domain is checked at every call, not only at sign-in.
insert into private.counselors (email) values ('chef@nouveau.test');
update private.config set allowed_domain = 'nouveau.test', counselor_notify_email = 'chef@nouveau.test';
set local role authenticated;
select pg_temp.act_as('01');
select throws_ok($$ select public.my_role() $$, 'P0001', 'not_school_account', 'an account off the school''s domain has no role');
select pg_temp.act_as('c1');
select throws_ok($$ select public.my_role() $$, 'P0001', 'not_school_account', 'not even a counselor''s');
reset role;

select * from finish();
rollback;
