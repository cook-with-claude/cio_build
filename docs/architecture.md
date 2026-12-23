# Technical design: the live V1

_Status: **APPROVED** (Nadim, 2026-12-04; merged in PR #14). Codex checkpoint #1 done and handled (`docs/reviews/2026-12-03-architecture.md`). Every choice in section 17 is answered. Updated 2026-12-05 (session 25): stale lines fixed, in-app browsers (4.1), monitoring (12), outage plan (12). Updated 2026-12-08 (session 27): Nadim's decisions on Khaled's review, then Codex's review of them (`docs/reviews/2026-12-08-architecture-decisions.md`, all 12 findings fixed; see the notes in section 19); then « Ajouter un rendez-vous » for meetings she gives in person (Nadim, same day). Only the development Supabase project (`cio-dev`) exists; nothing in here is built yet._

## 0. In plain words

Think of the app as a school office. The **website** is the noticeboard: it shows the slots and has the buttons. The **database** is the register, kept by a strict secretary. Nobody writes in the register themselves: they hand a request to the secretary, who checks every rule (cutoff, holidays, one booking each…) and only then writes it down. Even if a student tampers with the noticeboard, the secretary still says no. That is rule 9, "the server is the referee".

The pieces:
- **Netlify** serves the website (the same screens as `demo-final`).
- **Google** signs people in with their CPF account. Nobody has a password with us.
- **Supabase** holds the register (a Postgres database), the sign-in, the rule checks, and a clock that wakes up every minute to do the timed work (settle late requests, send the « Liste définitive », the 7:00 reminders, the year-end deletion).
- An **e-mail service** (not chosen yet) sends the messages. **Google Calendar** comes later, once IT marks the app « Interne ».

What it costs the counselor: nothing new. She signs in with her CPF account and uses the same screens as in the demo. If her Google Calendar is connected later, that is one click, once.

---

## 1. What this document decides, and what it doesn't

- **Decides:** how the pieces fit, what is stored and where, who can read and change what, how each rule in `docs/rules.md` is enforced by the database, the scheduled work, e-mails, Google Calendar, the environments, and how the screens move from demo data to real data.
- **Doesn't decide:** anything marked OPEN in `docs/v1-scope.md` (where data may be stored, where class and level come from, the e-mail service, the subdomain…). The design leaves a clear place for each answer.
- **Doesn't change any rule on its own.** Where the repo docs disagreed, section 18 lists the conflicts and Nadim's answers (2026-12-03).
- **Sources:** `docs/rules.md`, `docs/v1-scope.md`, `docs/decisions.md`, `docs/roadmap.md`, and the demo code on `main` at `678814d` (same app code as `demo-final`). Facts about Supabase, Netlify and Google were checked in their docs on 2026-12-03; anything not checked says "to check".

---

## 2. The big picture

```
 Student's phone / counselor's laptop (the screens of demo-final)
   │
   ├─(1) loads the site ───────────────▶ Netlify: static files only (HTML, JS, CSS)
   │
   ├─(2) « Se connecter » ─────────────▶ Google: CPF Workspace sign-in
   │
   └─(3) reads and actions, signed in ─▶ Supabase
                                          ├─ Auth: Google sign-in; a hook refuses non-CPF addresses
                                          ├─ Postgres: tables + row-level security
                                          │            + rule functions (the referee)
                                          ├─ Cron: private.tick() every minute
                                          └─ Edge Functions (Deno):
                                               send-emails   ─▶ e-mail service (OPEN)
                                               calendar-sync ─▶ Google Calendar API (M4b)
```

There is no server of our own to run or update. The browser talks only to Netlify, Google and Supabase.

---

## 3. Principles

1. **The database is the referee (rule 9).** The browser never writes to a table directly. Every change is a call to **one database function** that checks the caller, checks every rule, and writes, all in one transaction. The screens still check the rules, but only to show the right thing (lock icons, notes, the « Prochain créneau » button).
2. **Each rule exists twice, tested together.** `src/lib/rules.js` for the screens, SQL functions for the referee. One shared list of worked examples runs against both in CI, so they can't drift apart silently (section 14).
3. **Minimum data, no copies (rule 2).** E-mail texts are never stored. The « Liste définitive » in the app is computed from the bookings, not saved.
4. **Zero maintenance (rule 5).** Every timed job catches up by itself after a missed run. Nothing has to be run by hand during the year, apart from the yearly school-calendar update (as today).
5. **Same screens (rule 8).** The data layer changes underneath, and the look stays.
6. **Few moving parts.** No server of our own, no live-push (Realtime), no queue product. New libraries: only `@supabase/supabase-js` (in the app) and the Supabase CLI (a dev tool), both to approve (section 17).

---

## 4. Sign-in and roles

### 4.1 Signing in
1. The student taps « Se connecter avec mon compte CPF » → Supabase Auth's Google provider → Google's sign-in → back in the app with a session.
2. **Three locks**, so that one mistake doesn't let an outsider in:
   - **Google:** the Google Cloud project is owned by a CPF account and its consent screen is set to **Internal**, so Google itself refuses non-CPF accounts. Internal is only possible for a project inside the CPF Google Workspace organization (needs IT). The same project serves Google Calendar later.
   - **Supabase:** a **"Before User Created" hook** (a Postgres function; available on the Free plan) refuses any address whose domain isn't the allowed one. The account is never created. The domain is stored in `private.config`, not in the code.
   - **Database:** every function and policy also requires a row in `public.profiles`. The trigger that creates it **checks the domain again on its own** (so lock 3 still holds if the hook was never switched on in a project), and every role check repeats it.
   - Domain checks are an **exact match** on the part after the `@` (lowercase) and on Google's `hd` value, never "ends with".
   - A test signs in with a non-CPF Google account on the development project and must be refused.
3. Only Google sign-in is switched on. E-mail/password, magic links and anonymous sign-in are off, written in `supabase/config.jsonc` (versioned, not clicked in a dashboard; secrets in it are read from environment variables). Sign-in uses the PKCE flow, and production allows only exact redirect addresses (no wildcards).
4. **Nobody can change their account's address.** Changing the e-mail would skip the hook. Block it with a trigger on `auth.users`, and test it (to check at M1: how Supabase behaves when e-mail sign-in is off).
5. **Sessions:** `supabase-js` keeps the session in the browser (short-lived access token, refreshed automatically). By default a session never ends, which is risky on shared school computers or her laptop during walk-ins. **DECIDED (Nadim, 2026-12-22): signed out after 30 days without opening the app;** someone who uses it stays signed in. To build at M2, before any real booking can be read: Supabase's own inactivity limit if our plan has it (check the current docs), else a check in our functions. **[PROPOSAL]** a « Se déconnecter » control for shared computers: a new screen element, so Nadim approves where it goes. The app has no password of its own: password managers work on Google's page.
6. **Apps' built-in browsers (approved by Nadim, 2026-12-05, built at M2).** Google refuses to sign anyone in inside an app's own built-in browser (a "webview": Instagram, possibly the Pronote, Moodle or WhatsApp apps), and shows "Error 403: disallowed_useragent". The launch puts the link in exactly those places.
   - Before starting sign-in, the app checks whether it runs in such a browser. If so, it shows a short French screen instead of the button: how to open the page in Safari or Chrome (e.g. the « … » menu → « Ouvrir dans le navigateur »), plus a « Copier le lien » button. Wording and look: Nadim approves at M2 (rule 8).
   - Detection can't be perfect, so the sign-in error page links to the same help.
   - Tested on real phones at the pilot: the link opened from the Pronote, Moodle, WhatsApp and Instagram apps, on iPhone and Android.
7. **The development project** lets in only a short list of testers' addresses, so real people's names don't end up in the test database.
   - Even a builder's own CPF account copies a real name and address into it (Codex #1). **Ask IT for 2–3 fictitious test accounts** on the CPF domain (e.g. « Élève Test 1 »); until then, only the builders' own accounts, with their agreement.
   - The development project's e-mail sender delivers **only to that same list** (anything else is dropped and logged as a count), and it can never connect the real counselor's calendar (its own Google OAuth client, test accounts only).

**Built (night shift, 2026-12-22, `supabase/migrations/20261222000000_sign_in.sql`; Codex #3 handled the same day, `docs/reviews/2026-12-22-sign-in.md`).** As above, plus:
- **One check, asked twice:** `private.sign_in_refusal` (Google only; exactly one `@` and an exact domain; Google's `hd` = the domain; address verified; the testers' list while `private.config.testers_only` is on) is used by the hook `private.before_user_created` and again by the trigger `users_guard`. `testers_only` is **on by default**, so a project where the runbook forgot to choose lets nobody in. The refusal codes the app will show: `google_only`, `not_school_account`, `testers_only`.
- **At every Google sign-in** (trigger `identities_guard` on `auth.identities`; the hook only sees new accounts): the same full check as for a new account (Google, a verified address on the domain, the school's `hd`; only the testers' list is not asked again), and **one Google account per account, for good** (`account_conflict`): no second one, and never another Google id in its place. Supabase attaches a new Google account to an existing one with the same address, so without this, someone given a former student's address would open that student's account. An address **renamed** by IT keeps working (same Google id); the app keeps the old address, which Google keeps as an alias. **When IT gives the old address to someone else**, the runbook makes the renamed account take its new one (`private.follow_rename`: only the address Google gave at its last sign-in, never a typed one) and nothing is lost; the account of someone who left is deleted (`private.delete_account`; the database refuses to delete any account that holds an appointment to come, `users_delete_guard`). From this trigger, Supabase only tells the app "Error creating identity", so the screen shows a general message.
- **An account has no other way in, from its creation on** (`users_guard`, `account_locked`): no new address (except `follow_rename` above), password, phone, nor sign-in link or code by e-mail (a second lock if e-mail sign-in is ever left on in a dashboard), nor authenticator app or passkey (Supabase accepts authenticator apps by default, with a name of any length: free text). The "metadata" a user may write through Supabase's API (any text, a photo link) is ignored.
- **Kept from Google:** the name (cleaned by `private.clean_name`; if nothing usable is left, made from the address, else « Compte CPF »), the address, Google's id and the domain. No photo link, in either table. The name is the one of the first sign-in; a change in Google doesn't follow.
- `profiles.email` always equals the account's address (`profiles_email_guard`), so the domain and counselor checks can trust it.
- **Two things the database can't prevent** (Supabase's own code runs first): a signed-in student can find out whether a given school address has an account (not whether it has a booking); and the first browser session holds Google's photo link and access key, which the app must not keep (M2).
- **Checked with Supabase's real sign-in program** (v2.199.0) on a throw-away stack, against a fake Google: first and later sign-ins, outsiders, a missing `hd`, a renamed and a reused address, the hook switched off, e-mail sign-in left on.
- **Still to do per project, by hand** (`docs/runbook.md`): the Google key, the config rows, the hook switch, all other sign-in methods off. `send-to-cio-dev` sends migrations only, not these settings, and its weekly check doesn't look at the triggers on `auth` yet (`docs/roadmap.md`, Parked).
- **Still to build:** the 30-day inactivity limit (point 5, decided 2026-12-22: Supabase's own time limits need Pro, or a check in our functions).

### 4.2 Profiles: name, class, level
- A trigger on `auth.users` creates the profile: id, CPF e-mail, full name (from Google). `class_name` and `level` start empty.
- **Where class and level come from is OPEN (to ask IT).** The design supports each answer. `class_name` and `level` are written by one server function only (`private.assign_class`), so the source can change without touching anything else:
  - **a. The address itself.** If CPF student addresses show the class or the year, nothing more is needed, and staff addresses are told apart for free. Ask IT first.
  - **b. Google Workspace groups or org units** (e.g. a "Terminale B" group), read by the server. Precise, but needs IT to grant directory read access, and that credential is sensitive.
  - **c. The student picks their class once,** at first sign-in, from a fixed list. No work for anyone, but **it bends rule 9:** the Terminale rule and the topic list would be checked against a value the student chose. A Seconde student could pick Terminale before Toussaint, and a teacher could book. Only acceptable if Nadim accepts that bend explicitly. Then: chosen once from a fixed list, changeable only by the counselor, reset every year. She sees name and class at the session.
  - (A yearly list from vie scolaire was rejected on 2026-12-02.)
- **Built (2026-12-22, option c, decided for the pilot):** `private.classes` holds the fixed list (name → level), filled by the runbook because real class names can't be in the public repo. `list_classes()` gives it to the picker; `choose_my_class(class)` sets it **once per school year** (the same class again changes nothing; another one → `class_already_set`; not on the list → `class_invalid`), with the level taken from the list, never from the student. **From 14 days before the first day of school** (the booking horizon, `private.class_year`; `no_school_year` earlier), so the first school days can be booked like any other (rule 4; Codex #3 B5), but not in July, when students would pick last year's class and be stuck with it. So the runbook updates the class list **before** that day each year. A mistake is corrected by a runbook line until the counselor has a way to do it (**[PROPOSAL]** at M3, if the pilot shows it is needed). Both go through `private.assign_class`, which refuses counselor accounts.
- **Until a level is known, the account can't book** (message: the class isn't known yet). This is also what keeps staff accounts out under options a and b.

### 4.3 The counselor role
- **A short list of counselor accounts (Nadim, 2026-12-04):** her own CPF account plus the CIO office's shared addresses (three in all; the real addresses are only in `CLAUDE.local.md`, never in the repo). They all act as the one counselor: same slots, same settings, same lists. `private.counselors` holds each address and, once it has signed in, its **user id**. `private.is_counselor()` compares the caller's user id (`auth.uid()`) with it, not the e-mail in the sign-in token.
- **The addresses are stored before she ever signs in (Nadim, 2026-12-08, Khaled's review item 4).** One SQL line per environment, from a runbook (`docs/runbook.md`, written at M1), saves the addresses (lowercase) in `private.counselors`, with no user id yet. **Then the runbook writes `private.config`**: an address is only linked to an account once the config row exists and the address is on its `allowed_domain` (security audit, 2026-12-20). When an account signs in with Google, a trigger (« Built », below) compares the address Google gives (lowercase, **exact** match) with that list and, if it matches, fills in that row's user id. So on her first sign-in she lands straight on the counselor screen: no student screen, no « classe inconnue », no builder running SQL on pilot day 1 (rule 1). This is as safe as linking afterwards: the domain is checked twice (4.1), nobody can change their own address (4.1.4), and only a runbook line can add an address. It can't be a migration, because a real address can't go in the public repo. A new counselor means running that line for her address and removing the old one.
- **An account that already exists** (she tried the app before her address was stored; Codex 2026-12-08) **is linked at its next Google sign-in, not by the runbook line** (changed after Codex #3 B1, 2026-12-22). An address match in our tables proves nothing: a student IT has renamed keeps their old address there until they sign in again, and it may be hers by now. Google's answer at a sign-in made after the address was stored does prove it. A user id already linked is never overwritten.
- **Counselor accounts never get a class or level:** every path that assigns a class (`private.assign_class`) skips user ids found in `private.counselors`.
- **Built (2026-12-22):** the trigger `link_counselor` on `auth.identities` links her account at a Google sign-in, the first or a later one, and clears a class it had picked. It never links an account that holds an appointment to come (she couldn't cancel it, rule 4; Codex #3 B3), and never raises an error (that would block her sign-in): `private.counselor_accounts()` tells the runbook how each address stands. Until it is linked, the account is a student's (`private.is_counselor_account`, the one definition used by `is_counselor()`, `my_role()` and `account_refusal`). **A linked account can't be deleted** while its address is on the list, or the address's next holder would get her role (Codex #3 S2). Her reads (`counselor_slots()`, `counselor_bookings()`) are built with her first actions (2026-12-22, 8.1).
- **The app asks the server which screen to show:** `my_role()` returns `counselor` or `student` for the signed-in caller only (worked out on the server from `private.counselors`; the browser can't choose it), before any student screen is shown. Tested: a new account with a stored address, an existing account linked afterwards, an address that differs only by case, Google profile changes (name, picture) that must not change the role, and a student account (always `student`).
- **Where her e-mails go (Nadim, 2026-12-08, Khaled's review item 1):** one address only, `counselor_notify_email` in `private.config`, set by the runbook (the real address is in `CLAUDE.local.md`, never in the repo). Her « Liste définitive » and late-cancellation notices go there, once each, not to all three accounts. Changing it is one runbook line, no publish.
- **To ask IT:** which of the addresses are real sign-in accounts (an alias or a group can't sign in, which is harmless), and **who else can open the shared CIO mailboxes**. Anyone who can sign in as one of them sees every booking, so a mailbox shared with other staff would need the school's OK (rule 2).
- Every counselor function starts by checking `is_counselor()` (true for any of the listed accounts). The counselor accounts can't book: they aren't students.
- **Who can see real data in the dashboard is a decision for the school (Q8).** Nadim and Khaled are students; with dashboard access to production they could read classmates' bookings and late-cancellation reasons. Recommended: CPF IT owns the production project, and the builders work on the development project only. If the school accepts builder access, record it in `docs/decisions.md`, and remove it at handover.

---

## 5. Data model

Two schemas: **`public`** (reachable through the API, row-level security on every table) and **`private`** (not reachable from the browser at all: settings for the server, reference data, job state, the e-mail outbox). Sketch only; the real migrations come in M1.

**Built (night shift, 2026-12-20, `supabase/migrations/20261220000000_main_tables.sql`; Codex #2 pending).** The tables below, with these differences from the sketch, all stricter: the « Autre » check uses `is not distinct from` (with `=`, an empty topic could carry words); free text (« Autre », the typed name, the longer-time words, the name and class on a profile) is checked by the table itself, invisible characters included (`private.is_clean_text`), not only in the functions; a timetable grid has one exact shape, with no words (below and the next paragraph); a counselor row can only be linked to the account with exactly its address, and a counselor account never has a class; a cancellation always says who cancelled, and a late reason only comes from the student; `service_role` gets no right on the `public` tables (server work uses the direct connection, section 6); `calendar_event_id` waits for M4b. The commit-time hold check locks the slots it reads (`for share`), so protecting a slot and booking it at the same moment can't both succeed. Not built yet: the outbox and job tables (M4), `busy_blocks` and `calendar_cleanup` (M4b), and in `private.config` the maintainers' and sender addresses (M4, with the e-mails).
**Codex checkpoint #2 (2026-12-20, `docs/reviews/2026-12-20-database-schema.md`), applied to the same migration before it was applied anywhere:** the two commit-time hold checks run with the owner's rights (`security definer`): on Postgres 17 a deferred check runs as the current user at commit, which is the student's role once a server function has returned, so without this every booking would fail at commit (tested through a definer function, as the student, in `22_commit_checks`); a test also checks that every future deferred check does the same; a late-cancellation reason needs a student's cancellation (`is not distinct from`); the timetable grid has **one exact shape** (below: the 8 period starts only, and a unit test keeps that list equal to `PERIODS`); `slots_guard` locks the week before choosing its slot length, and the counselor link and a class assignment take the same account lock (both `pg_advisory_xact_lock(int, int)`, 7.5); her notification address must be on `allowed_domain`, and an address is only linked to an account if it is on `allowed_domain` (so the runbook writes `private.config` before any account can be linked); a longer appointment still waiting for her answer must be possible on the bell grid (a 25-minute slot whose next 25-minute start is in the same bell period); SQL files keep LF line endings (`.gitattributes`).

```sql
-- One row per signed-in CPF user.
public.profiles (
  id          uuid primary key references auth.users on delete cascade,
  email       text not null unique,
  full_name   text not null,
  class_name  text,                     -- OPEN source (4.2)
  level       text check (level in ('terminale','premiere','seconde')),
  class_year  text,                     -- the school year (e.g. '2026-2027', as in private.school_years) the class was set for;
                                        -- booking needs it to be the current year (9, Codex 2026-12-08)
  created_at  timestamptz not null default now()
)

-- The counselor's settings: exactly one row.
public.settings (
  id                    boolean primary key default true check (id),
  slot_minutes          int  not null default 25 check (slot_minutes in (15,20,25,30,45)),
  cutoff_time           time not null default '13:35'   -- the counselor, 2026-12-18 (was 15:00)
                        check (cutoff_time in ('12:00','13:00','13:35','14:00','15:00','16:00','17:00','18:00','19:00','20:00')),
  approval_mode         boolean not null default true,   -- on: the counselor asked for it (2026-12-18; was false)
  booking_horizon_weeks int  not null default 2,   -- decided rule; not editable in the screens
  updated_at            timestamptz not null default now()
)
-- (The light/dark theme stays in the browser, as now. "One upcoming booking" is always on: no column.)

-- Her open and protected time. A time with no row is closed (as in the demo).
public.slots (
  id          uuid primary key default gen_random_uuid(),
  date        date not null,
  start_time  time not null,
  end_time    time not null,
  kind        text not null check (kind in ('open','protected')),
  copy_batch  uuid,                      -- « Copier la semaine précédente », for « Annuler »; chosen by the app
                                         -- for each click, so a retried copy is recognised (8)
  before_meeting text,                   -- closed | protected: what the time was before a meeting given in person opened it (8.2)
  before_meeting_batch uuid,             -- the week copy that changed before_meeting, so that its « Annuler » takes it back (8.2)
  created_at  timestamptz not null default now(),
  exclude using gist (tsrange(date + start_time, date + end_time) with &&)   -- never two slots at once
)
-- + a trigger: a new slot sits on the bell grid for its week's length, and only on a school day.

public.bookings (
  id               uuid primary key default gen_random_uuid(),
  source           text not null default 'online' check (source in ('online','in_person')),
                                       -- in_person: a meeting she gave face to face and recorded
                                       -- with « Ajouter un rendez-vous » (Nadim, 2026-12-08; section 8)
  student_id       uuid references public.profiles on delete cascade,  -- empty for an in-person meeting
  in_person_name   text,               -- in-person only, optional: the name she typed (rule 2)
  slot_id          uuid references public.slots on delete set null,  -- empty once her slot is gone
  date             date not null,      -- copy of the slot's time, kept for the lists and
  start_time       time not null,      -- late cancellations after the slot is closed
  end_time         time not null,
  topic            text,               -- online: required, checked against private.topics for the
                                       -- student's level; in person: optional, any topic but « autre »
  topic_other      text,               -- only with « Autre »: 1–25 characters, trimmed, no line breaks
  status           text not null check (status in ('pending','confirmed','refused','cancelled')),
  auto_accepted    boolean not null default false,  -- a request still pending at the cutoff (2026-12-18;
                                       -- replaces auto_declined)
  long_status      text check (long_status in ('requested','granted','dropped')),
                                       -- « rendez-vous plus long » (2026-12-18, section 8): null = not asked.
                                       -- One booking = one appointment, even at 50 min (Codex 2026-12-18):
                                       -- slot_id is its first slot, start_time/end_time its WHOLE interval
                                       -- (end_time moves to the second slot's end when granted), and the
                                       -- slots it occupies are in public.slot_holds below
  long_reason      text check (long_reason in ('plusieurs_sujets','dossier','decision','autre')),
  long_reason_other text,              -- only with « autre »: 1–30 characters, trimmed, no line breaks (rule 2)
  late_reason      text check (late_reason in ('malade','controle','cours','autre')),
  cancelled_by     text check (cancelled_by in ('student','counselor','school')),  -- school: a closure (8.3)
  reminder_sent_at timestamptz,
  calendar_event_id text,              -- M4b: chosen by us, derived from the booking id (11)
  request_id       uuid not null,      -- one per tap, chosen by the app: a retry after a lost reply
                                       -- returns the first answer instead of booking again (7.5)
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  check ((topic = 'autre') = (topic_other is not null)),
  check (topic_other is null or (char_length(topic_other) between 1 and 25
         and topic_other = btrim(topic_other) and topic_other !~ '[[:cntrl:]]')),
         -- plus: no invisible formatting characters (Unicode "Cf"), checked in book_slot
  check (status not in ('pending','confirmed') or slot_id is not null),
  -- the three allowed shapes (Codex S3; "is not distinct from" so a null can't slip through):
  --   ordinary: no status, no reason, no text | fixed reason: no text | « autre »: 1–30 characters
  check ((long_status is null) = (long_reason is null)),
  check ((long_reason is not distinct from 'autre') = (long_reason_other is not null)),
  check (long_status is null or source = 'online'),
  check (long_reason_other is null or (char_length(long_reason_other) between 1 and 30
         and long_reason_other = btrim(long_reason_other) and long_reason_other !~ '[[:cntrl:]]')),
         -- plus: no invisible formatting characters (Unicode "Cf"), checked in book_slot
  -- in-person meetings (section 8): no account, no request step, no student's own words
  check ((source = 'online') = (student_id is not null)),
  check (source = 'in_person' or topic is not null),
  check (source = 'online' or (topic is distinct from 'autre' and late_reason is null
         and status in ('confirmed','cancelled') and cancelled_by is distinct from 'student')),
  check (source = 'in_person' or in_person_name is null),
  check (in_person_name is null or (char_length(in_person_name) between 1 and 40
         and in_person_name = btrim(in_person_name) and in_person_name !~ '[[:cntrl:]]'))
         -- plus: no invisible formatting characters (Unicode "Cf"), checked in add_in_person_booking
)

-- Which slots each active appointment occupies: one row per slot (Codex 2026-12-18, B1/S1; replaces the
-- unique index one_active_booking_per_slot). The primary key is the database's guarantee that a slot has
-- at most one appointment, ordinary, 50-min or in person. Wherever this document says "the unique index"
-- for a slot, it means this key.
public.slot_holds (
  slot_id     uuid primary key references public.slots on delete restrict,   -- a held slot can't be removed
  booking_id  uuid not null references public.bookings on delete cascade,
  position    smallint not null check (position in (1, 2)),                  -- 2 = the extra 25 minutes
  unique (booking_id, position)
)
-- + a trigger on bookings: when a booking leaves pending/confirmed, its holds are deleted in the same
--   statement, so a cancelled or refused booking never keeps a slot.
-- + a deferred constraint trigger, checked at commit: every pending/confirmed booking holds position 1 =
--   its slot_id; a granted one also holds position 2, whose slot starts at that first slot's end, on the
--   same date, in the same bell period (private.slot_starts.period_start, below), and the booking's end_time is
--   that second slot's end; nothing else may hold position 2. The functions do this; the triggers are the
--   second lock.
create unique index one_booking_per_request on public.bookings (student_id, request_id);
create unique index one_in_person_per_request on public.bookings (request_id)
  where student_id is null;                           -- the index above lets empty ids repeat
```

```sql
-- The student's own timetable, saved with their account so it follows them from
-- phone to laptop (choice 9, changed by Nadim 2026-12-04). Only "class / no class"
-- per period and week type (Q1/Q2): no subjects, teachers or rooms (rules.md).
public.timetables (
  student_id  uuid primary key references public.profiles on delete cascade,
  school_year text not null,            -- e.g. '2026-2027'; a timetable from an earlier year is never used
  weeks       jsonb not null,           -- the parsed grid only, never the PDF. Exactly this shape (Codex 2026-12-20):
                                        -- {"Q1": W, "Q2": W}, W = {"1".."5": D} (Monday-Friday),
                                        -- D = {"07:45": true, ...}: some of the 8 periods, keyed by their start
                                        -- (exactly PERIODS in timetable.js), true = class, false = free,
                                        -- null = « À vérifier » (so the demo's badge still shows on another device)
  updated_at  timestamptz not null default now()
)
```

**Private tables** (never reachable from the browser):

| Table | Holds | Filled by |
|---|---|---|
| `private.config` (one row) | allowed domain, maintainers' e-mails for alerts, sender address, **the counselor's notification address** (`counselor_notify_email`, 4.3: a reference to one row of `private.counselors`, required, so it can only name a counselor account; that row can't be removed while it is the notification address), the maintenance flag (12), `testers_only` (4.1: on by default) | runbook SQL, per environment |
| `private.testers` | the addresses that may sign in while `testers_only` is on (cio-dev). Checked at the first sign-in only | runbook SQL (cio-dev only) |
| `private.classes` | the fixed class list: name and level (4.2) | runbook SQL (real class names never in this public repo) |
| `private.counselors` | the counselor accounts: each address (lowercase, unique; stored before first sign-in) and, once it has signed in, its user id (unique; never overwritten by a different id), filled in by the trigger `link_counselor` at a Google sign-in made after the address was stored (4.3) | runbook SQL (addresses), `link_counselor` (user id) |
| `private.grid_requests` | her clicks on the grid, her meetings given in person, her week copies, her settings and her whole-day cancellations (one list for all since Codex #4 S2, 2026-12-23; `private.day_cancellations` is dropped): request id (unique), day (empty for a settings change only), what was asked, when; no name. A retry changes nothing, even if she changed her mind since (7.5; Codex #4, 2026-12-22). Emptied by the year-end deletion (9) | `set_cell`, `open_day`, `close_day`, `add_in_person_booking`, `copy_previous_week`, `update_settings`, `cancel_day` |
| `private.school_years`, `private.days_off` | the official calendar. Each day off has a **source**: `calendar` (generated from `schoolCalendar.js`) or `closure` (added by `private.close_days`, 8.3), one row per date. The generator only adds, changes or removes `calendar` rows (on a closure, only the name of the holiday it covers, 8.3), and the sync test compares only those, so the next calendar import keeps a sudden closure (Codex 2026-12-08). A year is only loaded if it has a first day, a last day and its Toussaint break (the generator refuses otherwise). **Q1/Q2 (Nadim, 2026-12-20):** each year also says which week is Q1 (e.g. the Monday of a Q1 week), the same for the whole school; to add to the generator and this table as a new migration; **waits for the date of one Q1 week and for the school's answer about holidays** (8.4) | generated from `src/data/schoolCalendar.js` |
| `private.topics` | topic list per level, in order | generated from `src/lib/topics.js` |
| `private.slot_starts` | valid start times for each slot length (bell grid, lunch excluded), **with the bell period each belongs to** (its window's start and end, Codex S5), so "two slots in a row between the same bells" is a lookup, not a guess | generated from `daySlotTimes()` in `src/lib/rules.js` (not `dayRows()`, which also has a lunch row with a start time) |
| `private.outbox` | e-mails and calendar updates waiting to go: kind + booking id or date (for a move, also the old date and start time), a fixed delivery id, state (`queued` / `claimed` until a time / `sent` / `failed`), attempts, next try. **No address, no text** | the functions and the tick |
| `private.days_closed` | days whose cutoff has passed, with the moment they closed and the time their « Liste définitive » is due: a closed day stays closed, and its list time doesn't move, even if she later changes the cutoff hour (section 7.2) | `private.settle_day` only: run by the tick, by `update_settings` in the same transaction as the new hour, and by `cancel_day` |
| `private.closures` | each closure's number, its days, and the name shown if one was chosen; a day can be in several (8.3) | `private.close_days`, `private.reopen_closure` |
| `private.calendar_cleanup` (M4b) | the ids of app-written calendar events still to delete after the year-end deletion. Ids only, nothing else | the year-end step |
| `private.lists_sent` | which days' « Liste définitive » went out | the tick |
| `private.year_end_runs` | which school years were wiped | the tick |
| `private.job_state` | last run and last success of each job | the tick (for monitoring) |
| `private.busy_blocks` (M4b) | her busy times: start and end only, no titles | calendar-sync |
| Supabase Vault | the calendar access token (M4b), the tick's shared secret | runbook / calendar-connect |

**Supabase's own sign-in tables** (`auth`): the account's address, name and Google id. Its audit table, which would copy the name and address at every sign-in and outlive the account, is kept empty by a trigger. `auth.flow_state` can keep a Google access key from a sign-in left halfway, even after the account is deleted: the year-end job must empty it, with a test (Codex #3 S10).

**Not stored anywhere:** e-mail texts, session notes, the timetable PDF itself (only the parsed class / no class grid is kept, in `timetables`), the demo's « Vos messages » log, and a separate notifications table (her « Vos notifications » are the late cancellations, read from `bookings`).

**From the demo to the database:** `students` → `profiles`; `slots` → `slots` (`copy_batch` replaces the batch id inside slot ids); `bookings` → `bookings` (plus a copy of the time, `cancelled_by`, `reminder_sent_at`); `settings` → `settings`; `messages` → only an outbox row until sent; `notifications` → derived; `timetable` → `timetables` (one row per student).

---

## 6. Who can read and change what

**Reads** (row-level security on every table; `anon`, i.e. not signed in, gets nothing):

| Data | Student | Counselor |
|---|---|---|
| Own profile | read | (not a student) |
| Other students' profiles | no | name and class of students who have a booking, inside `counselor_bookings()` (row-level security filters rows, not columns, so she gets no direct read on `profiles`) |
| Settings | read | read |
| Slots | only through `list_bookable_slots()`: open, free, a school day, not past the cutoff or the horizon. Returns id, date, start, end, plus, for each day of the window, why it is closed if it is (`closed`, `same_week`, `holiday` with its label, none): a reason the screen can't work out alone, revealing nothing about her schedule. Plus the slots of their own active booking (built, with its choices: 8.4). Première and Seconde students get the same list before Toussaint (they see the slots, with a kind message; `v1-scope.md`); booking is what's refused. Accounts with no known class, and students who already hold a booking: Q11. | all, only through `counselor_slots()` (8.1) |
| Bookings | their own, only through `my_bookings()` | active ones and late cancellations, only through `counselor_bookings()` (8.1) |
| Days off (holidays and closures) | `list_days_off(from, to)`: date and label, over any week (8.4) | the same |
| Own role | `my_role()` | `my_role()` |
| Timetable | their own | **no** (she never sees students' timetables) |
| Anything in `private` | no | no |

`list_bookable_slots` has to see other students' bookings (to leave taken slots out), so it runs with the owner's rights and returns only those four columns, and the booking's id on the student's own times. `counselor_bookings()` and `counselor_slots()` do the same for her (8.1). Every other read goes through row-level security, so the browser never puts a student id or address in a URL: the database already knows who is asking.

**Bookings are never read straight from the table (Nadim, 2026-12-08, Khaled's review item 3).** `my_bookings()` (student) and `counselor_bookings()` (her) return bookings with their **effective** status, `private.effective_status()` (7.2), so a pending request on a day past its cutoff already reads as **confirmed, with `auto_accepted` shown as true and a requested longer time as `dropped`** (her « Liste définitive » card marks those, `useDemoStore.js` `cutoffSummary` changes with it; 2026-12-18), even if the tick hasn't written it yet (the database was paused, the tick is late). The browser roles get no direct select on `bookings`. Both functions run with the owner's rights, like `list_bookable_slots`, and filter themselves: `my_bookings()` by `student_id = auth.uid()`, `counselor_bookings()` only after `is_counselor()`. `counselor_bookings()` also returns her in-person meetings (`source`, `in_person_name`; no class, no account); `my_bookings()` never can, since they have no `student_id`. The row-level security policies on `bookings` stay as a second lock. Tested with the tick stopped, and student A must get none of B's rows.

**Writes:** none directly. The tables grant no insert, update or delete to browser roles. Every change goes through one of these functions (`security definer`, `set search_path = ''`, callable only by signed-in users, revoked from `public` and `anon`):

- **Everyone signed in:** `my_role()`; a student: `list_classes()`, `choose_my_class(class)` (4.2).
- **Student:** `book_slot(slot_id, topic, topic_other, long_reason, long_reason_other, request_id)` (a `long_reason` = the student asks for a longer appointment; null = an ordinary one), `cancel_my_booking(booking_id, reason)`, `save_my_timetable(weeks)` (checks the shape, sets the school year), `delete_my_timetable()`.
- **Counselor:** `set_cell(date, start, kind, request_id)` (kind = open, protected or none: the state she wants, not a toggle, see 8), `open_day(date, request_id)`, `close_day(date, request_id)`, `cancel_day(date, request_id)` (new, 2026-12-08, see 8), `copy_previous_week(week_start, batch_id)`, `undo_copy(batch_id)`, `update_settings(request_id, slot_minutes, cutoff_time, approval_mode)` (an empty value = unchanged), `answer_request(booking_id, answer)` (answer = `accept`, `accept_long` or `refuse`; approval mode, **in the pilot**: Nadim, 2026-12-08; also answers a longer-time request when approval mode is off, 2026-12-18), `cancel_booking(booking_id, close_slot)`, `add_in_person_booking(date, start, name, topic, request_id)` (new, Nadim 2026-12-08, in the pilot, see 8), `move_booking(booking_id, to_slot_id)` (**not in the pilot; not finished**, see 8).
- **Jobs:** `private.tick()`, run by the scheduler only.

Each function follows the same order: who is calling → lock the rows it will touch (7.5) → **read the clock once, after the locks** (7.1) → check the rules → write → add outbox rows. A refusal raises a fixed **error code** (section 7.4). The app turns codes into French sentences in one file. Error messages never contain a name or an address.

**A student only ever touches their own booking.** `cancel_my_booking` finds the booking by its id **and** the caller's own profile id in the same locked lookup (`where id = booking_id and student_id = auth.uid() for update`), before looking at its status. A booking that doesn't exist and someone else's booking give the same answer (`booking_not_found`), so a guessed id reveals nothing. A test: student A sends B's booking id → refused, and B's booking, slot and e-mails are unchanged. (The demo finds a booking by id alone, `useDemoStore.js` `studentCancel`, because it has only one user at a time; that lookup is not ported.)

**Server-only work** (the Edge Functions reading the outbox, bookings or the calendar token) goes through a **direct database connection** (the `SUPABASE_DB_URL` that Edge Functions get built in) calling `private` functions. `private` is never opened to the API. No helper in `public` does this, because any signed-in student could call it. A test lists every function in the database and who may run it, and fails on anything unexpected. Supabase's default table permissions for browser roles are removed explicitly, and the GraphQL endpoint is switched off (not used).

**Limits against abuse:** `list_bookable_slots` returns at most the horizon (about 15 days); `update_settings` refuses anything that isn't one of her three settings (slot length, cutoff hour, approval mode; the horizon can't be changed).

---

## 7. Booking rules on the server

### 7.1 Time
- "Now" is always the **database's clock** in Beirut, which gives a local date and time. The server never trusts a date or time sent by the browser.
- **Read the clock after waiting, not before** (Codex #1). Postgres's `now()` is frozen at the start of the transaction. A booking that starts at 14:59:59 and waits two seconds for a lock would still "see" 14:59:59 and get in after the cutoff. So each function reads `clock_timestamp() at time zone 'Asia/Beirut'` **once, after taking its locks**, and uses that one moment for every rule in the call. (`update_settings` also takes a first look, only to know which days to lock, one more than needed; every rule uses the second reading.) Tested: a booking (and a cancellation near the session start) that waits on a lock across the deadline is refused.
- Columns keep the demo's model: `date` for days and `time` for wall-clock times (school time in Beirut), `timestamptz` for moments (created, sent). The demo's string format ("YYYY-MM-DD", "HH:MM") maps one to one.
- Summer time (UTC+2 / UTC+3) is handled by the time-zone database. Nothing is scheduled in UTC hours (section 9).

### 7.2 Every rule, and where the server enforces it

| Rule (`docs/rules.md`) | Server check | Where |
|---|---|---|
| No same-day bookings | the day is after today | `private.is_locked` |
| Cutoff: closes at the cutoff hour, exactly 2 calendar days before (weekends and holidays included) | now < (day − 2 days) + cutoff hour, **and** the day is not in `private.days_closed` (once closed and listed, a day never reopens because she moves the cutoff later) | `private.is_locked` |
| Same-week rule: this week only before the cutoff hour | if the day is in the current Monday–Sunday week: local time < `settings.cutoff_time` (her setting, 13:35 by default since 2026-12-18; decided 2026-12-03) | `private.same_week_closed` |
| Horizon: 2 weeks | day ≤ today + 14 days (confirmed 2026-12-03) | `private.within_horizon` |
| School days only (official calendar) | Monday–Friday, not in `days_off`, **and inside a listed school year** (between its first and last day). A date outside every listed year is never a school day: if next year's calendar is missing, nothing can be opened, copied or booked, and no list is sent, until it is added. (The demo's `isSchoolDay` treats days after the last listed year as school days; the JS changes with the SQL, Codex #4.) Cancelling an existing booking always stays possible | `private.is_school_day`, slots trigger, `book_slot`, the tick |
| Bell grid; lunch never bookable; no slot crosses a bell | start time is in `private.slot_starts` for the week's length; end = start + length | slots trigger |
| A week keeps its slot length | new slots use the length of that week's existing slots, else the setting; « Copier la semaine précédente » into an empty week keeps the copied week's length (8.2) | counselor functions |
| One upcoming booking per student | no other active booking of theirs **whose session hasn't ended yet** (Q10, decided 2026-12-04: a student can book again from the end of their session), counting its **effective** status (a pending request on a locked day counts as confirmed, even before the tick has written it); "hasn't ended" uses the booking's own `end_time`, which is the end of the second slot once 50 minutes are granted (Codex B2: no new booking at 09:06 during an 08:40–09:30 session); their profile row is locked during the check | `book_slot`, `move_booking` |
| (Abuse) No booking churn to flood e-mails | at most a few bookings per student per 24 h, cancelled ones included (number to set: e.g. 5) → `too_many_bookings` | `book_slot` |
| Slot is open and free | kind = open; no row in `slot_holds` for it (its primary key allows one appointment per slot) | `book_slot` + `slot_holds` |
| Terminale only until the end of the Toussaint break | level = terminale, or today is after the last day of the Toussaint break of the school year today belongs to (in summer: the coming year's; no break known = no restriction), exactly like `toussaintEnd` in `dates.js` | `private.level_blocked` |
| Topic from the student's level list | (level, topic) exists in `private.topics` | `book_slot` |
| « Autre »: 1–25 characters, nothing else free | table check constraints | `bookings` |
| Only CPF accounts | "Before User Created" hook + profile required | Auth hook |
| Only the counselor accounts do counselor actions | `is_counselor()`: the caller's user id is in the short list (4.3) | `private.counselors` |
| Students see only « Disponible » slots and their own booking | `list_bookable_slots` + row-level security | section 6 |
| Late cancellation: a reason from the fixed list; the slot closes; she is told at once | `cancel_my_booking` | |
| Cancelling always possible until the session starts | `cancel_my_booking` refuses only once the session has started | |
| Approval mode: requests; **accepted automatically at the cutoff** (**in the pilot**: Nadim, 2026-12-08; accept instead of decline: the counselor, 2026-12-18) | `book_slot`; tick step 1. **A pending request on a locked day counts as confirmed everywhere** (normal length, `auto_accepted`), even before the tick has written it: one function, `private.effective_status(booking)`, is used by every read and every check. `answer_request` no longer applies to it (her refusal afterwards is `cancel_booking`), `cancel_my_booking` treats it as a confirmed booking past the cutoff (late-cancellation reason, notice to her), the one-booking check counts it, reads show it confirmed | |
| Longer appointment: two slots in a row, between the same bells, only with her yes (2026-12-18) | **"The next slot"** = on the same date, starting exactly at this slot's end, **in the same bell period** (`private.slot_starts`), in a week whose slots are **25 minutes** (Nadim, 2026-12-18: so « 50 min » is always true). `book_slot` accepts a request (a `long_reason` from the fixed list; « autre » with 1–30 characters, else `long_reason_invalid`) only if that next slot exists, is open and free and not in a busy time; otherwise `long_not_available`. It **doesn't hold** that slot: others can still book it. **One rule for "no longer possible"** (Codex S6): any action that makes the next slot not open-and-free (a student books it, she records a walk-in on it, protects or closes it, a busy time covers it) sets a `requested` time to `dropped` in the same transaction, under the day lock (7.5). **`dropped` is final**, even if the slot frees up again (Codex B4). `accept_long` rules: section 8. At the cutoff a `requested` time is `dropped` (settlement, 9) | `book_slot`, `answer_request`, every grid and booking action, `slot_holds` |
| A time she gives in person is never booked online (Nadim, 2026-12-08; **in the pilot**) | `add_in_person_booking` writes a confirmed booking on that cell's slot (creating the slot if the cell was closed); the unique index then refuses any student; the slots' no-overlap rule refuses a second slot on the same time. The student rules (cutoff, same-week, horizon, Terminale, one booking, approval mode, topic per level) don't apply to her; school day, bell grid, lunch, the week's length and "not in the past" do | `add_in_person_booking` + index |
| Her busy times in Google Calendar close slots (M4b) | open slots overlapping `private.busy_blocks` are not bookable | `list_bookable_slots`, `book_slot` |

### 7.3 The time functions, with the new rules (STATUS task 4)

```sql
-- Weeks run Monday–Sunday.
private.week_start(d date) := d - (extract(isodow from d)::int - 1)

-- Closed for students: today and past days, from the cutoff hour exactly 2 calendar days before,
-- or already recorded as closed (so moving the cutoff later never reopens a listed day).
private.is_locked(d date, now_local timestamp, cutoff time) :=
     d <= now_local::date
  or now_local >= (d - 2) + cutoff
  or exists (select 1 from private.days_closed c where c.day = d)

-- Same-week rule: a day of the current week is bookable only before the cutoff hour.
-- (13:35 by default since 2026-12-18.)
private.same_week_closed(d date, now_local timestamp, cutoff time) :=
     private.week_start(d) = private.week_start(now_local::date)
 and now_local::time >= cutoff          -- her « Heure limite », 13:35 by default (decided 2026-12-03, hour 2026-12-18)

private.within_horizon(d date, today date, weeks int) :=
     d <= today + 7 * weeks             -- weeks = 2: today + 14 days (confirmed 2026-12-03)
```

- **Changing the cutoff hour never reopens a day or moves a list that was due** (Codex #1). Example: Saturday's 15:00 tick is late, and at 15:01 she changes the hour to 18:00. Without care, Monday would reopen and its list would move to 18:05. So `update_settings` and the tick both lock the settings row, and in the same transaction as the new hour, `update_settings` records in `days_closed` every day whose deadline **under the old hour** has passed (it saves the old hour first, then runs `private.settle_day` for each with its closing time, the same step the tick runs, section 9). Each recorded day keeps the time its list is due, and the list follows that recorded time, not the current setting. Tested both ways round, with a late tick.
  - **Moving the hour earlier, past the moment** (Nadim, 2026-12-20, Codex #4 Q1): a day whose deadline under the old hour hasn't passed but under the new one has closes **when she saves**, and its list is due 5 minutes later (14:00 save → 14:05 list, not the overdue 13:40). `update_settings` records it in `days_closed` with that closing moment, so moving the hour back doesn't reopen it.
  - **The JS side does the same** (Codex #4 B1): `closuresBeforeHourChange` in `rules.js` gives the closures to record, the demo keeps them in `closedDays` (the twin of `days_closed`), and every rule that can see a closed day takes them (`isLocked`, `dayBookingBlock`, `studentBookingBlock`, `cancellationKind`, `lockMoment`, `nextSummary`). In the live app the screens read the recorded days from the server.
- A day's « Liste définitive » becomes simple: day D's list is due at (D − 2) + cutoff + 5 minutes, one list per day, on any day of the week (Monday's on Saturday). `daysLockingOn()` in `rules.js` is replaced by "D − 2" when the new rule is coded (STATUS task 4, Codex checkpoint #4).
- **Built (2026-12-20, session 35; `supabase/migrations/20261220100000_time_rules.sql`).** As sketched, plus: `private.now_local()` is the only function that reads the clock (`clock_timestamp()` in Beirut), every rule takes that moment as an argument; `private.lock_moment(d, cutoff)`; `within_horizon` takes the moment instead of today; `private.toussaint_end` and `private.level_blocked` (Terminale rule); `private.booking_block(d, now, cutoff, horizon_weeks, level)` returns the first reason that applies, in this order: `closed`, `not-school-day`, `same-week`, `too-far`, `no-level`, `terminale-only` (null = bookable), the same order as `studentBookingBlock` in `rules.js`. A missing value always blocks. All private, run with the caller's rights, so `book_slot` (owner's rights) must read the hour and horizon from `settings`, never from the caller. Shared examples: `test/rule-cases.json` → `src/lib/ruleCases.test.js` and the generated `30_rule_cases.test.sql` (`npm run gen:rule-cases`). The JS `isSchoolDay` is now false outside the listed years too.
- **After Codex #4 (2026-12-20, session 36).** JS: one day check, `dayBookingBlock` (closed, not a school day, same week, too far), used by the student screens and her tooltips; `studentBookingBlock` = that + the level, and a missing level is `no-level`. A missing or unreadable hour or horizon blocks, as in SQL; the database's `13:35:00` reads as 13:35 (`cutoffHour`). The hours she can pick and the default live once, in `CUTOFF_TIMES` / `DEFAULT_CUTOFF_TIME` (`rules.js`), and a test keeps them equal to the `settings.cutoff_time` check. The shared examples can now carry recorded closures (`closed`, written into `days_closed` for the SQL run). **List timing is implemented in JS only** (`nextSummary`, cutoff + 5 min or the recorded time); in SQL, `private.settle_day` writes `days_closed.list_due_at` (built 2026-12-23, 8.2); sending the list comes with the tick (M4), with the tests in 14.
- The worked examples in `docs/v1-scope.md` (Booking rules) become test cases for both sides. Its "Week after" column was corrected for the horizon on 2026-12-03.

### 7.3b `book_slot` and `cancel_my_booking` (built, night shift 2026-12-21; Codex checkpoint #4)

`supabase/migrations/20261221000000_book_slot.sql`. As designed in 6, 7.2 and 7.5, with these choices:
- **Order in `book_slot`** (reordered after Codex #4's review, 2026-12-21): signed in → request id → **the caller** (`private.account_refusal`: a profile, an address on the school's domain checked by the database itself (4.1, exact match against `private.config.allowed_domain`; no config row = nobody), not a counselor, by link or by stored address) → a retry with the same id (unlocked, so a retry finds its booking even if the slot is gone since) → locks begin: **the config row (shared)**, then maintenance → `class_unknown` (a first look, without the locks) → the slot exists → settings (shared), the day (`private.lock_day`), the profile, the slot and, for a longer request, the next slot → **the clock, once** (`private.now_moment()`: one instant; Beirut time read from it; every rule below uses this read; the early retry answer and the first class look read it before the locks, and neither decides a booking) → the caller again → the retry again (a copy sent while the first was still running) → the same slot already booked by this student (a second tap: that booking, success, and the tap's id is kept in `private.booking_retries`) → `class_unknown` (no class, or a class set for another year than `private.current_school_year`) → **every time rule of the day** through `private.booking_block` (the hour and horizon from `settings`) → open and free → one upcoming booking → 5 per 24 h (cancelled ones counted, by `created_at`, the instant read after the locks) → topic → « Autre » → longer-time reason and the next slot → the booking and its hold **in one statement** (so the commit-time hold check also passes when constraints run at once) → a `requested` longer time whose next slot this was becomes `dropped`. Free text is trimmed by `private.trim_text`, which removes exactly what JavaScript's `trim()` removes, then judged by `private.is_clean_text` (the twins in `src/lib/text.js`; shared examples `test/text-cases.json`, generated `33_text_cases`).
- **Why this order** (Codex #4 B4, B5): a refusal about the caller comes before anything about the slot, so it never depends on which slot was sent; and the day's rules come before "open and free", so on a closed day a free slot, a taken one and her protected time all get the day's answer. What is left: an id of a slot deleted since (a late cancellation, or she closed it) gets `slot_not_available` where a slot still there gets the day's answer; the student only knows that id from an earlier week view.
- **The clock is one instant** (Codex #4 B2): `private.now_moment()` is the only function that reads the clock (`clock_timestamp()`); `private.now_local()` is Beirut time read from it. On the night Lebanon goes back to winter time, 23:00–00:00 happens twice, and a Beirut wall-clock time can't say which; the 24-hour limit and `created_at` / `updated_at` use the instant. The trigger below reads the clock itself (it also guards rows written past the functions); on `book_slot`'s path it reads a moment later, which can only find fewer sessions still running (Codex #4 S3).
- **Retries after a second tap** (Codex #4 B1): a second tap on a slot the student already holds is answered with that booking, and its request id is kept in `private.booking_retries` (deleted with the booking; at most 5 per booking, so a script can't fill the database; a 6th tap's retry after a cancellation would book again, an accepted trade). A retry of that tap after the booking was cancelled gets the cancelled booking back instead of booking the slot again.
- **The maintenance switch is a lock, not a snapshot** (Codex #4 S2): `book_slot` reads the config row `for share`, first of its locks. So turning the switch on waits for the bookings already running, and a booking sent while it is being turned on waits and then sees it.
- **The answer** of both functions is the booking as it is now (`private.booking_answer`): id, effective status (`private.effective_status`), `auto_accepted`, date, times, topic and its words, effective longer-time status, who cancelled, late reason. Nothing else: no student id, name, class or address.
- **`cancel_my_booking`:** checks the caller as `book_slot` does, finds the booking by id and caller before and after the locks (settings, day, booking, then its slots and their holds, in id order: a wait for any of them also comes before the clock, so a cancellation that waited past the session's start is refused, Codex #4 B3), re-checks its day, reads the clock; already inactive → returned as it is; `private.cancellation_kind` (the twin of `cancellationKind`, shared examples in `test/cancel-cases.json`, generated `32_cancel_cases`) says free / late / none. Free: holds freed, slots stay open, a reason sent anyway is not stored. Late: a reason from the list (ids `malade`, `controle`, `cours`, `autre`), the held slots are deleted (her free time); a request still pending there is stored as accepted automatically, as the student saw it. A longer time still waiting is stored as `dropped`, free or late (Codex #4 S8); a granted one stays `granted`. Cancelling works with the maintenance switch on.
- **The table's second lock for « one upcoming booking »:** trigger `bookings_one_upcoming` locks the student's profile and refuses a second active booking whose session hasn't ended, for any row written past the functions. It runs when a booking becomes active (a new row) and when an active booking moves to another day (Codex #4 S1), so accepting, settling or granting a request on its own day never takes the profile lock after a booking lock. **`move_booking` (after the pilot) must lock the student's profile before the booking.**
- **Not yet:** the outbox rows (M4: a request or confirmation e-mail from `book_slot`, the late-cancellation notice from `cancel_my_booking`, marked in the code), busy times (M4b). (The reads, `my_bookings` and `list_bookable_slots`: 8.4.)
- **Tests:** `40_book_slot` (each refusal sent as a signed-in student, at chosen moments, including both 23:30s of the October clock change: the test replaces `private.now_moment()` inside its own rolled-back transaction) and `41_booking_races` (real races between connections through `dblink`, which comes with Postgres: same slot, 20 students on one slot, 5 taps on 5 days, a retry in flight, a booking and a cancellation that wait for a lock across the cutoff, a cancellation that waits for its slot past the session's start, a booking that waits for its slot row past the cutoff, a longer request against a booking of its next slot both ways, the maintenance switch against a booking both ways, a walk-in against an online booking both ways, the week-length lock, the counselor/class lock, the trigger's own lock). Each "waits" check asks Postgres which connection blocks it (`pg_blocking_pids`), so a slow call can't pass for a blocked one (Codex #4 S4). The race file commits its fake rows and a test clock for its duration and removes both, by exact id (`supabase/README.md`).
- **Hosted Advisors:** Supabase's newer checks may flag `book_slot` and `cancel_my_booking` as « security definer function executable by authenticated » (WARN). That is the design (section 6): signed-in users only, the caller from `auth.uid()`, an empty `search_path`. The local CLI doesn't run that check today; if CI's Advisors step starts failing on it, record it as an accepted exception rather than changing the design.

### 7.4 Error codes (the app maps each to one French sentence)
`not_signed_in`, `no_profile`, `not_a_student`, `class_unknown`, `slot_not_available` (taken, closed by her, never open, in the past, or in one of her busy times), `day_closed`, `same_week_closed`, `too_far`, `not_school_day`, `one_booking_limit`, `terminale_only`, `topic_invalid`, `other_text_invalid`, `booking_not_found` (doesn't exist, or isn't yours: same answer), `session_started`, `reason_required`, `not_counselor`, `cell_has_booking`, `bad_slot_time`, `long_not_available` (the next slot was taken or closed: her « 50 min » answer fails, the request stays as it was), `too_many_bookings`, `long_reason_invalid`, `not_requested` (`accept_long` on a booking with no waiting longer-time request), `maintenance`, `day_past` (`cancel_day`, or a change to her grid, on a day before today), `request_expired` (`answer_request` once the day's cutoff has passed: the request is accepted, she cancels it instead), `already_answered` (`answer_request` on a booking answered otherwise or cancelled meanwhile), `bad_request` (a missing or unknown value sent to one of her functions: a bug in the app, never her doing; the three added 2026-12-22), `label_invalid`, `preview_changed`, `no_school_year`, `bell_grid_has_slots`, `day_off_has_bookings`, `school_year_has_bookings`, `holiday_has_meetings` (the closure line and the calendar import, 8.3: seen by whoever runs them, never by the app), `name_invalid` (`add_in_person_booking`: more than 40 characters, a line break or an invisible character; added 2026-12-23), `request_id_required` (`book_slot` without a request id; added 2026-12-21), `timetable_invalid` (`save_my_timetable`: anything else than the class / no class grid; added 2026-12-24), `not_school_account` (an account whose address isn't on the school's domain; sign-in refuses it first, the database checks it again; added 2026-12-21, Codex #4 B4), `google_only`, `testers_only`, `account_conflict`, `account_locked` (sign-in, 4.1), `class_invalid`, `class_already_set`, `no_school_year` (`choose_my_class`, 4.2; all added 2026-12-22), `booking_moved` (`cancel_my_booking` found its booking on another day than the one it locked: nothing can cause it until `move_booking` exists). Who is calling (`no_profile`, `not_school_account`, `not_a_student`, `class_unknown`) is checked before anything about the slot, so it is the same answer for any slot. Then the day's own rules (`day_closed`, `same_week_closed`, …), the same for every slot of that day, and only then "open and free": a protected, taken or unknown slot all give the same `slot_not_available` and reveal nothing (Codex #4 B5, 7.3b).

### 7.5 Two students, double taps, two tabs
- **Same slot, two students at the same instant:** the unique index lets exactly one commit. The other gets `slot_not_available` (« Ce créneau vient d'être réservé, choisissez-en un autre »). This is the race test of M1.
- **Same student, double tap or two tabs:** `book_slot` first locks the student's profile row, so the second call waits and then sees the first booking. If it is for the **same slot**, it returns that booking as a success and writes nothing more (no second e-mail). Otherwise: `one_booking_limit`. The button is also disabled while waiting.
- **One lock order everywhere:** the config row (shared; `book_slot`, so the maintenance switch waits for running bookings, Codex #4 S2) → settings → **the day** → the student's profile → the booking → slots → their holds → the week (only to create slots) → the counselor's own line in `private.counselors` (shared) (several days, bookings or slots: by date or id). A function skips what it doesn't need but never takes them in another order, so two functions can never wait on each other forever. Two exceptions, both safe because every writer of a day's bookings holds that day's lock: `book_slot` and `private.drop_long_requests` update other bookings of the day (a longer time that can't be given any more) after locking slots. Last of all, a click's own id (`(3, id)`, `private.is_new_grid_request`).
- **The day lock (Codex 2026-12-18, B5).** Every function that changes bookings, holds or slots of a day D first takes a transaction lock on D (`pg_advisory_xact_lock` on the date; several days in date order). So creating a longer request, granting it, booking or closing its next slot, and the walk-ins and grid actions that touch that slot never run at the same time for the same day: each sees the other's result, and the "drop the request" step can never deadlock. At a school counselor's volume this costs nothing. The `slot_holds` key stays the final guard. The day lock uses the one-number form (`pg_advisory_xact_lock(bigint)`); the two table-level locks of Codex 2026-12-20 use the two-number form, a separate key space: `(1, week)` in `slots_guard` before it chooses a week's slot length, taken when a slot is created, so **after** the day locks; `(2, account)` when a counselor row is linked or a profile gets a class. A third, `(3, click id)`, only shows that two actions use the same id at the same moment: the second is refused (`bad_request`), because it read the clock before that wait (Codex #4 B1, 2026-12-23). **Every function takes all its day locks before creating any slot**, so the week lock comes after them. **The clock is read after the week lock too** (Codex #4 B3, 2026-12-22): an action that may create a slot takes that lock itself, before the clock, instead of leaving it to `slots_guard`; otherwise a wait there could cross midnight.
- **Her account is checked twice** (Codex #4 B2, 2026-12-22): at the start, and again once the locks are taken, with her line in `private.counselors` locked (shared) until the end. So an account taken off the list while its action waits is refused, and a removal waits for an action already under way.
- **Every function that changes bookings or slots takes the settings lock first** (Codex 2026-12-08; the read-only functions take no lock: each call sees one snapshot of the database, Codex #4 S4): shared in `book_slot`, `cancel_my_booking`, her grid and booking actions and the tick; **exclusive** in `update_settings`, `cancel_day`, `calendar_guard` and `private.close_days`, through `private.lock_settings_alone()`: a lock on the table, so later calls queue behind it (on the row, a script sending bookings in a loop could keep her waiting until a timeout; security audit, 2026-12-23). So a whole-day action runs alone: no booking can slip in between "find the day's bookings" and "remove the free slots". It waits at most for the few milliseconds the other calls take. After getting its locks, each function reads the clock and the rows again.
- **She records an in-person meeting while a student books the same time online** (Nadim, 2026-12-08): if the cell has an open slot, both lock that slot row and the unique index lets one booking through. If she loses, she gets `slot_not_available` (« Ce créneau vient d'être réservé en ligne ») and sees the student's booking, so she can offer the walk-in another time on the spot. If the cell was empty, there is no row to lock yet: two counselor accounts creating a slot there at once (an in-person meeting, `set_cell` or « Copier la semaine précédente ») meet on the slots' no-overlap rule. The day lock (above), taken by every one of these functions, makes the second one wait and then see the first one's slot, so neither meets a raw database error (`slot_not_available` for an in-person meeting; `open_day` and the copy leave that cell as they find it; `set_cell` is a click on that very cell, so the last click wins).
- **She grants 50 minutes while a student books the next slot** (2026-12-18): both take the day lock, so one runs first. Student first → the longer time is `dropped`, and she gets `not_requested` (section 8, step 4; she can still accept at 25 min). She first → the slot is held, and the student gets `slot_not_available`. Same for a student creating a longer request while another books its next slot: whoever is second sees the first's result.
- **She closes a slot while a student books it:** both calls lock that slot row (the student after their profile, which she never locks). Whoever commits first wins, and the other sees the new state.
- **A reply lost on the way back** (Codex #1: weak school Wi-Fi). The action worked, but the screen never heard. Every action must be safe to send again:
  - `book_slot` carries a `request_id` the app picks once per tap. A retry with the same id books nothing new and returns **that booking as it is now**, with its effective status (Codex 2026-12-08: not the first answer, which could say « confirmé » for a booking cancelled since); the app then reloads `my_bookings()`. This check comes before "slot taken", so a retry isn't told its own booking took the slot.
  - `cancel_day` carries a `request_id` too, recorded in `private.grid_requests` with the date, in the same transaction. A retry with the same id changes nothing, even if the day was reopened and booked again in between.
  - Her grid actions state the result she wants (`set_cell(…, 'open')`); the demo's toggle (`toggleCell`) would close a cell it had just opened. They also carry a `request_id`, one per click, kept in `private.grid_requests` (Codex #4 B1, 2026-12-22): stating the result isn't enough if she changed her mind on another device before the retry arrives (« open » sent again would undo her newer « protected »). An id already used for another action is refused (`bad_request`), never a false success, whichever of her actions used it (Codex #4 S2, 2026-12-23). **What the server can't see:** a click lost on its way out, whose retry arrives after a newer click, looks new. **To do at M3:** a new id for each click (tested), and after a network error on her grid the app reloads it first, and sends the click again only if that time hasn't changed.
  - `copy_previous_week` uses the `batch_id` the app picked for that click: if that copy was already made, nothing is copied and it returns how many of its slots are still there. The id is kept in `private.grid_requests`, with her other clicks, so a retry is recognised even if the copy created no slot or all its slots were removed since (Codex 2026-12-20 S5; built 2026-12-23).
  - Cancelling, answering or moving something already in the asked-for state returns success with nothing written.
  - The app retries automatically only on a network error, with the same ids; never after an error code.
- **Screens out of date:** if the screen thought a slot was free and the server says no, the app shows the message and reloads the week. The server is right.

---

## 8. Counselor actions on the server

Each demo action (`reducer` in `src/state/useDemoStore.js`) becomes a function with the same behaviour, plus the checks the demo left to the screens:
- `set_cell`, `open_day`: open or protect only on school days; **`open_day` makes an empty 7:45 cell protected, not open** (it only ever fills empty cells, so a 7:45 she opened stays open when she clicks it again: tested) (the counselor, 2026-12-18: time to arrive and settle in); she opens it with `set_cell`; never touch a cell holding an active booking; use the week's slot length; only grid start times. Her click still behaves like the demo's toggle: the screen sends the state the click means (open → closed, closed → open).
- `close_day`: removes only free open slots (bookings and protected time stay).
- `copy_previous_week`: copies last week's slots into empty cells, from today on, school days only, same length; tags them with one `copy_batch`. `undo_copy` removes that batch except slots booked in the meantime.
- `update_settings`: only the allowed values. A new slot length applies by itself to weeks with no slots yet. A new cutoff hour also closes, in the same transaction, the days already due under the old hour (7.3). **Switching approval mode off leaves waiting requests as they are** (Nadim, 2026-12-08, Khaled's review item 6, same as the demo's `updateSettings`): she can still answer them, otherwise the cutoff accepts them (normal length). Tested.
- `answer_request(booking_id, answer)` (approval mode, **in the pilot**: Nadim, 2026-12-08). In this order (Codex 2026-12-18, B4 and S7):
  1. settings lock, day lock, booking lock; then the clock;
  2. **already in the asked-for state → success, nothing written** (a lost reply, or another counselor account answered the same way): `accept_long` on a `granted` booking, `accept` on a confirmed booking with no waiting longer time, `refuse` on a refused one;
  3. the day is locked (past its cutoff) → `request_expired`; she uses `cancel_booking` instead;
  4. the answer:
     - `accept`: a pending booking → confirmed at its normal length; a `requested` longer time → `dropped`. On a booking already confirmed (approval mode off), this just declines the extra time;
     - `refuse`: a pending booking → refused (the whole request). On a booking **already confirmed** with a waiting longer time: **only the extra time** is declined (`dropped`), and the 25-min appointment stays (Nadim, 2026-12-18); she cancels it with « Annuler » if she wants;
     - `accept_long`: only if `long_status = 'requested'` (else `not_requested`), the booking is pending or confirmed, it holds only its first slot, and the next slot (7.2) is still open, free and not in a busy time (else `long_not_available`). Then: hold the next slot (`slot_holds` position 2), move `end_time` to that slot's end, `granted`, and confirm the booking if it was pending;
  5. one e-mail to the student, stating the length: accepted, refused, or, when a booking already confirmed at 25 min is granted 50, a short « Votre rendez-vous passe à 50 minutes » (Nadim, 2026-12-18). No e-mail to her. From M4b, a grant also queues a calendar update of the existing event (11).
  **After the cutoff she refuses with `cancel_booking`** (the counselor, 2026-12-18: unanswered requests are accepted, and she may refuse them afterwards).
- **What the pilot leaves out is left out on the server too** (Codex 2026-12-08): `move_booking` doesn't exist yet. (Approval mode is in the pilot, so `update_settings` accepts it and `answer_request` is built: Nadim, 2026-12-08.) The pilot's screens drop every mention of moving, e.g. the demo's toast after « Fermer la journée » (« Cliquez dessus pour l'annuler ou le déplacer », `CounselorView.jsx`) becomes « pour l'annuler ».
- `cancel_booking(booking_id, close_slot)`: only an active booking **whose session hasn't started** (its `start_time`), else `session_started` (Codex S4: an old tab can't cancel yesterday's session). Status cancelled, `cancelled_by = counselor`; its holds go with it (both slots of a 50-min appointment); `close_slot` closes **every** slot it held; one e-mail (none for an in-person meeting: no address).
- `add_in_person_booking(date, start, name, topic, request_id)` (**new, Nadim 2026-12-08, in the pilot**; `v1-scope.md`, Counselor side, item 12). Walk-ins stay possible for good, so when she gives a student a time face to face she records it here, and nobody can book it online.
  - **Where:** any cell with no active booking, on a school day, from now on (a session that has already started can't be added). Bell grid start times only, with the week's length, as `set_cell`. Closed cell → a new open slot is created; open or protected cell → that slot becomes open. Then a `confirmed` booking with `source = in_person` goes on it, in the same transaction. Lunch is never a cell.
  - **Not applied** (she decides in person): cutoff, same-week, horizon, Terminale only, one booking per student, approval mode (it is confirmed at once), the topic list per level.
  - **Name:** optional, 1–40 characters, trimmed, no line breaks or invisible characters; empty → stored as null and shown « Rendez-vous en personne ». **Topic:** optional, any id in `private.topics` except `autre`.
  - **Safe to send twice:** `request_id` (one per click) is checked first; a retry returns the meeting as it is now.
  - **Locks:** settings (shared) → the day → its slots → the week (7.5). Taken in the meantime → `slot_not_available`.
  - **No e-mail, no reminder** (no address). It appears in `counselor_bookings()`, her grid, « Prochains rendez-vous » and her « Liste définitive » (as « en personne », with the name if typed), and from M4b in her calendar like any booking. She cancels it with `cancel_booking`, with no e-mail. If she ends up with the same student both in person and online, nothing links the two: she sees both and cancels one.
  - **Not undone by other actions:** `close_day` and `undo_copy` already skip booked slots; `cancel_day` and `private.close_days` cancel it with the day's other bookings, without an e-mail for it.
- `cancel_day(date, request_id)` (**new, Nadim 2026-12-08**, Khaled's review items 2 and 10; in the pilot). For the morning she is ill: one action instead of cancelling six bookings one by one. In this order, in one transaction (made safe by Codex, 2026-12-08):
  1. take the settings lock **exclusively** (7.5); a `request_id` already in `private.grid_requests` → success, nothing written (checked first, so a late retry isn't refused); then read the clock; a day before today → `day_past`;
  2. if the day is past its cutoff, run `private.settle_day` for it (9; it works even if the day is already in `days_closed`), so no stored `pending` row or `requested` time is left;
  3. cancel every active booking of that day **whose session hasn't started**, judged on the booking's own `start_time` (a student seen at 08:40 gets no « annulé » e-mail when she falls ill at noon; and a 50-min session that started at 08:40 is kept **whole** at 08:55, Codex B3), each with the kind e-mail to the student, and remove their queued reminders (10);
  4. remove the day's free open slots (like `close_day`; a time protected before a meeting in person is protected again, 8.2); record the `request_id`.

  The button **does not** make the day a holiday: she can open it again later. Its screen element (« Annuler les rendez-vous de la journée », with a confirmation) is new, so Nadim approves its look before it is built (rule 8). `private.close_days` (section 9) does the same steps for a school closure, plus the day off.
- `move_booking` (**not in the pilot, and not finished: Nadim, 2026-12-08**). She can't see when the student is free: their timetable is theirs only (`decisions.md`, 2026-12-04), and many students won't import one. So today a move is blind: the student may have class at the new time and not come. Before it is built, decide how a move learns or checks that the new time suits the student (options discussed with Nadim on 2026-12-08: a clearer e-mail with « annuler et choisir un autre créneau », a « Compatible » mark for students who imported a timetable, which needs the school's OK, or a suggested time the student accepts), using what the pilot shows. During the pilot she cancels, and the student books again. The checks below stay valid whatever is chosen (Codex #1: the demo left these checks to its dialog):
  - the booking must be movable: active, and its session not started;
  - the target must be open, free, on a school day, **in the future** (from tomorrow, as in the demo's dialog), and not in one of her calendar busy times;
  - it locks the student's profile and checks "one upcoming booking" on the result, so a move can't give a student two upcoming sessions;
  - it then updates the slot and the time copy, **clears `reminder_sent_at`** (so the new day gets its reminder), and puts the old date and start time on the outbox row (the « déplacé » e-mail names both).
- Her actions are not bound by the students' cutoff (as in the demo).

### 8.1 Her reads and first actions (built 2026-12-22; Codex checkpoint #4 handled, `docs/reviews/2026-12-22-counselor-actions.md`)

`supabase/migrations/20261222100000_counselor_actions.sql`: `counselor_slots`, `counselor_bookings`, `set_cell`, `open_day`, `close_day`, `answer_request`, `cancel_booking`. As designed in 6, 7.5 and 8, with these choices:
- **Slots are read through a function, not a row-level security policy.** A policy on `slots` would need browser roles to run `private.is_counselor()`, so to enter `private`. Nobody has any right on the table.
- **The reads take a first day** (`p_from`, today in Beirut if empty) and return everything from it on, as **one JSON list**: the API silently cuts rows after 1,000. `counselor_bookings` returns what her screens show: active bookings, late cancellations and the meetings in person the school cancelled (8.3), not the requests she refused nor what else was cancelled in time (rule 2). There is no earliest day: the year-end deletion is what limits what can be read.
- **`counselor_students()` is dropped: each booking carries its student's name and class** (code review). Two lists read a moment apart can disagree: a student who cancels in between would leave a booking without a name on her screen. The store builds the demo's `students` list from the bookings, one entry per booking (keyed by the booking's id): **the student's account id isn't sent** (Codex #4 Q1), nothing she does needs it.
- **A refused or cancelled booking no longer carries its topic, reasons or the student's words** (security audit, rule 2): her late-cancellation notice only needs who, when and why. In the same way, the reason for a longer time is sent while it waits or once she gave it, no longer once it is declined (Codex #4 Q2).
- **Her grid works from today on** (`day_past` before, as in the demo). Closing also works on a day that became a holiday, so what is left on it can be cleared; opening and protecting don't. A copied time she changes herself leaves its copy (`copy_batch` emptied), so « Annuler » won't remove it.
- **One rule for "no longer possible"** (7.2): `private.drop_long_requests(day)`, called after any change to the day's slots, drops every waiting longer time whose next slot is no longer open and free. A copy undone and a meeting given in person call it too (8.2).
- **`answer_request`, every case** (three accounts can answer the same request; a « success » is always what she asked):

  | The booking is… | `accept` | `accept_long` | `refuse` |
  |---|---|---|---|
  | a request | confirmed, 25 min | `not_requested` | refused |
  | a request with a longer time waiting | confirmed, 25 min | confirmed, 50 min | refused |
  | confirmed, longer time waiting | 25 min stays | 50 min | 25 min stays |
  | confirmed, nothing waiting | success, nothing written | `not_requested` | `already_answered` |
  | confirmed at 50 min | `already_answered` | success, nothing written | `already_answered` |
  | refused | `already_answered` | `already_answered` | success, nothing written |
  | cancelled | `already_answered` | `already_answered` | `already_answered` |
  | past its day's cutoff, still waiting | success, nothing written (the cutoff accepted it) | `request_expired` | `request_expired` |

  Past the cutoff, `refuse` (and « 50 min ») is `request_expired` on any active booking, except one already at 50 minutes (as in the table). One retry is told `already_answered` instead of success: « Refuser » sent twice on a confirmed booking whose longer time was waiting. The database can't tell it from an old tab trying to refuse the whole appointment, and a false « refusé » would be worse.
- **`cancel_booking`** on a booking already cancelled returns it as it is and closes nothing, even if she asked to: `cancelled_by` says who did it. `slot_id` doesn't say if the time is free (it may be protected or taken again since: Codex #4 S2). **To do at M3:** when the student cancelled first and she had asked to close the slot, the screen reloads her slots and bookings, and only then tells her if the time is still open (both times, for 50 minutes).
- **To do at M3, before the demo's helpers read real data** (Codex #4 S8): tests on the conversion from these answers to the store. The frozen demo differs on three points: it opens an empty 7:45, refuses an unanswered request at the cutoff, and shows the second slot of a 50-minute appointment as free.
- **To do when `book_slot` is next replaced (M4, its e-mails), before the pilot:** its first check of a retry must read the settings and the clock **before** the booking. Today it reads the booking first: if she cancels the day at 13:34:59.9 between the two reads, that one answer can say « confirmé » for a request just cancelled (Codex #4 S5, 2026-12-23; nothing wrong is stored, and the reload that follows shows « annulé »). Also (Codex #4 S7) make it call `private.drop_long_requests` instead of its own copy of that rule. Both are tested and agree today.
- **No table constraint is ever the expected refusal** (privacy audit): Postgres writes the whole refused row, a student's words included, into the error. Each function checks first (e.g. holds before closing a slot).
- **A day that is no longer a school day:** a request there can only be refused (`not_school_day`; a closure cancels its bookings itself, and `calendar_guard` refuses one that doesn't (8.2), so this is a further guard, Codex #4 S3).
- **Maintenance** doesn't stop her actions (only new bookings, 12).
- **Not yet:** the e-mails (M4, places marked in the code); busy times (M4b). (The rest of her actions: 8.2; `list_days_off`: 8.4.)
- **Tests:** `42_counselor` (each function called signed out, as a student, with no profile, with an unlinked address, and by an account just removed from the list; the table above; the exact fields each read returns), and races 20–32 in `41_booking_races`.

### 8.2 The rest of her actions (built 2026-12-23, night shift; Codex checkpoint #4 handled the same day, `docs/reviews/2026-12-23-counselor-day-and-settings.md`)

`supabase/migrations/20261223000000_counselor_day_and_settings.sql`: `add_in_person_booking`, `copy_previous_week`, `undo_copy`, `update_settings`, `cancel_day`, and `private.settle_day`. As designed in 7.3, 7.5, 8 and 9, with these choices:
- **`private.settle_day(day, closed_at, now)`** is the one place where a closed day is written down: recorded in `days_closed` with its list due 5 minutes after `closed_at` (a day already recorded keeps its times), requests accepted, longer times declined. It records only a day that has a list: a school day, or a day off that still holds an appointment. The demo's `closuresBeforeHourChange` records any date, weekends too: harmless there, since its lists follow the calendar. **Its caller** holds the settings lock and has checked that the day is past its cutoff: the function checks neither.
- **A day can't stop being a school day (a closure, a moved holiday, a shorter school year) while an appointment or a request is still to come on it** (`calendar_guard`, Codex #4 B3): `day_off_has_bookings`, checked at commit, so `private.close_days` (9) may add the day before or after it cancels the bookings. Without it, a request on a closed day would be accepted at the cutoff and the student would read « confirmé ».
- **`update_settings` looks at today, tomorrow and the day after**, the only days whose deadline can be behind us. A day the timed job missed earlier isn't its business: the job settles it. The new setting is written in one go; a value the table refuses comes back as `bad_request`. A retry of an old change does nothing (one id per change), so it can't undo her newer choice.
- **A 50-minute request of a day that closes** is accepted at 25 minutes, by `settle_day` itself. `cancel_day` cancels everything not started, so neither calls `drop_long_requests` (8.1 said the whole-day action would).
- **A meeting given in person doesn't change what a copy gives.** Recording a meeting opens the time, even one she had closed or protected. The slot keeps what it was (`slots.before_meeting`: closed, protected, or empty when she had opened it; not shown on her grid), so the next « Copier la semaine précédente » gives back what she had chosen: open times stay open, a protected time comes back protected, a closed one stays empty, even if the meeting was cancelled since. Protecting or closing the time herself forgets it. A meeting recorded in a week not prepared yet: when she then copies the week before into it, that time counts as what she had last week, and « Annuler » of that copy takes it back (`slots.before_meeting_batch`, Codex #4 B2). « Annuler les rendez-vous de la journée », and cancelling the meeting with « fermer le créneau », protect again a time she had protected (Codex #4 Q2; Nadim, 2026-12-23). One small gap left: « open » or « Ouvrir toute la journée » on a time already open changes nothing, so the next copy still leaves it empty, which she sees in the new week (one click opens it).
- **A copy into an empty week keeps the copied week's slot length**, not her setting: an exact copy, as in the demo (Codex #4 Q1; Nadim, 2026-12-23). **To do at M3:** say so next to « Durée d'un créneau », since a counselor who copies every week would otherwise never see her new length.
- **A copy locks the week it reads too** (Codex #4 S1), so it never mixes two versions of it.
- **`undo_copy` removes the copied times from today on that hold no appointment**, then empties `copy_batch` on those that stay, so « Annuler » sent twice, or later from an old tab, removes nothing more. A copied time she left open when cancelling its appointment is her own choice and stays (Codex #4 S4). **To do at M3:** offer « Annuler » after a copy that filled nothing too: it may still have changed what a time with a meeting counts as.
- **`add_in_person_booking` sent again** with the same id but another name, topic or time is `bad_request`, not a false success. The name is compared with the booking's own; it is never copied into the list of clicks.
- **To do at M3 (her screens):**
  - cancelling a meeting given in person: « fermer le créneau » chosen by default, since the time may have been closed before the meeting (8.1's `cancel_booking` leaves it open unless asked);
  - her settings: say, before she saves, that an earlier hour closes some days at once and accepts their waiting requests;
  - her screens need the recorded closed days (`days_closed`) to show the right deadline after a change of hour. No function sends them yet.
- **To do at M4 (e-mails and the timed job):**
  - `cancel_day` sends no e-mail yet, so **it must not be used with real students before M4**: they would come for nothing;
  - a request that `cancel_day` settles and cancels at the same moment gets one e-mail, « annulé », never a confirmation as well;
  - the year-end deletion keeps the clicks that can still matter (9; Codex #4 S3);
  - the timed job's first run must not send the list of a day long gone that is still waiting in `days_closed`.
- **If a holiday is moved back to a school day** (Codex #4 Q3; Nadim, 2026-12-23): the day simply follows the cutoff hour in force. No closure was recorded for it, and no list was sent. Tested in `44_closure`.
- **Tests:** `43_counselor_day_and_settings`, and races 33–48 in `41_booking_races`. The protections were removed in turn to see a test turn red (`docs/session-log.md`, 2026-12-23).

### 8.3 A sudden closure, and a holiday added after bookings (built 2026-12-23; Codex checkpoint #4 handled the same day, `docs/reviews/2026-12-23-closure-line.md`)

`supabase/migrations/20261223100000_closure.sql`. Her `cancel_day`, a closure and a new holiday share `private.settle_if_closed` and `private.clear_day` (settle, cancel, remove the open times), written once. As designed in 9, with these choices:
- **Who may run it:** the database's owner only (the SQL editor, a migration). It checks no account, so no browser or API role can run it (tested).
- **Look, then close** (Codex #4 B5, S3): `private.preview_closure(first day, days, label)` changes nothing and ends with the exact line to run, `private.close_days(first day, days, code, label)`. The code stands for what was looked at: today, the days, what happens to each, the name, the meetings given in person that would be cancelled, and how many closures were ever made. Anything else is refused (`preview_changed`), checked under the settings lock. Because of that last one, any closure voids every line given before it: a line never runs twice, even once its closure is called off (second pass, S1). An online appointment booked in between doesn't refuse it: its student gets the e-mail like the others (M4), and a busy hour would otherwise block the closure again and again.
- **Closures are numbered** (`private.closures`: number, day, chosen name; Codex #4 B2). A day can have several; `days_off` keeps one row per date. `private.reopen_closure(number)` calls one off: a day stays closed while another closure covers it, a holiday becomes a holiday again, a day gone by is left alone. Appointments don't come back.
- **A closure takes over a holiday on the same date** (security audit): otherwise, if the holiday moves later, the import would reopen a day the school is closed. The holiday's name is kept aside (`days_off.holiday`, kept up to date by the import). The name shown is worked out in one place, `private.closure_label`: the last one chosen, else the holiday's, else « Fermeture exceptionnelle » (Codex #4 S4). A name is chosen from a fixed list, `private.is_closure_name`: « Fermeture exceptionnelle », « Grève », « Intempéries » (Codex #4 Q3; Nadim, 2026-12-23).
- **Weekends are never closed,** even inside a break: they can't be school days (Codex #4 Q1).
- **The day is emptied first, then becomes a day off** (9 said the reverse): past its cutoff it is recorded in `days_closed` while it still is a school day, so her list is due whether or not the timed job had already seen the day.
- **`cancelled_by = 'school'`** (new value): the counselor didn't cancel, and the student's screen must not say she did (rule 7). **To do at M2 and M4:** its own sentence on the student's screen and in the e-mail.
- **She still reads the meetings in person the school cancelled** (`counselor_bookings`, status `cancelled`; Codex #4 B5): only she can tell those students. **To do at M3:** show them as cancelled.
- **The calendar import is one statement**, all or nothing, alone (settings lock). **It first settles the days already closed, under the old calendar** (`private.settle_before_import`; Codex #4 B1, B3): otherwise a day taken out of the year by mistake, then put back, could reopen after its cutoff, and a holiday of a year just loaded would get a list. **It reads the clock once,** after taking the locks of the days that may be closing, and uses that moment to the end: a cutoff can't pass between two of its steps (second pass, B1). New days off go through `private.add_holiday(day, label, year, moment)`; one already gone by is only written down.
- **An import never cancels a meeting given in person** (`holiday_has_meetings`; second pass, S2): nobody looked first, and that student has no address here. The day is closed by hand first, then the import goes through.
- **A school year is called by its two years** (`2026-2027`), which must follow each other, checked by the generator and by the table: students' classes and timetables refer to that name, so a renamed year would let everyone choose a class again (second pass, B2). The name is the year's fixed identity; bookings need no school-year column of their own.
- **What the import refuses:** new bells while times are open from today on (`bell_grid_has_slots`); a shorter school year with an appointment left on the days taken out (`day_off_has_bookings`: close those days first); a school year taken out while bookings, cancelled ones included, would be left outside every year: its own, or some left behind when its first or last day changed (`school_year_has_bookings`, Codex #4 B4, second pass B3: the year-end deletion would never find them).
- **Two calendar files waiting** (Codex #4 S2): the first runs even if the second corrects it. No migration can see the next one, so « Send to cio-dev » refuses to send two at once unless someone ticks the box, and always stops if it can't read the list (`scripts/waiting-calendar-files.mjs`, tested). **Production's own procedure (M5) needs the same check**, and must not print the import's notices (how many appointments each new holiday cancelled) in a public log.
- **After new bells, « Copier la semaine précédente »** leaves out the times that no longer exist, instead of failing (Codex #4 S8).
- **To do at M4 (e-mails):** « annulé » to each student, none for a meeting in person; one line to her, only if something was cancelled or her list has already gone; her list shows the appointments the closure cancelled. **Until then, neither the closure line nor a new holiday may meet real students' bookings: they would come for nothing.**
- **To do at M3, when her screens read the real data** (Codex #4 S9): `nextSummary` in `src/lib/rules.js` picks the next school day, then its recorded list. A day that became a holiday between its cutoff and its list would be skipped: pick the list from `days_closed` first, whatever the calendar says, with a test.
- **When a school year gets shorter,** the import removes her free times on the days taken out; if the days come back, she opens them again herself. Her protected time stays, a time protected before a cancelled meeting included (Codex #4 Q2; Nadim, 2026-12-23).
- **Tests:** `44_closure`, `10_reference_data_sync` (generated), `42_counselor`, races 49 and 50 in `41_booking_races`. On a database built for tests, `supabase/seed.sql` empties `days_closed`: the calendar's migration records the days closing on the day it runs (second pass, S4).

---

### 8.4 What the students' screens read, and their timetable (built 2026-12-24, night shift; Codex checkpoint #4 pending)

`supabase/migrations/20261224000000_student_reads.sql`: `my_bookings`, `list_bookable_slots`, `list_days_off`, `save_my_timetable`, `delete_my_timetable`. As designed in 6 and 13, with these choices:
- **`my_bookings()`** returns the active bookings, and those refused or cancelled from today on, so that the screen can say what became of them (`cancelled_by`: rule 7, 8.3). What it was about (topic, the student's words, the reason for a longer time) comes only until the end of the session, and never for a refused or cancelled one: no screen needs more, and a borrowed phone would show a year of topics (audit).
- **It reads the clock first, then the bookings** (so it is `volatile`). The other way round, a request she refuses just before the cutoff could still be read as waiting, then shown as accepted by a clock already past it (the same trap as Codex #4 S5, 8.1). `counselor_bookings` still has it: a glitch of one refresh, nothing wrong is stored; to fix when it is next replaced.
- **`list_bookable_slots()` takes no dates**, unlike the design's `(from, to)`: the screens load the whole window at once (13.3), so there is nothing to check or misuse. One answer, `{now, days, slots}`, from one snapshot of the database. `now` is the server's Beirut time, for the clock correction of 13.3.
  - **The day's reason is `private.booking_block`**, the one `book_slot` uses, so the two can't disagree (tested: every time listed on an open day, and no other, is accepted by `book_slot`). A holiday comes first and is called by its name, even past its cutoff.
  - **A `same_week` day still lists its free times.** They can't be booked before tomorrow (`book_slot` refuses), but « Réservable demain avant 13h35 » is only true if there is one, and `availability.js` works it out from them. The student sees them tomorrow morning anyway. **The store must never show them as « Disponible »**: it applies `dayBookingBlock` with the server's `now`, not the phone's clock (a phone 20 minutes late would offer them; code review).
  - **The student's own times** carry their booking's id, both halves of 50 minutes included, on whatever day, so the past days of the week look as in the demo. They come from the holds, never from `bookings.slot_id`: after a cancellation, someone else may have the slot.
- **`list_days_off(from, to)` answers on any week, for students too** (the design said "within the horizon"): `demo-final` shows a holiday's name on every week, and the calendar is public. Weekdays only, 401 days at most. Outside the listed years it gives the same words as `dayOffLabel` (`private.day_off_label`, its twin), so the screens need no calendar of their own to name a day.
- **`save_my_timetable`** uses the class's school year (`private.class_year`): from 14 days before the first day, next year's; earlier in the summer `no_school_year`, or students would save last year's timetable under the new year. **`delete_my_timetable`** is never refused to a signed-in account: removing one's own data always works.
- **Not built: which weeks are Q1 and which are Q2.** Missing: the date of one Q1 week of 2026-2027 (Nadim), and whether the alternation runs through holidays and breaks (the school). If it doesn't, one date isn't enough and the year must list its weeks, so nothing is stored before the answer. « Compatible » waits for it; saving a timetable doesn't.
- **To do at M2 (the store):**
  - `true` / `false` / `null` in the saved grid are the demo's `busy` / `free` / `unsure`: convert both ways, with a test;
  - use a saved timetable only for slots inside its own `school_year`;
  - **50 minutes** (code review): no reshaping alone makes the demo's helpers right. `activeBookingForSlot` must go by the slot's `booking_id` (else the student's own second half reads « Disponible »), and `upcomingBookingFor` by the booking's own date and times (else the card says 10:05–10:30 instead of 10:55);
  - a day whose reason is `closed` goes into `closedDays`: otherwise, after she moves her hour later, the phone offers a free cancellation and the server answers `reason_required`. And `isSchoolDay` / `dayOffLabel` on the student's screens must follow `list_days_off`, or « Grève » won't show;
  - « Vous avez déjà un rendez-vous » stops at the booking's `end_time`, as in `book_slot` (Q10), not at midnight;
  - load `my_bookings` and `list_bookable_slots` together; a time marked with a booking that isn't in `my_bookings` (cancelled in between) is shown as unavailable until the next refresh.
- **Tests:** `45_student_reads`, race 51 in `41_booking_races`, the inventory in `21_access_rules`. The protections were removed in turn to see a test turn red (`docs/session-log.md`, 2026-12-24).

---

## 9. Timed work: one "tick" every minute

**Why one tick instead of jobs at fixed hours:** the cutoff hour is a setting (12:00–20:00, plus 13:35); Beirut changes its UTC offset twice a year; and if a run is missed (database asleep, an error), the next run must catch up. So a scheduled job (`pg_cron`) runs `private.tick()` every minute. It asks "what is due now, in Beirut time, and not done yet?" Every step is **idempotent**: running it twice does nothing more.

Steps. Each day's work is **one transaction**, so a later step never runs for a day whose earlier step failed:
1. **Close the day, settle, list (per day D, in one transaction).** **Settlement is one shared, repeatable procedure, `private.settle_day(D, closed_at, now)`** (Codex 2026-12-18, B6; built, 8.2: the caller takes the settings lock and checks that D is past its cutoff first), used here, by `update_settings` when it records closed days (7.3), and by `cancel_day` / `private.close_days`. It takes the day lock, then: records D in `days_closed` if it isn't there (with the list time due under the hour in force when D closed; an existing row is never changed); confirms D's pending bookings (`auto_accepted`) and queues **one** confirmation each (the status change is the guard: a second run finds nothing pending); and sets **every** `requested` longer time on D to `dropped`, **including on bookings already confirmed** (approval mode off), with no e-mail (the student keeps their 25-min confirmation). The tick runs it for every locked day from today on that still has a pending booking or a requested time, **whether or not D is already in `days_closed`**. In detail, when D's cutoff has passed:
   - record D in `days_closed` (if not there yet), so it stays closed even if she later moves the cutoff;
   - accept D's pending requests at the normal length (`confirmed`, `auto_accepted = true`; a `requested` longer time → `dropped`) and queue the normal confirmation e-mail (2026-12-18; replaces the automatic decline and its « n'a pas pu être validée à temps » e-mail).

   When D's list time (recorded in `days_closed`: the closing moment + 5 min) has passed and D isn't in `lists_sent`:
   - queue the « Liste définitive » for D and mark it as queued. (`lists_sent` means "queued once"; whether it actually left is the outbox's job, see 10.)

   Closing runs for every D **from today on that is a school day or has active bookings**. **The list follows `days_closed`, not the calendar** (Codex 2026-12-08): every day in `days_closed` whose list time has passed and that isn't in `lists_sent` gets its list, at the recorded time, even if D has become a holiday or lost all its bookings since. Example: Monday closes Saturday at 13:35, the school announces a closure at 13:38 and `private.close_days` cancels Monday's bookings: at 13:40 her list still goes out and shows them as cancelled by the closure. If the list had already gone, it isn't sent again; the closure notice tells her. A late run (after a pause) still handles days to come, never past days, **except** one thing: pending requests on any past locked day are settled as `confirmed` (`auto_accepted`) too, **without** an e-mail (it would arrive after the day), so nothing stays "pending" forever (Codex #1). A day with nothing in it still gets its list, with a short, kind « aucun rendez-vous » wording (decided 2026-12-03; the exact French text is shown to Nadim at M4).
2. **Reminders:** from 07:00 Beirut, today's confirmed **online** bookings whose session hasn't started and that got no reminder yet → outbox row + `reminder_sent_at` (in-person meetings have no address: no reminder). One booking, so one reminder even at 50 min; it **states the length** (« … de 50 minutes », Nadim 2026-12-18).
3. **Year-end deletion:** see the paragraph below.
4. **Send:** if any outbox row is due → call the Edge Function `send-emails` (through `pg_net`, with a shared secret kept in Vault). Her e-mails (lists, late cancellations) go first. There are per-recipient daily caps. A volume much higher than usual alerts the maintainers.
5. **Housekeeping:** record `job_state` (last run, last success) for monitoring (section 12), and delete old rows of the scheduler's own run log (about 525,000 rows a year otherwise).
6. **Calendar (M4b only):** call the Edge Function `calendar-sync`, the same way as step 4. It (a) writes the booking events waiting in the outbox (create, delete; section 11), (b) refreshes her busy times, and (c) when `private.calendar_cleanup` has rows, deletes those events. Edge Functions only run when something calls them, and the tick is the only caller, so this step is what makes the every-minute sync happen (Khaled's review item 5). **Only one sync at a time** (Codex 2026-12-08): a run takes a lease in `job_state` and a second one skips; each busy-time result carries the moment its question was sent, and an older result never replaces a newer one, so a slow 10:00 answer can't reopen a slot the 10:01 answer closed. Both calendars' busy times are replaced together in one transaction, only when both answered (otherwise the last good ones stay and the 30-minute alert of Q13 applies), and "last success" moves only when that transaction commits. Not built before M4b.

**Closures and holidays added after bookings (Q12, and sudden closures: Nadim, 2026-12-08, Khaled's review item 2; made safe by Codex, 2026-12-08).** `private.close_days` (a closure) and `private.add_holiday` (the generated migration) each run the same steps as her `cancel_day` (section 8: exclusive settings lock, settle expired requests, cancel the bookings whose session hasn't started with a kind e-mail each and their queued reminders removed, remove free slots), then add the day to `private.days_off` with its label and source (`closure` or `calendar`). **Built: 8.3** (this section first called both `private.cancel_day`).
- **Run twice, it does nothing the second time:** one row per date in `days_off`; if the day is already there, there's nothing left to cancel and nothing is sent.
- **One line to her only if it changed something** (bookings cancelled, or a list she already got is now out of date). A holiday added by a calendar update on a day with no bookings sends her nothing.
- **For a sudden closure** (security, a strike), announced the evening before: **one runbook SQL line**, no code change, no migration, no publish. Anyone with the runbook and dashboard access (IT, after June 2027) can run it.
- **For a calendar change** (a lunar holiday moves): the generated migration from `schoolCalendar.js` calls the same function for each new day off, so bookings already on it are cancelled the same way. The generator never removes `closure` rows.
- **Both screens learn about days off from the server, not from `schoolCalendar.js`** (Codex 2026-12-08): `list_days_off(from, to)` gives each day off with its label, and the student's and the counselor's week views use it to show the day's name (« Fermeture exceptionnelle », or the holiday's name) instead of slots. Otherwise her grid would offer to open a closed day that the server then refuses. The look doesn't change: today the same views get holidays from the bundled file.

**Year-end deletion.** When today is more than 7 days after the `last_day` of the school year that just ended, and there is no `year_end_runs` row for that year **with that `last_day`** (Codex #4, second pass, B4, 2026-12-23: a year shortened by mistake, wiped, then put back must be wiped again at its real end), **or anything it should have deleted is there again** (security audit: a year shortened, wiped, put back, then shortened to the same day once more). To test with this job, both with a meeting recorded in between:
- first, copy the ids of the calendar events the app wrote for those bookings into `private.calendar_cleanup` (ids only, M4b). Otherwise deleting the bookings would lose the only way to find those events, and a Google outage that day would leave students' names in her calendar for good (Codex #1);
- then delete, in one transaction, **everything dated before the first day of the next listed school year** (none listed yet: everything, whatever its date, since no booking can be made for a year that isn't listed), not only up to that `last_day`: a year made shorter leaves cancelled bookings, names included, after its new end (Codex #4 B4, 2026-12-23; to test with this job: a meeting in person cancelled on a day then taken out of the year, with and without a next year listed, and a year replaced by the next one). **From then on, the calendar import refuses to drop a year that has no `year_end_runs` row for its `last_day`** (security audit, 2026-12-23): `school_year_has_bookings` only sees bookings, not what else that year left. The closures go with them, in both places their name is kept: `private.closures` and the `closure` rows of `private.days_off`. That is: bookings, slots, closed-day and list markers, outbox rows, busy times; and her clicks (`private.grid_requests`) **only once they can't matter any more** (Codex #4 S3, 2026-12-23): made more than 30 days ago, **and** about a day (for a copy, a week) that ended on or before `last_day`, or about no day (her settings). A click made in June about a September day stays until the next run: deleted earlier, the same click sent again would cancel September's new bookings, or meet a raw « duplicate » error. No name in it. (Tested with this job: a June cancellation, copy and meeting for September, each sent again after the run);
- delete the **student accounts** (the rows in Supabase's `auth.users`, which removes profiles, identities and sessions), keeping the counselor's (choice 17). This also meets Nadim's requirement (2026-12-03) that class and level be right each year: in September every student signs in again, and their class is read fresh from the source (Q1). **Only accounts not used since that `last_day`.** "Used" means a class or a timetable of the new year (`class_year`, `timetables.school_year`: a timetable saved again keeps one row, with no creation date; audit, 2026-12-24), or a booking created after `last_day` (Khaled's review and Codex, 2026-12-08), not Supabase's `last_sign_in_at`, which doesn't move when a session refreshes itself (and sessions never end by default, 4.1.5). Each account is checked **while its profile row is locked**, with `last_day` and "after" in Beirut time, so a September booking can't land between the check and the delete. If the run is late and a student has already signed in for the new year, deleting their account would also delete their new booking (the delete cascades), so it is kept: data from the new year stays; a class from the ended year is cleared to be read again (a class already set for the new year is kept); any timetable from the ended year is deleted. **Booking needs a class for the current school year** (`class_year`), else `class_unknown`;
- record the run.

The calendar clean-up then runs on its own, with retries, until Google confirms each event is gone; an event already deleted (by her or earlier) counts as done. Only ids the app wrote are ever deleted.

**Safety nets for the deletion:**
- **it waits 7 days after `last_day`** (Nadim, 2026-12-23): a calendar that ends the year too early by mistake would otherwise erase every student account and booking the next day, for good. To test with this job: nothing on day 7, everything on day 8, nothing if the calendar is corrected in between;
- an **age cap** that doesn't depend on the calendar: nothing is kept more than 13 months (her clicks too, counted from `created_at`, whatever day they are about: this cap always wins over the rule above; tested with the job), so data still goes if nobody adds next year's calendar (and with no calendar listed, no new booking can be made either, 7.2);
- an alert to the maintainers if, by 1 June, no next school year is listed (without it, no booking is possible in September);
- **real data only on a plan that never pauses** (section 12): on the Free plan, the database could be asleep on 1 July and nothing would run.

Supabase's daily backups still hold deleted rows for a few days (7 on Pro); the privacy note in section 15 says so.

Booking confirmations, cancellations, moves and late-cancellation notices are put in the outbox **by the action itself**, in the same transaction, so they can't be lost. They leave at the next tick (within about a minute). The screen confirms the action immediately, as in the demo.

Her « Liste définitive » card in the app is computed live from `bookings` (as `cutoffSummary` does today). Nothing is copied.

---

## 10. E-mails

| To | Message (texts already written in `src/lib/messages.js`) | When | In the pilot? (Nadim, 2026-12-08) |
|---|---|---|---|
| Student | booking confirmed | at once | **yes** |
| Student | cancelled by her (one booking, or her whole day with `cancel_day`), or by a closure (plus one line to her, Q12) | at once | **yes** |
| Counselor | late cancellation, with the reason | at once | **yes** |
| Student | request sent; request accepted (by her, or automatically at the cutoff: the normal confirmation), or refused. Each states the length (25 or 50 min) | at once / at the cutoff | **yes**, with approval mode (Nadim, 2026-12-08; automatic acceptance 2026-12-18) |
| Counselor | requests waiting for her answer, longer-time requests included (at most one a day, only when some wait; **no other e-mail for longer appointments**, the counselor 2026-12-18) | once a day, time set at M4 | **yes** (Nadim, 2026-12-08) |
| Student | « Votre rendez-vous passe à 50 minutes »: a booking already confirmed at 25 min is granted 50 (approval mode off) | at once | **yes** (Nadim, 2026-12-18) |
| Student | moved by her | at once | no: moving is not in the pilot |
| Student | reminder (states the length) | 07:00 on the day | if ready |
| Counselor | « Liste définitive » for day D (with each booking's length; automatic acceptances marked) | D − 2 at cutoff + 5 min (13:40 by default) | **yes** (Nadim, 2026-12-08, rule 4) |

Her e-mails go to **one** address, `counselor_notify_email` (4.3), not to every counselor account.

**To settle before M4: an address IT takes back and gives to someone else** (Codex #3 S5). The app writes to the address stored at the first sign-in. While IT keeps the old one as an alias, a renamed student still gets their e-mails; if IT gives it to another person, that person would. Ask IT to tell us before reusing an address (the runbook then uses `follow_rename`), and decide at M4 whether an address that differs from the one Google last gave is still written to.

**In-person meetings** (« Ajouter un rendez-vous », section 8) send nothing to anyone: no address is known, and she made them herself. They do appear in her « Liste définitive » e-mail (time, the typed name or « Rendez-vous en personne », topic if any, marked « en personne »). The worker never queues a student e-mail for a booking without a `student_id` (tested).

- **Flow:** outbox row (kind + booking id or date) → `send-emails` claims due rows through its direct database connection (section 6, server-only work) → loads the booking and the student → writes the text **with `messages.js` itself** (the same file the demo uses, shared with the Edge Function; how to share it with Deno is to check at M4; fallback: a copy kept identical by a CI check) → sends through the provider's HTTPS API → marks the row `sent`, and a later tick deletes sent rows.
- **Times come from the booking's own copy,** never from the slot: after a late cancellation her slot is gone (Codex #1). Tested with the real message after the slot is deleted.
- **Exactly once is impossible; we choose "at least once" (Codex #1).** If the e-mail service accepts a message and the worker dies before writing `sent`, nobody can know whether it left. The rule:
  - two workers never take the same row: each **claims** rows for a few minutes (`for update skip locked`, then state `claimed` until a set time);
  - a claim that runs out (the worker died) goes back to the queue;
  - so in that rare case an e-mail can arrive **twice**, never zero times. For her « Liste définitive » and late cancellations a duplicate is harmless and a missing one is not (choice 20);
  - each row has a fixed delivery id. If the chosen service accepts one to spot repeats, it is used (to check at M4).
  - Tested: a crash right after the service accepts, and two workers at once.
- **Failures:** `attempts + 1` and a later retry. After 5 failures the row is `failed`, and maintainers are alerted. Stored error text never contains a name or an address.
- **Safe text:** e-mails are plain text. If HTML is added later (brand), names and « Autre » words are escaped (« Autre » could hold a link of 24 characters). Subject lines are encoded properly, and calendar events get the same care.
- **Out of date:** if a booking changed before its message left (e.g. a confirmation for a booking cancelled within the minute), the message is dropped. Two layers (Codex 2026-12-08): a cancellation (one booking, a whole day, or a closure) deletes that booking's **queued** reminder in its own transaction; and the worker reads the booking again **just before** handing each message to the e-mail service, and drops it if it no longer applies. If the service had already accepted the reminder, the « annulé » e-mail follows within a minute and says clearly the session won't take place. Tested: a reminder queued, claimed, and already sent when the 07:00 closure comes in.
- **No copy kept by the app** (`docs/v1-scope.md`, Messages). What the provider keeps in its own logs is part of choosing it.
- **Personal, not generic (Nadim, 2026-12-04):** every student e-mail greets the student by name and says what the booking is about (the topic, or their « Autre » words) and when. The texts in `messages.js` already do this for the confirmation and the reminder; at M4 the refused, cancelled and moved e-mails get the topic too.
- **Sender:** a CPF-owned address, signed « La conseillère d'orientation » (decided). Where replies go is a wording question for M4.
- **Which service is OPEN** (`docs/v1-scope.md`; rule 5 says ask Nadim). Options:
  1. **Gmail API from a CPF mailbox** (e.g. a dedicated « rendez-vous » address), using the same CPF Google Cloud project. No extra cost (the school already has Google Workspace). Every recipient is a CPF inbox, so delivery is internal and won't land in spam. No new company gets students' addresses. Needs IT: the mailbox, the Internal app, and a one-time consent for that mailbox, with the `gmail.send` permission only (never domain-wide delegation). Daily sending limits: to check, far above our needs. **Catch:** that mailbox's Sent folder keeps a copy of every e-mail, which contradicts "no copy kept", so ask IT for an automatic deletion rule on it.
  2. **A transactional e-mail service** (free tier), with DNS records on the CPF domain set by IT. A new company holds students' names and addresses (privacy review, data location), with free-tier daily caps.
  3. **SMTP from the Edge Function:** not planned. Supabase doesn't document which outgoing mail ports are open; HTTPS APIs are the safe path.
- **Volume:** about 300 students; even a busy day is under 100 e-mails.

---

## 11. Google Calendar (M4b, only once IT marks the app « Interne »)

- **Connecting, once:** she clicks « Connecter mon agenda Google » in Réglages (a new control: Nadim approves where it goes), then agrees on Google's page. The Edge Function `calendar-connect` exchanges the code. The long-lived token is kept encrypted in Supabase Vault and never goes back to the browser.
  - `calendar-connect` checks that the caller is the counselor and uses a signed `state` value.
  - It also checks that the Google account just connected is one of the counselor addresses. Otherwise a student could connect their own calendar and receive every booking.
- **Read (close her busy times), from both her calendars (Nadim, 2026-12-04):** her **work** calendar and her **personal** calendar. Every minute (was 10: Nadim wants it close to immediate), `calendar-sync` asks Google for **busy periods only** (free/busy, from today to the horizon + 1 week) and replaces `private.busy_blocks` (start and end, no titles, no attendees). The app never sees what is in her calendars, only "busy" or "free".
  - If the personal calendar is inside her CPF account, one free/busy question covers both. If it lives in a separate (e.g. Gmail) account, the Internal app can't connect it; instead she shares that calendar's **free/busy only** with her CPF account once (a Google Calendar setting), and the same question includes it. To find out before M4b. Open slots that overlap a busy period are not bookable. It can only close time, never open it (decided). How her grid shows such a slot is a screen change for Nadim to approve.
- **Write:** booking confirmed → an event is created; moved, **or granted 50 minutes** (Codex S2: same event id, new end) → updated; cancelled or refused → deleted. These go through the outbox. One booking = one event, whatever its length. `accept_long` checks the next slot against `busy_blocks` too.
  - **Event ids are chosen by us,** derived from the booking id (Google accepts ids made of 0–9 and a–v, which a booking id written in hex already is). A retry after a crash then finds the event already there (Google answers "duplicate") instead of creating a second one. Google warns it can't always spot a duplicate at once, so the worker checks for the event by id before creating it after an interrupted try.
- **Bookings go into her work calendar (Nadim, 2026-12-04; replaces the « Rendez-vous CIO » proposal).** What this means:
  - **Her work calendar will show each booking as busy,** so free/busy also returns the app's own events. That is harmless: a booked slot is already not bookable. Nothing is ignored on purpose, so a real meeting is never hidden. Small effect: after a student cancels before the cutoff, the slot may stay closed for about a minute until the event is deleted and the next sync runs.
  - **Privacy:** events carry the student's name, and her work calendar may be shared with colleagues. Each event is created as **private** (Google's « Privé » visibility), so anyone she shares with sees only « Occupé », never the name. IT checks this with an ordinary school account before the pilot.
  - **The app only ever changes events it created** (it knows them by the id it chose, below). It never edits or deletes her own events.
- **Scopes:** the smallest that allow this: "your availability" (`calendar.freebusy`) to read, and a scope that lets the app create events in her work calendar (likely `calendar.events.owned`; to check at M4b). Writing into her main calendar needs a **broader permission** than the separate-calendar plan did: Google will say the app can change events in her calendar. The code still only touches events it created (tested).
- **If access breaks** (revoked, expired): booking keeps working, slots just stop being closed by her calendar; Réglages shows a short note, booking stays open, and the maintainers are alerted after 30 minutes without a successful sync, through the alarm (section 12) (Q13, decided).
- **The event shows the student's name** (decided 2026-12-03). For an in-person meeting, the name she typed, or « Rendez-vous en personne ».
  - Those events sit in her calendar, outside the app, so they would outlive the year-end deletion promised in rule 2.
  - **[PROPOSAL]** the year-end job also deletes the events the app wrote, through `private.calendar_cleanup` so the ids survive the deletion (section 9). It never touches her own events.

---

## 12. Environments, secrets, deploys

| Environment | Database | Website | Data | For |
|---|---|---|---|---|
| Local (a PC) | the development project (Docker on Nadim's Surface ARM: to check) | Vite dev server | fake | building screens |
| CI (GitHub Actions) | a throw-away Supabase stack started inside the runner, built from the migrations | — | fake seed | every push: migrations apply, database tests, shared examples, race test |
| Development (cloud) | Supabase Free project | Vercel pull-request previews (decided 2026-12-03) | fake | trying features; what Nadim and Khaled click |
| Production | Supabase project in the region the school approves (**blocked**) | Netlify site on the CPF subdomain | real | pilot and launch |

- **Migrations** live in `supabase/migrations/` and go through the Supabase CLI. CI builds a fresh database from them on every push. They are applied to development or production with `supabase db push --remote` only on Nadim's order (CLAUDE.md), never by hand in a dashboard. Auth settings live in `supabase/config.jsonc`.

**Where each secret lives:**

| Value | Lives in | Reaches the browser? |
|---|---|---|
| Supabase URL + publishable key | Netlify environment (`VITE_…`) | yes: public by design, safe because of row-level security |
| Supabase secret/service key | Supabase (Edge Functions) only | never |
| E-mail service credentials | Edge Function secrets | never |
| Google OAuth client secret | Supabase Auth settings + Edge secret | never |
| Her calendar token (M4b) | Vault | never |
| Tick → `send-emails` shared secret | Vault + Edge secret | never |
| Counselor accounts | `private.counselors` (runbook SQL) | no |
| Allowed domain, maintainers, sender | `private.config` (runbook SQL) | no |
| Monitoring ping address | Vault (runbook) | no |

Nothing secret in the repo. `.env.example` lists names only.

**Netlify Free** (docs checked 2026-12-03): 300 credits a month, hard limit; **a production deploy costs 15 credits**; deploy previews and branch deploys cost 0; bandwidth costs 20 credits per GB. When the credits run out, every site of the team shows « Site not available » until the next month. **Decided (Nadim, 2026-12-03):** the live app on Netlify is published **only on purpose**, when a new version is really needed, never automatically on a merge. All testing goes on Vercel pull-request previews.
- Vercel already builds a preview for every pushed branch, and never deploys `main`, so the demo URL stays frozen.
- Previews point to the development database: its address goes in Vercel's "Preview" settings only, and the development project accepts sign-ins coming back to Vercel preview addresses.
- Production on Netlify accepts only its exact address.

**Credits:** besides publishing, Netlify also counts the site's downloads (bandwidth) and requests. Normal traffic is small: about 300 students × a few visits × ~0.3 MB is under 1 GB a month, so under 20 credits.
- **Abuse risk:** about 15 GB of downloads uses up the month's credits. That is roughly 50,000 page loads, which a short script can do, and it would show « Site not available » for the rest of the month.
- **Mitigations:**
  - a Netlify team holding only this site;
  - usage alerts;
  - check whether the Free plan offers any rate limiting.
- **Decided (2026-12-03):** stay on Netlify; publishing only on purpose keeps most of the 300 credits as a buffer. The light load check of M5 measures one real page load, to confirm the numbers.

**Supabase Free** (docs checked 2026-12-03): a project with too little activity over 7 days is **paused**. Someone has to resume it by hand, within 90 days. Paid projects are never paused. A paused production database means no ticks (no lists, no reminders, no year-end deletion) and a dead app until someone notices. That breaks rule 5, and it can stop the year-end deletion (section 9) → choice 17.12: **real student data only on a plan that never pauses.** Free plan limit of 2 projects per organization: to check.

**Region:** production is created only after the data-location answer (rule 2), on Nadim's order. Supabase offers several EU regions (list to check then). If the rule turns out to mean "in Lebanon", Supabase's cloud is out, and the fallback "Supabase on CPF servers" means real upkeep (risk 1).

**Backups:** Supabase Pro's daily backups (requested from the school), restored once as a test before the pilot (`/ship-check`).

**Monitoring (M5; approach approved by Nadim, 2026-12-05): a "dead man's switch".** Like a night watchman who must ring in every few minutes: if the rings stop, the alarm goes off.
- Each tick (section 9) pings an outside monitoring service over HTTPS, at most every few minutes, but **only when everything is healthy**. If the pings stop, the service e-mails the maintainers by itself. That is the **one alarm channel**: it doesn't rely on our own e-mails, which may be what broke. "Healthy" means none of these:
  - a tick step failed;
  - an outbox row is `failed` (5 failed tries, section 10);
  - e-mail volume much higher than usual (section 9);
  - by 1 June, no next school year listed (section 9);
  - her calendar connected but not synced for 30 minutes (M4b, section 11).
  - A database paused or down, or a tick that stops running, stops the pings by itself.
  - Wherever this document says "the maintainers are alerted", it means this alarm.
- The ping carries **no data at all**: just a secret address per environment, kept in Vault. No name, id or count.
- Which service: chosen at M5 (a free tier, on a CPF-owned account, no bank card; it's a new service, so Nadim confirms the exact one then). The development project gets its own check, or none.
- **Not** a GitHub scheduled workflow (the earlier idea): GitHub switches those off in a public repo after 60 days without activity, and they can run late.
- Who receives the alerts after June 2027 is part of the handover (M8).

**When something breaks (M5; approved by Nadim, 2026-12-05).** The app never blocks walk-ins (`v1-scope.md`), so the worst case is "back to the old way", not chaos.
- **A maintenance switch:** one flag in the database (`private.config`, changed by a runbook SQL line, no redeploy, so no Netlify credits) makes the app show a calm French message instead of the booking screens, e.g. that bookings are paused and students can go to the office. Exact wording and look: Nadim approves at M5.
  - **The server enforces it too (rule 9):** while it is on, `book_slot` and `move_booking` refuse with a new error code `maintenance`, so an open tab or a hand-made request can't book. Cancelling stays possible (rule 4), and the tick keeps sending lists and e-mails.
  - The screens read it through one small function, `public.app_status()`, callable even before sign-in. It returns only this on/off value.
  - Students' existing bookings stay valid.
- **A one-page outage plan** in `docs/runbook.md`: who gets the alarm, how to check what broke, how to switch maintenance on and off, how to tell the counselor (one short message, no work for her), how to clear a `failed` outbox row once its cause is fixed (retry it or drop it, so the alarm stops), and how to come back.

---

## 13. Replacing the demo store without changing the screens

Today `App.jsx` calls `useDemoStore()` → `[state, actions]`. The screens read `state` and call `actions`. The pure helpers sit in `useDemoStore.js`, the rules in `src/lib/`.

1. **Move the pure helpers** (`activeBookingForSlot`, `slotsInCell`, `upcomingBookingFor`, `upcomingAppointments`, `cutoffSummary`, `copiableSlots`, `dayHasEmptyCell`, `dayHasFreeOpenSlot`) into `src/state/selectors.js`. The demo store re-exports them, so its tests keep passing. Two real changes:
   - students are read from `state.students` instead of `mockData`, so `studentById(id)` becomes `studentById(state, id)` (4 screen files call it);
   - the lists (`cutoffSummary`, `upcomingAppointments`) use the booking's own time copy instead of looking up its slot. Otherwise an auto-accepted booking whose slot she later closes drops out of the list.

   `availability.js` imports these helpers from the new file.
2. **Add `src/lib/api.js`:** the only file that talks to Supabase (sign-in and sign-out, loading, the action calls, error code → French sentence).
3. **Add `src/state/useLiveStore.js`,** returning the same `[state, actions]` shape:
   - for a student: `{ me, settings, slots (bookable + their own), bookings (their own), students: [me], timetable (their own row in `timetables`), status }`;
   - for the counselor: `{ me, settings, slots, bookings, students (those who booked), notifications (derived late cancellations), status }`;
   - **what is loaded is a window, not the week on screen,** because several helpers look beyond it:
     - `nextAvailableSlot` (« Prochain créneau ») for students;
     - `copiableSlots` (last week), `upcomingAppointments`, the requests list, the move targets and `cutoffSummary` (on a Saturday, Monday is next week) for her.

     So a student gets tomorrow → the horizon, plus their own booking; changing week needs no reload. She gets (week on screen − 7 days) → that week's end, plus everything from today on;
   - actions keep their names but return a Promise; after success the window reloads; on error they throw the French sentence;
   - refresh on load, when she moves to another week, when the tab comes back into focus, after each action, and every 60 s while visible (no live push);
   - "now" is the Beirut clock corrected by the server's clock (read once at load), so lock icons agree with the referee even if a phone's clock is wrong.
   - **the store reshapes what the server returns** into the demo's shape before any screen sees it. Example: `availability.js` only shows a slot whose `kind` is `'open'`, and `list_bookable_slots` doesn't send `kind` (Codex #1), so the store adds it. The day note under each day (« Fermé », none available) uses the server's per-day reason (section 6), because the screen can't know about the same-week rule or a day kept closed after she moved the hour.

   With that, `src/components/student/availability.js` works unchanged. Tested with real server answers through the day dots, « Prochain créneau » and the cancellation prompt.
4. **`App.jsx`:** the role comes from the signed-in account.
   - **Going (decided in `v1-scope.md`):** the Élève/Conseillère switch, the demo date, the level selector, and « Vos messages » (with the « Démo » sheet and badge that hold them).
   - **Going too (decided 2026-12-03):** the message previews: « Aperçu du rappel » on both sides, and « Voir le message » after her actions. The e-mails are sent automatically.
   - **Staying (decided earlier):** her « Liste définitive » card and « Vos notifications » (late cancellations), computed from the bookings.
   - **New** (same design, Nadim approves): sign-in screen, loading state, error state, sign-out.
5. **Screens:** actions are now asynchronous, so buttons show a busy state and can't be tapped twice; errors use the existing toasts. Layout, colours and motion don't change. `qa-tester` compares with `demo-final` at 375, 390 and 1280 px.
6. **Timetable import:** the screen is unchanged. After the PDF is read in the browser, only the class / no class grid is saved to the student's account with `save_my_timetable` (choice 9, changed by Nadim 2026-12-04). It follows the account: imported on a laptop, it is there on the phone. « Supprimer » calls `delete_my_timetable`. The PDF never leaves the device. Only the student can read the row (not the counselor); it is deleted with the account at year end.
7. **The demo store and `mockData.js`** stay until M3 (unit tests, and working on screens without a database via `VITE_DATA=demo`), then go (choice 17.10). The deployed demo is untouched: tag + frozen URL.

---

## 14. How it will be tested

- **Unit tests** (`npm test`), as today, for `src/lib/`.
- **Shared rule examples:** `test/rule-cases.json` (new). Each case is a moment, a day, the settings, a level → the expected answer (`closed`, `same-week`, `too-far`, `terminale-only`, `ok`). `rules.test.js` runs them, and a generated SQL test runs them against the database. CI fails if the generated file is out of date. Cases include:
- the `v1-scope.md` table;
- 13:34 / 13:35 / 13:36 (default hour, 2026-12-18), 14:59 / 15:00 / 15:01 with the hour set to 15:00, and midnight;
- both summer-time switches;
- holidays, the end of the Toussaint break, and the turn of the school year;
- a cutoff moved after a day has closed (in the shared examples since Codex #4: later and earlier, with `closed`);
- « Autre » text with an emoji or a non-breaking space (JS and Postgres count and trim these differently). **Built** (2026-12-21, Codex #4 S7): `test/text-cases.json`, run on `src/lib/text.js` and, generated, on `private.trim_text` / `private.is_clean_text` (`33_text_cases`).
- **Reference data in sync:** calendar, topics and bell grid are generated from the JS files into a migration; a database test checks they match. Because two lists generated from the same file can share the same mistake, separate hand-written SQL tests check the grid too: 11:55 and anything crossing a bell or lunch is refused, for all five slot lengths.
- **Tests added after Codex #4 (2026-12-20)**, each written when its function is built: `book_slot` re-checks every time rule after its locks, so a booking dialog opened before the cutoff (or before the same-week hour) and confirmed after it gets `day_closed` / `same_week_closed`, and the screen shows success only once the server accepts (S7); shared cancellation examples (free / late / none) run on JS and `cancel_my_booking`, including a day recorded as closed whose hour moved later; the list time computed in SQL: cutoff + 5 min, a changed hour (later and earlier, Q1), weekend deliveries (Monday's on Saturday), and a school closure between the cutoff and the list (S6).
- **Tests added after Codex #1** (each written when its function is built): A cancels B's booking; a booking or cancellation that waits on a lock across the deadline; the cutoff hour changed with a late tick, both orders; the last school day of a year, the next weekday, and a summer with and without next year's calendar; a lost reply followed by a retry, for booking, her grid and the copy; a move to yesterday, into a busy time, and at the same time as a student booking; a worker crash right after the e-mail service accepts, and two workers at once; the year-end run with Google down, and run late after a student has booked for September; the tick stopped while a request is pending, then a new booking.
- **Tests added after Khaled's review (2026-12-08)**, from the real-life scenarios in `docs/reviews/2026-12-08-architecture-khaled.md` (part 4), each written when its function is built:
  - R8: two counselor accounts act on the same booking at the same moment (one cancels, the other cancels too or, later, moves it) → one action wins, the other sees the new state, at most one e-mail per real change;
  - R9 (with approval mode): she refuses a request at the cutoff second while the tick accepts it → one result, consistent with the cutoff, one e-mail;
  - R10: a student cancels while she cancels the same booking → one cancellation, one e-mail;
  - R11: « Copier la semaine précédente » twice quickly, or from two counselor accounts, while a student books a copied slot → copied once; the booking survives an « Annuler » of the copy;
  - R12: she changes the slot length while a student books in that week → the week keeps its length, the booking stays valid;
  - `cancel_day` while a student books or cancels on that day; `private.close_days` run twice for the same closure (one e-mail per student); a closure day shows its label in `list_bookable_slots`;
  - the counselor's first sign-in with her address already stored → counselor screen, no profile class; an address differing only by case → linked; a different address → a normal student;
  - `my_bookings()` / `counselor_bookings()` with the tick stopped → a pending request past its cutoff reads as confirmed (`auto_accepted`, longer time `dropped`); student A gets none of B's rows;
  - approval mode switched off with requests waiting → they stay pending, she can still answer them, the cutoff accepts the rest.
- **Tests added after Codex's review of the 2026-12-08 decisions** (`docs/reviews/2026-12-08-architecture-decisions.md`):
  - `cancel_day` and a student booking an empty slot of that day, both commit orders → the booking never survives on a day she cancelled, or is refused;
  - `cancel_day` retried after the day was reopened and booked again → the new bookings stay; `private.close_days` twice → one e-mail per student, one line to her;
  - a closure before the cutoff, in the 5 minutes before the list, and after the list went out → students always get « annulé »; she gets her list once, then the closure line;
  - a day with one expired request and one confirmed booking, cancelled at the cutoff second with the tick stopped → both end cancelled, each student gets one « annulé » e-mail, nothing rolls back;
  - `cancel_day` at noon → morning sessions untouched; on yesterday → `day_past`;
  - year-end run late: a student whose class was set in September with no booking yet is kept, class kept; a timetable-only student is kept; a September booking racing the run survives;
  - the notification address can't name an address outside `private.counselors`, and that counselor row can't be removed while it is the notification address;
  - `book_slot` retried after the booking was cancelled → returns « annulé », not « confirmé »; her list card with the tick stopped shows the expired request as accepted automatically;
  - an existing account linked by the runbook; `my_role()` for each kind of account; `assign_class` never touches a counselor;
  - both week views showing a runbook closure from `list_days_off` with the bundled calendar unchanged, then the generator re-run → the closure stays;
  - a reminder queued, claimed, and already sent when a closure comes in at 07:00;
  - (M4b) two calendar syncs finishing out of order; one calendar failing; a sync that starts but never commits.
- **Tests for « Ajouter un rendez-vous »** (Nadim, 2026-12-08; written with `add_in_person_booking`):
  - R13 (walk-in): she records a meeting on an open slot at the same instant a student books it, both commit orders → exactly one booking; if the student wins, she gets `slot_not_available` and sees their booking;
  - on a closed cell while another counselor account opens it (`set_cell`) or copies last week into it, both orders → one slot only, no raw database error, the rest of the copy kept;
  - afterwards the time never appears in `list_bookable_slots`, and `book_slot` on it → `slot_not_available`;
  - on a protected cell, on a past time, on a holiday, at 11:55, off the week's length → protected becomes the meeting; the others refused;
  - allowed past the cutoff, in the same week after 13:35, beyond the horizon, with approval mode on (confirmed at once), for a time a student couldn't book;
  - a name of 41 characters, with a line break or an invisible character, a topic `autre` or unknown → refused; no name, no topic → accepted;
  - the same `request_id` twice → one meeting; a student calling the function → refused;
  - no e-mail and no reminder queued for it; it appears in `counselor_bookings()` and her « Liste définitive », never in any student's `my_bookings()`;
  - `cancel_booking` and `cancel_day` on it → cancelled, no student e-mail; `close_day` and `undo_copy` leave it in place; the year-end run deletes it.
- **Tests for the counselor's answers of 2026-12-18:**
  - automatic acceptance at the cutoff with the tick stopped and running; her `cancel_booking` on it afterwards; the student's late cancellation of it (reason, notice to her);
  - longer-appointment reason: unknown, « autre » empty, whitespace only, 31 characters, a line break or an invisible character → `long_reason_invalid`; **straight into the table** (as the owner, past the functions): free text on an ordinary booking, text with a fixed reason, a reason without `long_status`, a longer time on an in-person meeting → refused by the constraints; she sees it in `counselor_bookings()`, the student in `my_bookings()`; deleted at year end;
  - longer appointment: offered only when the next slot is open, free and between the same bells (refused across 8:40, 11:55, lunch, 15:00, on a protected next slot, on the last slot of a period); the next slot stays in `list_bookable_slots`; another student books it → `dropped`, both commit orders against her `accept_long`; `accept_long` then the student cancels → both rows cancelled, one e-mail; late cancellation closes both slots; unanswered at the cutoff → 25 min; never counted twice in the one-booking check; approval mode off → confirmed at 25 min, longer time still waiting;
  - `open_day` leaves 7:45 protected; `set_cell` opens it; `open_day` again keeps it open; the copy keeps what she had;
  - **the whole appointment, after Codex 2026-12-18:** `accept_long` on an ordinary booking or on a `dropped` time → `not_requested`, even when the next slot is free again; grant while the next slot becomes a walk-in, protected, closed or busy → one wins, never two holders; a 50-min session (08:40–09:30): book again at 09:04, 09:05, 09:29 → `one_booking_limit`, at 09:30 → allowed; `cancel_day` at 08:55 → kept whole; `cancel_booking` after it started → `session_started`; late cancellation → both slots closed, one notice; the second slot can't be removed or protected while held; a confirmed booking with a requested time at the cutoff (approval off) → `dropped`, no second confirmation; tick late while she changes the cutoff hour → one confirmation each, one list at the original time; a granted appointment → one list line, one reminder, one calendar event, one count in the daily booking limit, one row in `my_bookings()`; year-end run → booking, holds, reason and event gone; `accept_long` retried after a lost reply, and from two counselor accounts at once → one second hold, one e-mail; a longer request created while another student books its next slot, both orders → no deadlock, consistent result; extensions offered only in 25-min weeks;
  - cutoff 13:35 allowed; 13:30 refused.
- **The slots' no-overlap rule tested on its own:** two slots on the same or overlapping times → the second refused, whatever function tries.
- **Database tests** (pgTAP via `supabase test db`, in CI): row-level security (student A vs student B, not signed in, a student calling counselor functions, the counselor); every forbidden request in `docs/definition-of-done.md` §2; the tick run twice in a row; the year-end deletion.
- **Race test** (roadmap M1): about 20 fake students book the same slot at the same instant → exactly one succeeds; one student fires 5 bookings at once → at most one booking exists and at most one e-mail is queued.
- **Permissions test:** lists every table and function and who may use it, and fails on anything unexpected (section 6).
- **End-to-end browser tests** (Playwright) from M2, as decided on 2026-12-03.
- **Reviews:** `security-privacy-auditor` on every database, sign-in or e-mail change; Codex checkpoints 2 to 6.

---

## 15. Privacy: what is kept, where, for how long

| Data | Where | Who sees it | Deleted |
|---|---|---|---|
| Name, CPF address (from Google) | `profiles`, and Supabase's `auth.users` | the student; the counselor sees the name (not the address) if they booked | year-end job (choice 17) |
| Class, level | `profiles` | same | same |
| Bookings: time, topic, « Autre » words, status, late reason, longer-appointment reason (fixed list, or « Autre » ≤ 30 characters) | `bookings` (and which slots each holds: `slot_holds`) | the student (own); the counselor | year-end job |
| In-person meetings she recorded: time, the name she typed (optional, 40 characters), topic (optional) | `bookings` (`source = in_person`) | the counselor only | year-end job (deleted by date with the other bookings; no account to wait for) |
| Her open and protected time | `slots` | the counselor; students see only free open slots | year-end job |
| Her clicks: an id, the action, the day, when; no name | `private.grid_requests` | nobody (server only) | year-end job, once they can't matter any more (9); 13 months at most |
| Timetable (class / no class per period; never the PDF) | `timetables` | the student only (not the counselor) | when they remove it, or by the year-end job with their account |
| E-mail texts | nowhere in the app: the outbox holds only a kind and an id until sent | — | on sending |
| Her busy times (M4b) | `busy_blocks`: start and end only | nobody (server only) | replaced at each sync |
| Her calendar token (M4b) | Vault | nobody | on disconnect or at handover |

- **What Supabase Auth keeps by itself,** beyond rule 2's list: the Google profile data in `auth.users` (name, address, Google id, a photo link), sign-in times, and session and audit records with IP address and browser. It comes with using Supabase sign-in, so it needs Nadim's OK (choice 17.13). Built (2026-12-22): the photo link and the audit table's rows are dropped. **To check on `cio-dev`:** the sign-in service also writes the name and address in its own log lines at each sign-in (seen locally); whether the hosted project's logs show them, for how long, and who can open them. Until then, treat the dashboard's logs as holding names (Q8: who opens the dashboard). **No real student signs in before this is checked and decided** (Codex #3 S10; `docs/runbook.md`, « Sign-in », step 4).
- **Logs:** a booking or student id still points to a minor's record (Codex #1), so logs hold only counts, fixed error codes and a run id of their own: never a name, an address, or a booking or student id. Before the pilot, the real platform and worker logs are read after a failed fake booking and a failed e-mail, to check.
- **URLs:** no name, address or student id in any URL (reads rely on row-level security; actions are POSTs).
- **Backups:** Supabase's daily backups keep deleted rows for a few days (7 on Pro) after the year-end deletion.
- **Dashboard:** who may open the production dashboard is question Q8 (recommended: CPF IT only; the builders work on the development project).
- **Outside the app:** the Gmail option keeps copies in the sending mailbox's Sent folder unless IT sets a deletion rule (section 10). Calendar events carry the student's name (decided); they go in her work calendar as private events, so others see only « Occupé » (choice 21); the year-end job deletes them ([PROPOSAL], section 11).

---

## 16. Risks, biggest first

1. **Data location unanswered.** If it means "in Lebanon", Supabase's cloud is ruled out and the January pilot is at risk. Ask now.
2. **Class and level source unanswered.** Without a level, nobody can book. The only fallback without IT, option c (the student picks their class), bends rule 9 (section 4.2), so Nadim must accept it explicitly. For a January pilot it is less risky: the Terminale-only rule ended with the Toussaint break on 1 Nov 2026, so the level only picks the topic list until next September (Khaled's review item 13). **The pilot is open to every CPF account** (Nadim, 2026-12-08), as for the launch, so it needs IT's answer. **Fallback (Nadim, 2026-12-08):** option c for the pilot only, and only with IT's permission; replaced by IT's source before the launch.
3. **Free tiers stopping the app:** Supabase pausing after quiet weeks (no jobs, no year-end deletion); Netlify running out of credits, by accident or by someone downloading the site in a loop. → Pro for the production database; publish only on purpose (decided); usage alerts.
4. **Students with access to classmates' data:** the builders, if they get the production dashboard (Q8).
5. **E-mail flooding:** a script booking and cancelling in a loop could use up the daily sending quota, and her « Liste définitive » would then not go out. → booking limit per student, caps per recipient, her e-mails first.
6. **The two copies of the rules (JS and SQL) drifting apart** → shared examples in CI.
7. **E-mail service not chosen in time** → M4 blocked, and the pilot with it: the pilot needs the confirmation, « annulé », late-cancellation and « Liste définitive » e-mails (Nadim, 2026-12-08).
8. **IT slow to mark the app « Interne »** → no Calendar in the pilot (already accepted in the roadmap), and lock 1 of sign-in missing (locks 2 and 3 still hold).
9. **Lebanon changing summer time at short notice** (as in 2023) → time-zone data lags, and times could be off by one hour for a few days. Low probability; watch for it.
10. **Handover in June 2027:**
    - everything in migrations and `supabase/config.jsonc`, a runbook, no settings that exist only in a dashboard;
    - the yearly calendar update becomes: edit the file → generate → migration → `db push` → deploy. The generate step is one command, `npm run gen:reference` (`supabase/README.md`).
11. **Docker on a Windows ARM PC** may not run the local database → use the development project.
12. **Supabase Auth keeping more than rule 2's list** (section 15).
13. **Sign-in failing inside apps' built-in browsers** (Instagram, possibly Pronote and Moodle) → the « open in your browser » screen (4.1), tested from each app at the pilot.
14. **Node.js 22 reaches end of life on 30 April 2027** → the build is pinned to Node 24 everywhere (`.nvmrc` for CI and Netlify, `engines` in `package.json` for Vercel; 2026-12-05).
15. **The Gmail option's sending link breaks when the mailbox's password changes** (Khaled's review, 2026-12-08; per Google's OAuth docs, to verify at M4): a refresh token with Gmail permissions is revoked on a password change, so if IT resets the sending mailbox's password, every e-mail stops until someone reconnects it. → The alarm catches it (`failed` outbox rows); the runbook says how to reconnect; IT is told that resetting that password stops the app's e-mails.
16. **The development project sits in Nadim's personal Supabase org** → on the M8 handover list (`docs/roadmap.md`); Khaled gets an invite.

---

## 17. Choices to approve (Nadim)

Each one is my recommendation. Say yes, no, or "change it" per number.

1. **APPROVED (Nadim, 2026-12-04).** **Writes only through database functions;** reads through row-level security. No Edge Function in the booking path. (Sections 3, 6.)
2. **APPROVED (2026-12-04).** **The rules exist twice** (JS for the screens, SQL for the referee), kept in step by one shared list of examples run in CI. (14.)
3. **APPROVED (2026-12-04).** **The JS files stay the source** for the school calendar, topics and bell grid; a script turns them into database data, and CI checks that they match. (5.)
4. **APPROVED (2026-12-04).** **One "tick" every minute** that catches up, instead of jobs at fixed hours. (9.)
5. **APPROVED (2026-12-04),** with personal e-mails (student's name, topic, time; section 10). **E-mails through an outbox** (kind + id only), sent by one Edge Function that reuses `messages.js`, and nothing kept after sending. (10.)
6. **Leaning yes (Nadim, 2026-12-04); he checks with IT.** CPF already sends automatic mail from a « Merci de ne pas répondre » address. **[PROPOSAL] E-mail service: Gmail API from a CPF mailbox** (needs IT). This is still OPEN: your call under rule 5. (10.)
7. **APPROVED, CHANGED (Nadim, 2026-12-04): a short list of counselor accounts** (her own CPF account plus the CIO office's shared addresses), each set once per environment by one SQL line from a runbook; the real addresses never go in the repo. (4.3.)
8. **APPROVED (2026-12-04).** **Sign-in: three locks** (Internal Google project + Supabase hook + profile required); Google is the only sign-in method. (4.1.)
9. **CHANGED (Nadim, 2026-12-04): the timetable is saved with the student's account** (`timetables`, readable by the student only, never by the counselor), so it follows them from laptop to phone. Only the class / no class grid, never the PDF; deleted at year end with the account. `rules.md` already allows this (2026-10-30). (5, 13.)
10. **APPROVED (2026-12-04).** **Keep the demo store until M3** for tests and offline screen work, then delete it. (13.)
11. **DECIDED (2026-12-03):** Netlify publishes the live app only on purpose, never on a merge; testing on Vercel pull-request previews. (12.)
12. **APPROVED (2026-12-04).** **Real student data only on a plan that never pauses: Supabase Pro** (school-paid; also gives backups). A paused free project breaks rule 5 and can stop the year-end deletion. To ask the school, alongside the backups request. (9, 12.)
13. **APPROVED (2026-12-04).** **Accept what Supabase Auth keeps by itself** (Google profile data, sign-in IP and browser in its logs), with the photo link removed. (15.)
14. **APPROVED (2026-12-04).** **New libraries:** `@supabase/supabase-js` (app) and the Supabase CLI (dev tool, also used in CI). Exact versions are shown to you before installing. (3.)
15. **APPROVED (2026-12-04).** **No live push (Realtime) in V1:** refresh on focus, after each action and every minute; the server refuses a taken slot with a kind message. (13.)
16. **APPROVED (2026-12-04).** **Bookings keep a copy of their time,** so late cancellations and the lists keep their times after her slot is closed. (5.)
17. **APPROVED (2026-12-04).** **Year-end deletion also removes the student accounts** (keeping hers), with a 13-month age cap as a safety net. It meets your 2026-12-03 requirement: in September every student signs in again and their class and level are read fresh. (9.)
18. **APPROVED (2026-12-04).** **A small booking limit per student per 24 hours** (e.g. 5, cancelled ones included), so nobody can flood the e-mails. It's a new rule, so it needs your OK. (7.2.)
19. **APPROVED (2026-12-04).** **A day that has closed stays closed,** even if she moves the cutoff hour later. Otherwise students could book a day after her « Liste définitive » went out, and she would never hear about it. (7.2, 9.)
20. **APPROVED (2026-12-04).** **E-mails: "at least once" rather than "at most once".** In the rare case where the server crashes mid-send, an e-mail may arrive twice, but never zero times. (10.)
21. **CHANGED (Nadim, 2026-12-04): bookings go into her work calendar,** created as private events (others see only « Occupé »). Free/busy is read from **both** her work and personal calendars, every minute. (11.)

---

## 18. Where the repo docs disagreed, and what Nadim decided (2026-12-03)

The draft listed these without picking a side. Nadim's answers are applied in the docs named below.

- **C1. What students see.** `PRODUCT.md` said « Disponible » / « Indisponible »; the other docs said only « Disponible ». **Decided:** only « Disponible » slots they can book, plus their own booking. `PRODUCT.md` fixed.
- **C2. The horizon vs the same-week table.** The table in `docs/v1-scope.md` showed the whole week after as bookable from a Monday or a Tuesday. **Decided:** the horizon is today + 14 days, as in the code. The table is fixed (from a Monday, only the Monday of the week after; from a Tuesday, Monday and Tuesday).
- **C3. The hour of the same-week rule.** `CLAUDE.md` said a fixed 15:00, while `docs/v1-scope.md` assumed her setting. **Decided:** it follows her « Heure limite de réservation » setting, 15:00 by default. Fixed in `docs/rules.md`, `docs/v1-scope.md` and `CLAUDE.md`.
- **C4. STATUS vs git history.** Fixed on this branch (`docs/STATUS.md`, `docs/session-log.md`).
- **C5. Stale lunch comment** in `src/lib/rules.js`. Fixed (comment only, no logic change).
- **C6. The old cutoff rule in three places.** Nadim approved replacing it.
  - `.claude/agents/code-reviewer.md` is fixed.
  - The two French screen texts, her Réglages (`SettingsSheet.jsx`) and the student note (`MyBookingCard.jsx`), change **together with the new time logic** (M1, Codex #4), so the text never describes a rule the app doesn't apply yet. The new wording is shown to Nadim then.

**Questions, and the answers:**
- **Q1. Where class and level come from;** keeping staff from booking. **Still OPEN** (to IT).
- **Q2. Profiles at year end.** **Requirement (Nadim):** class and level must be right each school year (a Seconde student is in Première the next September). Choice 17 does this by deleting student accounts at year end, so everyone's class is read fresh at their first sign-in in September. If the class comes from the Google account itself (Q1, options a or b), IT's yearly update carries promotions automatically.
- **Q3. End of the school year.** **Decided:** the last day of the official calendar, which gets the next year's calendar every year. The deletion runs 7 days after it (Nadim, 2026-12-23).
- **Q4. Empty « Liste définitive ».** **Decided:** send it anyway, with a short, kind « aucun rendez-vous » wording.
- **Q5. Names in calendar events.** **Decided:** yes, the event shows the student's name. [PROPOSAL] the year-end job deletes the events the app wrote (section 11).
- **Q6. Data location, subdomain, sender address, account owner.** Still in the STATUS blockers.
- **Q7. Message previews.** **Decided:** removed; e-mails are automatic.
- **Q8. DECIDED (Nadim, 2026-12-04): CPF IT only;** the builders work on the development project with fake data. Who may open the production dashboard (and so see real bookings).
- **Q9. Netlify credits.** **Decided:** stay on Netlify, publish the live app only on purpose; all testing on Vercel previews.

**New questions from Codex checkpoint #1** (OPEN; my recommendation after each):
- **Q10. DECIDED (Nadim, 2026-12-04): from the end of the session.** When can a student book again on the day of their session? Today a session at 08:00 still blocks booking until midnight. Recommended: **from the end of the session**, so a student can book a follow-up as they leave. Server and booking card use the same moment.
- **Q11. DECIDED (Nadim, 2026-12-04): as recommended.** A missing class should not happen; this is only a safety net. What do students see before they can book? Première and Seconde before Toussaint already see the slots (decided, `v1-scope.md`). Recommended: an account with **no known class sees the slots too**, with the « classe inconnue » message instead of the booking button; a student who **already holds a booking** keeps seeing the slots, as in the demo, with their own booking on top.
- **Q12. DECIDED (Nadim, 2026-12-04): cancelled automatically, kind e-mail to each student, one line to her.** Also covers sudden school closures (security, strikes): the same path runs when a closure day is added. **Designed as `private.cancel_day` (section 9, "Closures"; 2026-12-08).** A day becomes a holiday after bookings were confirmed (a lunar holiday moves). Recommended: when the calendar update goes in, those bookings are **cancelled automatically, with a kind e-mail** to each student and one line to her (zero work for her), and no reminder goes out. The alternative is that she decides each one herself.
- **Q13. DECIDED (Nadim, 2026-12-04): booking stays open, maintainers alerted after 30 minutes.** The 10-minute question goes to her when Calendar work starts (M4b), not in the rules e-mail already sent. Her calendar stops syncing. Recommended: booking stays open (as now) and the maintainers are alerted after 30 minutes without a successful sync. To confirm with her: is a meeting she adds less than 10 minutes before a student books acceptable?

---

## 19. Notes from this session, and what comes after approval

- **Demo freeze checked (2026-12-03):** Vercel deploys from `main` are off (`vercel.json`); merges #12 and #13 created no deployment. https://cio-cpf.vercel.app was serving the build of `7c5e9db` (merge of PR #8): same app code and same runtime libraries as `demo-final`, but 134 build-tool packages at other versions (PR #8's dev-dependency fixes). On Nadim's order ("freeze the demo URL on `demo-final`"), the production URL now points to the build of the `demo-final` commit itself (`4e4e5f4`, Vercel deployment `dpl_FirsoTak…`). To undo: promote the previous deployment again in Vercel.
- **Build order after approval (M1):** set up `supabase/` + CLI + the CI database job → reference-data generator → tables + row-level security + tests (**Codex #2**) → time functions with the new cutoff and same-week rules, in JS and SQL, with the shared examples (STATUS task 4, **Codex #4**) → `book_slot` / `cancel_my_booking` + race test → sign-in, hook and counselor role (**Codex #3**) → counselor functions. Then M2 (student screens on real data).
- **Not done yet:** no Netlify site, no new library. The development Supabase project `cio-dev` was created on Nadim's order (2026-12-04); production waits for the data-location answer.

**Review log (2026-12-03, before Codex).** `code-reviewer` and `security-privacy-auditor` reviewed the draft.

From `code-reviewer`, two blocking issues, both fixed:
- moving the cutoff later could reopen a day already listed → `days_closed`;
- loading one week at a time would break « Prochain créneau » and several of her lists → load windows per role.

From `security-privacy-auditor`, no critical issue. Seven high issues, all handled in the design or turned into questions for Nadim:
- the profile trigger rechecks the domain;
- the class choice bends rule 9 (option c);
- year-end deletion safety nets;
- e-mail flooding limits;
- Netlify credit abuse (Q9);
- server-only database access for the Edge Functions;
- builder access to real data (Q8).

Also applied from both reviews:
- the counselor is identified by user id, and address changes are blocked;
- e-mails can't be sent twice;
- the move e-mail keeps the old time, and a moved booking gets its reminder;
- a pending request after the cutoff counts as declined everywhere (changed 2026-12-18: accepted);
- the timetable is cleared on sign-out and at year end;
- the Gmail Sent-folder copies;
- the lists use the booking's own time;
- a list still goes out for a booked day hit by a moved lunar holiday;
- new conflict C6 and questions Q7–Q9.

**Khaled's review (2026-12-08, `docs/reviews/2026-12-08-architecture-khaled.md`) and Nadim's decisions on it (same day, `docs/decisions.md`).** Applied in this document: her e-mails go to one address (4.3); counselor addresses stored before her first sign-in (4.3); bookings read only through `my_bookings()` / `counselor_bookings()` (6); `cancel_day` and `private.cancel_day` for sick days, sudden closures and Q12 (8, 9); `calendar-sync` started by the tick (9, step 6); approval mode switched off keeps waiting requests (8); "used" defined for the year-end deletion (9); the pilot's e-mails (10); moving out of the pilot (8); new tests (14) and risks (16). Later the same day Nadim put **approval mode in the pilot** and **opened the pilot to every CPF account** (`docs/decisions.md`, "the pilot"), both applied above. These change the schema, so Codex checkpoint #2 reviews them with the first tables.

**Codex's review of those decisions (2026-12-08, `docs/reviews/2026-12-08-architecture-decisions.md`).** 6 blocking issues and 6 "should fix", all checked and all fixed in this document: whole-day actions take the settings lock exclusively and run in a set order (7.5, 8); `cancel_day` retries recorded; closures recorded once, with a line to her only when something changed (9); lists follow `days_closed` (9); expired requests settled before a day is cancelled (8); `class_year` for the year-end run and for booking (5, 9); the notification address must be a counselor address (5); retries return the booking as it is now (7.5); the counselor role for existing accounts and `my_role()` (4.3); pilot exclusions enforced by the server (8); days off read from the server by both screens (6, 9); reminders removed on cancellation (10); one calendar sync at a time (9). Its two questions: sessions already started are never cancelled, and no e-mail to her when a closure changes nothing (both confirmed by Nadim, 2026-12-08). The « Liste définitive » e-mail is now required in the pilot (Nadim, 2026-12-08), as rule 4 says.

**« Ajouter un rendez-vous » (Nadim, 2026-12-08, later the same day).** Walk-ins stay possible after the launch too, so she records a time she gave in person, and nobody can book it online (Khaled's R13; his review only asked her to close the slot). Applied: `source` and `in_person_name` on `bookings`, `topic` optional for those, an id index for their retries (5); `add_in_person_booking` (6, 8); its rule (7.2); its races, and a counselor creating a slot in an empty cell at the same moment as another account (7.5); no reminder (9) and no e-mail, but in her list (10); calendar title (11); tests (14); privacy (15). Rule 2 now lists the typed name. These change the schema and the booking logic, so Codex checkpoints #2 and #4 review them with the first tables.

**Codex checkpoint #1 (2026-12-03, `docs/reviews/2026-12-03-architecture.md`).** 8 blocking issues and 9 "should fix", all checked against the design and the code and all handled in the design (my notes on each are at the end of the review file). Its 4 questions became Q10–Q13. New choices 20 and 21.

Left "to check" in Supabase's docs at M1: e-mail changes, session time limits, audit-log retention, default permissions, overlapping scheduled runs.

**The counselor's answers to the rules e-mail (2026-12-18, `docs/decisions.md`).** Applied in this document: an unanswered request is **accepted** at the cutoff (`auto_accepted` replaces `auto_declined`; effective status, tick step 1, one-booking check, late cancelling, her list, R9 and the 2026-12-08 tests); she refuses afterwards with `cancel_booking`; the cutoff hour 13:35 by default (5, 7.3, 9, 14); `open_day` makes 7:45 protected (8); the **longer appointment** (first designed with a `part_of` second row, replaced the same day by `slot_holds` after Codex's review, below; `long_reason` with its fixed list and 30-character « autre », `long_status`, `part_of`, `accept_long`, `long_not_available`, `long_reason_invalid`; 5, 6, 7.2, 7.4, 7.5, 8, 10, 14). Google Calendar busy/free only: agreed, no change (11). These change the schema and the booking logic, so **Codex checkpoints #2 and #4** review them before the first tables.

**Codex checkpoint #2 + #4 on the 2026-12-18 changes (`docs/reviews/2026-12-18-counselor-answers.md`).** 6 blocking and 9 "should fix", all checked and all real. Fixed in this document: **one booking per appointment, with `public.slot_holds`** for the slots it occupies (replaces the `part_of` second row and the unique index on `bookings.slot_id`; B1, S1); the booking's `end_time` is the whole session (B2); whole-appointment cancelling, `cancel_booking` refused once started (B3, S4); `accept_long` only on a requested time, `dropped` is final, retries first (B4, S7); a day lock in the lock order (B5); one shared settlement, `private.settle_day`, that also drops waiting times on confirmed bookings (B6); calendar update on a grant (S2); the reason constraints (S3); bell periods in `private.slot_starts` (S5); one "no longer possible" rule (S6); tests (S9). Its questions, answered by Nadim the same day: approval mode **on** by default; longer appointments only in **25-min weeks**; « Refuser » on a confirmed booking declines **only the extra time**; the student gets a short e-mail when 25 becomes 50, and the **reminder states the length**; a 7:45 she opened stays open (already so: `open_day` only fills empty cells).
