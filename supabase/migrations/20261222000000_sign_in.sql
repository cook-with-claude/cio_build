-- Sign-in and roles (M1, Codex checkpoint #3; docs/architecture.md section 4).
--
-- Who gets in: one check, private.sign_in_refusal(), asked twice.
--   1. private.before_user_created(): Supabase's "Before User Created" hook.
--      It answers with a clean refusal, and no account is created. It must be
--      switched on in each project (docs/runbook.md; supabase/config.jsonc for
--      the local one).
--   2. The trigger users_before_insert on auth.users asks the same question on
--      its own, so the lock holds even where the hook was never switched on.
-- identities_guard then checks Google's own domain value again each time a
-- Google account is attached to an account or signs in again.
--
-- What this file lets Supabase keep on an account (rule 2): the name and the
-- address. The photo link and everything else Google sends is dropped before it
-- is stored, and an account can't be changed afterwards (address, password,
-- phone, free "metadata", second sign-in step). Its audit table, which copies the
-- name and address at every sign-in, stays empty. Sign-in times, IP address and
-- browser stay in Supabase's own records (choice 17.13).
--
-- Roles: a counselor account is one whose address the runbook stored in
-- private.counselors; everyone else on the school's domain is a student
-- (public.my_role()). Class: picked once per school year from the fixed list
-- (option c, architecture 4.2, decided for the pilot).
--
-- These triggers run inside Supabase's sign-in service (role
-- supabase_auth_admin): an error here blocks sign-in, so each one only refuses
-- on purpose, with a fixed code. No message holds a name or an address.
--
-- Not here: the sign-in screen (M2), the counselor's reads and actions (next
-- step).

-- --- No account from before -----------------------------------------------------------
-- These checks only see accounts created from now on. One created earlier would
-- have no profile and could hold a password: stop, and delete it first.
do $$
begin
  if exists (select 1 from auth.users) then
    raise exception 'accounts exist already: delete them before adding the sign-in checks';
  end if;
end
$$;

-- --- An address on the school's domain ---------------------------------------------
-- As before (book_slot step), and now also exactly one "@": in
-- 'x@school.test@evil.test' the second part is the school's domain.
create or replace function private.is_school_email(email text)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (select 1 from private.config c
                  where email ~ '^[^@[:space:]]+@[^@[:space:]]+$'
                    and split_part(email, '@', 2) = c.allowed_domain)
$$;

-- --- The development project's testers (architecture 4.1.7) ------------------------
-- While testers_only is on, only the addresses in private.testers can open an
-- account, so real people's names don't end up in the test database. On by
-- default: a project where the runbook forgot to choose lets nobody in, rather
-- than everybody. Production turns it off.
alter table private.config add column testers_only boolean not null default true;

create table private.testers (
  email      text primary key
             check (email = lower(btrim(email)) and email ~ '^[^@[:space:]]+@[^@[:space:]]+$'),
  created_at timestamptz not null default now()
);
alter table private.testers enable row level security;

-- --- Who may open an account -----------------------------------------------------------
-- Google's hosted-domain value, as Supabase stores it (custom_claims.hd in what
-- Google sent), is exactly the school's domain.
create function private.is_school_hd(google_data jsonb)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (select 1 from private.config c
                  where lower(google_data #>> '{custom_claims,hd}') = c.allowed_domain)
$$;

-- Null: yes. Otherwise the reason:
--   google_only         not signed in with Google (the only method, 4.1.3)
--   not_school_account  the address isn't on the school's domain, or Google
--                       doesn't say the account belongs to it. Google's "hd"
--                       value is what tells a real school account from a personal
--                       Google account opened with a school address. An address
--                       Google hasn't verified is refused too. No config row (a
--                       new environment): nobody.
--   testers_only        not on the test project's list
create function private.sign_in_refusal(email text, app_meta jsonb, user_meta jsonb)
returns text
language sql
stable
set search_path = ''
as $$
  select case
           when app_meta ->> 'provider' is distinct from 'google' then 'google_only'
           when not private.is_school_email(lower(email)) then 'not_school_account'
           when not private.is_school_hd(user_meta) then 'not_school_account'
           when user_meta ->> 'email_verified' is distinct from 'true' then 'not_school_account'
           when exists (select 1 from private.config c where c.testers_only)
                and not exists (select 1 from private.testers t where t.email = lower(sign_in_refusal.email))
             then 'testers_only'
         end
$$;

-- The hook. Supabase calls it with the account about to be created; an "error"
-- in the answer refuses it, and the code reaches the app, which shows one
-- French sentence.
create function private.before_user_created(event jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  refusal text := private.sign_in_refusal(event #>> '{user,email}',
                                          event #> '{user,app_metadata}',
                                          event #> '{user,user_metadata}');
begin
  if refusal is null then
    return '{}'::jsonb;
  end if;
  return jsonb_build_object('error', jsonb_build_object('http_code', 403, 'message', refusal));
end
$$;

-- --- The name (rule 2) ------------------------------------------------------------------
-- The name Google gives, made acceptable to profiles.full_name
-- (private.is_clean_text): line breaks and odd spaces become one space,
-- invisible characters go (the same lists as private.is_clean_text: keep them in
-- step), 200 characters at most. If nothing usable is left,
-- a name made from the address (« eleve.test1@... » gives « eleve test1 »), so
-- the counselor still knows who it is; failing that, « Compte CPF ». It always
-- returns an acceptable name: a strange name never blocks a sign-in.
create function private.clean_name(raw_name text, email text)
returns text
language plpgsql
stable
set search_path = ''
as $$
declare
  candidate text;
begin
  foreach candidate in array array[raw_name, regexp_replace(split_part(email, '@', 1), '[._+-]+', ' ', 'g')] loop
    candidate := regexp_replace(normalize(candidate, nfc),
      '[\u0001-\u0020\u007F-\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]+', ' ', 'g');
    candidate := regexp_replace(candidate,
      '[\u00AD\u034F\u0600-\u0605\u061C\u06DD\u070F\u115F\u1160\u17B4\u17B5\u180B-\u180F\u200B-\u200F\u202A-\u202E\u2060-\u206F\u2800\u3164\uFE00-\uFE0F\uFEFF\uFFA0\uFFF0-\uFFFB\U000110BD\U000110CD\U0001BCA0-\U0001BCA3\U0001D173-\U0001D17A\U000E0000-\U000E0FFF]',
      '', 'g');
    candidate := btrim(left(btrim(regexp_replace(candidate, ' +', ' ', 'g')), 200));
    if private.is_clean_text(candidate, 200) then
      return candidate;
    end if;
  end loop;
  return 'Compte CPF';
end
$$;

-- --- A new account ------------------------------------------------------------------------
-- Before it is written: the same check as the hook, then only the cleaned name
-- is kept from what Google sent (no photo link).
create function private.users_before_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  refusal text := private.sign_in_refusal(new.email, new.raw_app_meta_data, new.raw_user_meta_data);
begin
  if refusal is not null then
    raise exception '%', refusal;
  end if;
  new.raw_user_meta_data := jsonb_build_object('full_name', private.clean_name(
    coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name'), new.email));
  return new;
end
$$;

create trigger users_before_insert
  before insert on auth.users
  for each row execute function private.users_before_insert();

-- Once it is written: its profile (no class yet), and the link to a counselor
-- address stored beforehand, so she lands on her own screen the first time
-- (4.3).
create function private.users_after_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, email, full_name)
  values (new.id, lower(new.email), new.raw_user_meta_data ->> 'full_name');
  update private.counselors c set user_id = new.id
   where c.email = lower(new.email) and c.user_id is null;
  return null;
end
$$;

create trigger users_after_insert
  after insert on auth.users
  for each row execute function private.users_after_insert();

-- --- An account never changes ---------------------------------------------------------------
-- A signed-in user can ask Supabase to change their own address, password,
-- phone or "metadata" (free text). None of it exists in this app:
--   - a new address would get around the hook and the counselor link (4.1.4);
--   - a password, a phone or a sign-in link sent by e-mail (a "token" on the
--     account) would be another way in than Google, if e-mail sign-in were ever
--     left on in a project's dashboard;
--   - metadata would store anything, past rule 2.
-- The first ones are refused; metadata silently stays as it was, because
-- Supabase also rewrites it at every Google sign-in (photo link included).
create function private.users_before_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.email is distinct from old.email
     or coalesce(new.email_change, '') <> ''
     or (coalesce(new.encrypted_password, '') <> '' and new.encrypted_password is distinct from old.encrypted_password)
     or coalesce(new.phone, '') <> ''
     or coalesce(new.phone_change, '') <> ''
     or (coalesce(new.recovery_token, '') <> '' and new.recovery_token is distinct from old.recovery_token)
     or (coalesce(new.confirmation_token, '') <> '' and new.confirmation_token is distinct from old.confirmation_token)
     or (coalesce(new.reauthentication_token, '') <> ''
         and new.reauthentication_token is distinct from old.reauthentication_token) then
    raise exception 'account_locked';
  end if;
  new.raw_user_meta_data := old.raw_user_meta_data;
  return new;
end
$$;

create trigger users_before_update
  before update on auth.users
  for each row execute function private.users_before_update();

-- No second sign-in step (an authenticator app, a passkey): each one stores a
-- name the user types, of any length, and a passkey would be another way in than
-- Google. Supabase accepts authenticator apps by default.
create function private.no_extra_sign_in()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'account_locked';
end
$$;

create trigger no_mfa
  before insert on auth.mfa_factors
  for each row execute function private.no_extra_sign_in();
create trigger no_passkey
  before insert on auth.webauthn_credentials
  for each row execute function private.no_extra_sign_in();

-- Supabase's audit table copies the name and address at every sign-in, and
-- deleting the account leaves them there. Its rows are dropped, silently, so
-- sign-in goes on.
create function private.no_audit_row()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  return null;
end
$$;

create trigger no_audit_row
  before insert on auth.audit_log_entries
  for each row execute function private.no_audit_row();

-- The Google account behind it (auth.identities), rewritten by Supabase at
-- every sign-in. Three checks, on paths the hook doesn't see (it only runs for a
-- new account):
--   google_only         nothing but Google
--   not_school_account  Google still says the account is the school's (hd)
--   account_conflict    one Google account per account, for good. Supabase
--                       attaches a new Google account to an existing one with the
--                       same address: if IT gave a former student's address to
--                       someone else, that person would get the student's
--                       bookings, or the counselor's role. The runbook says what
--                       to do (delete the old account).
-- A Google account whose address IT renamed keeps its account (same Google id;
-- Google keeps the old address as an alias, so its e-mails still arrive).
-- Only what sign-in needs is kept: Google's id, the address and the domain; no
-- name and no photo link.
create function private.identities_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.provider <> 'google' then
    raise exception 'google_only';
  end if;
  if not private.is_school_hd(new.identity_data) then
    raise exception 'not_school_account';
  end if;
  if exists (select 1 from auth.identities i where i.user_id = new.user_id and i.id <> new.id) then
    raise exception 'account_conflict';
  end if;
  select coalesce(jsonb_object_agg(d.key, d.value), '{}'::jsonb) into new.identity_data
    from jsonb_each(new.identity_data) d
   where d.key in ('sub', 'provider_id', 'iss', 'email', 'email_verified', 'phone_verified');
  new.identity_data := new.identity_data
    || jsonb_build_object('custom_claims', jsonb_build_object('hd', (select c.allowed_domain from private.config c)));
  return new;
end
$$;

create trigger identities_guard
  before insert or update on auth.identities
  for each row execute function private.identities_guard();

-- The profile's address is always the account's own: the domain check
-- (private.account_refusal) and the counselor check both trust it.
create function private.profiles_email_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not exists (select 1 from auth.users u where u.id = new.id and lower(u.email) = lower(new.email)) then
    raise exception 'profile_email_mismatch';
  end if;
  return new;
end
$$;

create trigger profiles_email_guard
  before insert or update of id, email on public.profiles
  for each row execute function private.profiles_email_guard();

-- --- Roles ----------------------------------------------------------------------------------
-- A counselor account: linked, or its address is stored and not linked yet
-- (the runbook ran while she was signing in: it is still hers). Not linked yet,
-- the address must also be the one Google gave at the last sign-in: a student
-- whose account once had that address, before IT renamed them, isn't her.
create function private.google_address(account uuid)
returns text
language sql
stable
set search_path = ''
as $$
  select lower(i.identity_data ->> 'email') from auth.identities i where i.user_id = account and i.provider = 'google'
$$;

create function private.is_counselor_account(p public.profiles)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (select 1 from private.counselors c where c.user_id = p.id
                     or (c.user_id is null and c.email = p.email and private.google_address(p.id) = c.email))
$$;

-- As before (book_slot step), with the one definition above.
create or replace function private.account_refusal(p public.profiles)
returns text
language sql
stable
set search_path = ''
as $$
  select case
           when p.id is null then 'no_profile'
           when not private.is_school_email(p.email) then 'not_school_account'
           when private.is_counselor_account(p) then 'not_a_student'
         end
$$;

-- Is the caller one of the counselor accounts, on the school's domain? Every
-- counselor function will start with it.
create function private.is_counselor()
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (select 1 from public.profiles p
                  where p.id = (select auth.uid())
                    and private.is_school_email(p.email)
                    and private.is_counselor_account(p))
$$;

-- Which screen the app shows: 'counselor' or 'student', for the caller only.
-- Errors: not_signed_in, no_profile, not_school_account.
create function public.my_role()
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  profile public.profiles%rowtype;
  refusal text;
begin
  if auth.uid() is null then
    raise exception 'not_signed_in';
  end if;
  select * into profile from public.profiles p where p.id = auth.uid();
  if private.is_counselor() then
    return 'counselor';
  end if;
  refusal := private.account_refusal(profile);
  if refusal is not null then
    raise exception '%', refusal;
  end if;
  return 'student';
end
$$;

-- For the runbook: links every stored counselor address whose account already
-- exists (she tried the app before her address was stored), and clears the
-- class it may have picked. Safe to run again. An address linked to another
-- account is never touched (counselors_guard), nor is an account that has been
-- renamed since (google_address). Returns each address, whether it is linked
-- now, and the name on that account, so the person running it sees who it is.
create function private.link_counselors()
returns table (address text, linked boolean, account_name text)
language plpgsql
set search_path = ''
as $$
declare
  found_account record;
begin
  for found_account in
    select c.email, u.id
      from private.counselors c
      join auth.users u on lower(u.email) = c.email
     where c.user_id is null
       and private.google_address(u.id) = c.email
     order by c.email
  loop
    update public.profiles p set class_name = null, level = null, class_year = null
     where p.id = found_account.id;
    update private.counselors c set user_id = found_account.id where c.email = found_account.email;
  end loop;
  return query
    select c.email, c.user_id is not null, p.full_name
      from private.counselors c
      left join public.profiles p on p.id = c.user_id
     order by c.email;
end
$$;

-- --- Class and level ----------------------------------------------------------------------------
-- The fixed list a student picks from, filled by the runbook: the school's real
-- class names never go in this public repo. The level comes with the class, so
-- a student never states a level.
create table private.classes (
  name  text primary key check (private.is_clean_text(name, 20)),
  level text not null check (level in ('terminale', 'premiere', 'seconde'))
);
alter table private.classes enable row level security;

-- The only function that writes a class (architecture 4.2), so its source can
-- change (IT's groups, at the launch) without touching anything else: a class
-- of the list, its level, for the school year `today` belongs to (in the
-- summer: the coming one). Never for a counselor account.
create function private.assign_class(student uuid, new_class text, today date)
returns void
language plpgsql
set search_path = ''
as $$
declare
  profile public.profiles%rowtype;
  class   private.classes%rowtype;
  year    text := private.current_school_year(today);
begin
  select * into profile from public.profiles p where p.id = student for update;
  if not found then
    raise exception 'no_profile';
  end if;
  if private.is_counselor_account(profile) then
    raise exception 'not_a_student';
  end if;
  select * into class from private.classes c where c.name = new_class;
  if not found then
    raise exception 'class_invalid';
  end if;
  if year is null then
    raise exception 'no_school_year';
  end if;
  update public.profiles p
     set class_name = class.name, level = class.level, class_year = year
   where p.id = student;
end
$$;

-- The list, for the « choose your class » screen: Terminale, Première, Seconde.
create function public.list_classes()
returns table (name text, level text)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  profile public.profiles%rowtype;
  refusal text;
begin
  if auth.uid() is null then
    raise exception 'not_signed_in';
  end if;
  select * into profile from public.profiles p where p.id = auth.uid();
  refusal := private.account_refusal(profile);
  if refusal is not null then
    raise exception '%', refusal;
  end if;
  return query
    select c.name, c.level
      from private.classes c
     order by array_position(array['terminale', 'premiere', 'seconde'], c.level), c.name;
end
$$;

-- A student picks their class, once per school year (option c). Sending the
-- same class again changes nothing (a double tap, a lost reply); another one
-- is refused: a mistake is corrected by the runbook. Only once the school year
-- has started (no_school_year before): in July a student would pick last
-- year's class and be stuck with it until the next summer. Returns the class, level
-- and year now on their profile.
-- Errors: not_signed_in, no_profile, not_school_account, not_a_student,
-- class_already_set, class_invalid, no_school_year.
create function public.choose_my_class(p_class text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid     uuid := auth.uid();
  profile public.profiles%rowtype;
  refusal text;
  today   date;
begin
  if uid is null then
    raise exception 'not_signed_in';
  end if;
  -- The profile is locked first, so two taps run one after the other; then
  -- the clock.
  select * into profile from public.profiles p where p.id = uid for update;
  refusal := private.account_refusal(profile);
  if refusal is not null then
    raise exception '%', refusal;
  end if;
  today := private.now_local()::date;
  if not exists (select 1 from private.school_years y where today between y.first_day and y.last_day) then
    raise exception 'no_school_year';
  end if;

  if profile.class_year = private.current_school_year(today) then
    if profile.class_name is distinct from p_class then
      raise exception 'class_already_set';
    end if;
  else
    perform private.assign_class(uid, p_class, today);
    select * into profile from public.profiles p where p.id = uid;
  end if;
  return jsonb_build_object('class_name', profile.class_name, 'level', profile.level,
                            'class_year', profile.class_year);
end
$$;

-- --- Who may run what ------------------------------------------------------------------------------
revoke all on private.testers, private.classes from public, anon, authenticated, service_role;

revoke execute on function
  private.is_school_hd(jsonb),
  private.sign_in_refusal(text, jsonb, jsonb),
  private.before_user_created(jsonb),
  private.clean_name(text, text),
  private.users_before_insert(),
  private.users_after_insert(),
  private.users_before_update(),
  private.no_extra_sign_in(),
  private.no_audit_row(),
  private.identities_guard(),
  private.google_address(uuid),
  private.profiles_email_guard(),
  private.is_counselor_account(public.profiles),
  private.is_counselor(),
  private.link_counselors(),
  private.assign_class(uuid, text, date),
  public.my_role(),
  public.list_classes(),
  public.choose_my_class(text)
  from public, anon, authenticated, service_role;

grant execute on function
  public.my_role(),
  public.list_classes(),
  public.choose_my_class(text)
  to authenticated;

-- Supabase's sign-in service may run the hook, and nothing else in private.
grant usage on schema private to supabase_auth_admin;
grant execute on function private.before_user_created(jsonb) to supabase_auth_admin;
