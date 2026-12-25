# Runbook

_Step-by-step procedures that someone runs by hand, with the exact clicks. Real addresses and secrets never go in this file (public repo): they are typed in at the moment, per environment. More sections come with M5 (production)._

## cio-dev: « Send to cio-dev » (development database only)

The workflow `.github/workflows/send-to-cio-dev.yml` applies the repo's migrations (`supabase/migrations`) to the development project `cio-dev`, because Nadim's PC can't run the Supabase CLI. It runs only from `main`, so only reviewed, merged migrations can reach cio-dev. A weekly check (Mondays) turns red if cio-dev was changed outside the repo.

### Setup, once

1. **GitHub environment** (done by Claude Code, 2026-12-20): GitHub › the repo › Settings › Environments › `cio-dev`, « Deployment branches »: `main` only, administrators can't bypass it. Its secrets are given only to runs from `main`.
2. **Supabase token, limited to cio-dev** (Nadim):
   1. Supabase dashboard › your avatar (top right) › **Account preferences** › **Access Tokens** › **Generate new token**.
   2. Name: `github-send-to-cio-dev`. Expiry: **90 days** if the form asks (renew it then: steps 2–3 again, about 2 minutes).
   3. If the form offers permissions (a « scoped » token): choose **only the project `cio-dev`** (never « all projects » or the whole organization) and only what the CLI needs: reading the project, reading and writing the database and its migrations (the names in the form may differ slightly, e.g. « Project », « Database », « Database migrations »). If it offers no choice (scoped tokens are still rolling out), the token reaches every project of your account: keep it only in the GitHub environment, with the 90-day expiry.
   4. Copy the token (it starts with `sbp_`). Supabase shows it only once.
3. **Put it in the GitHub safe box** (Nadim): GitHub › the repo › Settings › Environments › `cio-dev` › **Environment secrets** › **Add environment secret**. Name: `CIO_DEV_SUPABASE_ACCESS_TOKEN`. Value: paste the token. **Add secret**. Then close the Supabase tab; never paste the token anywhere else (not in a chat, not in a file).
4. **Only if the first run asks for a database password:** Supabase › cio-dev › Project Settings › Database › **Reset database password** (cio-dev has fake data only; if Khaled linked cio-dev on his PC, give him the new password privately), copy it, and add it the same way as environment secret `CIO_DEV_DB_PASSWORD`.

### Using it

- GitHub › the repo › **Actions** › **Send to cio-dev** › **Run workflow** › branch `main` › mode:
  - `preview`: lists the migrations that would be applied. Changes nothing. Always run this first.
  - `send`: applies them. **Only on Nadim's word, and never while a Codex checkpoint on those migrations is pending.** A migration, once on `main`, is never edited: a change is a new migration, and CI turns red otherwise (also on GitHub's « Revert » button: undo it with a new migration instead). One exception: a calendar file with a wrong day that no project has received (« The calendar changes », below).
  - `check`: the weekly drift check, by hand.
- Success: the run is green. In `send` mode, the log ends with « Migrations sent to cio-dev ».

### If it turns red

- **"Missing the secret…"**: step 3 above was skipped. The token goes **only** in the `cio-dev` environment, **never** in « Repository secrets » (those reach runs from any branch): if it is there, delete it and add it to the environment.
- **A password error while connecting**: add `CIO_DEV_DB_PASSWORD` (step 4).
- **HTTP 401**: the token expired or was deleted. Make a new one (step 2) and replace the secret.
- **HTTP 403 / « permission »**: the token lacks a permission. Make a new one with **only the permission the error names** added, still only on cio-dev. Never widen it to all projects to make the error go away.
- **cio-dev is paused**: Supabase dashboard › cio-dev › **Resume project**, then run again.
- **The weekly check says cio-dev differs from the repo**: someone changed cio-dev in the dashboard. Don't fix it by hand: either undo the change in the dashboard, or write it as a new migration in a pull request. The log shows the difference.

### If the token leaks

Supabase › Access Tokens › delete it (it stops working at once), then make a new one (steps 2–3). Also: reset `CIO_DEV_DB_PASSWORD` if it was set (step 4), look at the Supabase organization's audit log for anything you didn't do, and if the token appeared in a GitHub run log, delete that run (the logs of a public repo are public).

### One-time test of the drift check (after the first `send`)

To prove the weekly check really catches a hand-made change: in the cio-dev dashboard, SQL editor, run a harmless change (Claude Code gives the exact line, e.g. a comment on a table), then run the workflow in `check` mode: it must turn **red**. Undo the change, run `check` again: **green**.

## The school closes suddenly (strike, security, weather)

Two lines, look then close: the days become days off, their appointments are cancelled, and nobody can book them. No new version of the app.

> **Not with real students before the e-mails exist (M4):** nobody would tell them, and they would come for nothing. Until then, only on cio-dev, with fake data.

**It cancels for good:** calling the closure off later doesn't bring the appointments back. **Dates are always year-month-day** (`2027-01-20`): in another order, the database reads another day.

1. Supabase › the project › **SQL Editor**. **Look first** (this changes nothing): the first day closed, then the number of days, weekends included.

   ```sql
   select private.preview_closure('2027-01-20', 1);
   ```

   One line per day, e.g. `Wednesday 2027-01-20: will close, appointments to cancel: 3 (given in person: 1), free times to remove: 5`. Check the **weekday** and the **number of days**.
2. **Close:** the last line of the answer starts with `To close, run:`. Copy what follows it, paste it alone in the editor, run it. It works once, that day only, and for the same dates, name and meetings in person you looked at. (Students may have booked or cancelled online meanwhile: the number cancelled can differ a little.) **Several separate dates?** Look and close them one at a time: each closure cancels the lines given before it. **No such line in the answer?** There is no school day in those dates: check them.

   Success: one line per day, e.g. `Wednesday 2027-01-20: closed, appointments cancelled: 3`, then `Closure number 4. To call it off: …`. **Note that number.** On the day itself, a session that has already started isn't cut.
3. **Some were given in person?** The app has no address for those students: tell the counselor, who still has them in her list, marked as cancelled (once her live screens exist, M3).

Both screens will show « Fermeture exceptionnelle » (or the holiday's own name, on a holiday). For another name, add it when you look: `private.preview_closure('2027-01-20', 1, 'Grève')`. The list: `Fermeture exceptionnelle`, `Grève`, `Intempéries`. Students read it, so nothing else is accepted.

| Answer | What it means |
|---|---|
| `closed, appointments cancelled: 3` | Done |
| `already closed` | Another closure covers it already: nothing to cancel. It stays closed until both are called off |
| `a holiday (Saint Maron), now a closure too` | Nobody had an appointment. The day now stays closed even if the holiday moves |
| `not a school day` | A weekend, or outside the school year. **Check the date.** In summer, before the new year's calendar is in: do it again once it is |
| Error `preview_changed` | Not what you looked at: another date, another number of days, another day, a meeting in person added or started since, another closure made since, or a line that was already run. **Nothing was done.** Look again: `already closed` means it worked the first time |
| Error `day_past` | The first day is gone by: check it, the year too. Nothing was done |
| Error `label_invalid` | The name isn't one of the three above (check the accents) |
| Error `bad_request` | No date, or not between 1 and 60 days |

**The closure is called off, or it was the wrong day:** with its number.

```sql
select private.reopen_closure(4);
```

First check which days that number covers: `select * from private.closures where closure = 4;`. **Number lost?** See the last line of this section.

Each day answers `a school day again`, `a holiday again (…)`, `still closed (closure 3)` when another closure covers it, `gone by, left as it is`, or `no longer a closure` (a day that is no longer in the school year: it stays without school). `No closure number 4, nothing done`: a wrong number, or already called off. The counselor opens her times again; students can then book, **if the day's usual deadline (2 days before) hasn't passed**. After it, she can only give appointments herself (« Ajouter un rendez-vous »).

**Which days are closed, and by which number?** `select * from private.closures order by day, closure;`

## The calendar changes (a holiday moves, a new school year)

1. Change `src/data/schoolCalendar.js`, run `npm run gen:reference`, commit, pull request, merge (`supabase/README.md`, which also lists the tests that name a date: a holiday that moves turns some red, on purpose).
2. **Before it is sent to a project with real bookings: look first**, with the first step of the section above, on each new day off (only look: the calendar does the closing). **A wrong date in the calendar cancels appointments for good, and removes the counselor's free times** (a day with no appointment has some too): check each new day off against the school's official calendar. Never before the e-mails exist (M4).
   **Several calendar files waiting to be sent?** (« Send to cio-dev », `preview`, lists them: `…_reference_data.sql`.) They run one after the other, so **a mistake corrected in a later file still cancels the appointments of the wrong day**. So « Send to cio-dev » refuses to send two at once: tick « Several calendar files » only after looking at the new days of **each** file. **If a file holds a wrong day, don't send it,** even if that day has no appointment: ask Nadim for the file to be taken out first (possible only while no project has received it: `preview` still lists it, for each project). On Nadim's word, one pull request corrects `src/data/schoolCalendar.js` if the wrong day is still there, deletes the file, adds its name to `TAKEN_OUT` in `scripts/merged-migrations.mjs` (without that line, CI refuses), then runs `npm run gen:reference`. Never press « Revert » on that pull request: the wrong file would come back, and CI wouldn't say so.
   **A wrong day was already sent?** Correct the calendar and send that too: the day is a school day again. What was cancelled doesn't come back: tell the counselor which day, so she opens her times again and sees those students.
3. Send it. If it is refused, that file changed nothing at all:
   - `holiday_has_meetings` (the day is next to it): a meeting given in person is on that new day off, and the app can't tell that student. Close that day with the section above, tell the counselor, then send again. The day then counts as a closure too: call it off (`private.reopen_closure`, with its number) and it is an ordinary holiday.
   - `day_off_has_bookings`: the school year now ends earlier (or starts later), and appointments are left on the days taken out. Run the closure line on those days, then send again.
   If the school year gets shorter, the counselor's free times on the days taken out are removed (her protected time stays). If those days come back later, she opens them again.
   - `school_year_has_bookings`: a school year was taken out of the calendar while bookings (cancelled ones included) would be left outside every year. Keep that year in the file until its year-end deletion has run.
   - `bell_grid_has_slots`: the bells changed while times are open. Ask for a developer: new bells go in during the summer, once the old times are gone.

## Sign-in: once per project (cio-dev, later production)

**When:** after the sign-in migration (`20261222000000_sign_in.sql`) is on that project (« Send to cio-dev », `send`), and only once Codex checkpoint #3 is handled. The migration refuses to run if the project already has accounts. Until these steps are done, **nobody** can sign in: every lock is closed by default.

**Order matters:** 1 → 2 → 3 → 4 → 5, and inside step 3 too: Google is switched on last. Stopping halfway always leaves the door closed.

### 1. Google: a sign-in key for the app

Needs a Google Cloud project **inside the school's Google Workspace** (only then does « Interne » exist), so IT sets it up (asked for production on 2026-12-25). One key (« OAuth client ») per project: never the same one for cio-dev and production.

1. [Google Cloud console](https://console.cloud.google.com) › the CPF project › **Google Auth Platform** › **Audience** : **Internal** (« Interne »).
2. **Data access**: only `openid`, `email` and `profile` for sign-in.
3. **Clients** › **Create client** › type **Web application**. In « Authorized redirect URIs », one line only: `https://<project ref>.supabase.co/auth/v1/callback`.
4. Keep the client ID and the secret for step 3. Never paste the secret in a chat or a file.

### 2. The database: domain, counselor accounts, classes

Supabase › the project › **SQL Editor** › paste, **replace every example value**, **Run**. The real addresses are in `CLAUDE.local.md`. **On cio-dev: testers only, never the counselor's real addresses.**

**Before a shared address goes in** (the CIO mailboxes): IT has said who can open it. Whoever signs in with it sees every booking (`docs/architecture.md` 4.3).

```sql
begin;
-- The counselor accounts (lowercase), stored before their first sign-in.
insert into private.counselors (email) values
  ('conseillere.test@example.test'),
  ('bureau.test@example.test');
-- The school's domain, the one address that gets her e-mails (one of the lines
-- above), and who may sign in: true = the testers below only. Always true here,
-- on production too: step 5 opens it, once the checks have passed.
insert into private.config (allowed_domain, counselor_notify_email, testers_only)
values ('example.test', 'conseillere.test@example.test', true);
-- Everyone allowed to try it, the counselor accounts included. On production:
-- her accounts and the one or two accounts used for the checks.
insert into private.testers (email) values
  ('conseillere.test@example.test'),
  ('bureau.test@example.test'),
  ('eleve.test1@example.test');
-- The classes students pick from: terminale, premiere or seconde.
insert into private.classes (name, level) values
  ('Terminale T', 'terminale'),
  ('Première T', 'premiere'),
  ('Seconde T', 'seconde');
commit;
-- How each counselor address stands.
select * from private.counselor_accounts();
```

Success: the last result lists each counselor address with `no_account_yet`. Each one becomes `linked` by itself when that account signs in. (Run that last line again whenever you want to check.) The other answers:

| `state` | What it means | What to do |
|---|---|---|
| `sign_in_again` | That account had signed in before its address was stored | She signs out and in again, once. **Not her name?** Ask IT who has the address now |
| `has_appointment` | The same, and the account holds an appointment as a student | Cancel it in the app, then sign out and in |
| `renamed_account` | IT gave the address to her, but its former holder still has an account under it | « IT gave an address to another person », below |
| `old_address` | IT renamed her after her first sign-in: her account still has the old address | `select private.follow_rename('<her old address>');` then she signs out and in |

Two lines for one address: its former holder's account and hers. Only a Google sign-in made after the address was stored gives the counselor role: Google then confirms who has the address **today**.

### 3. Supabase: open the Google door, and only that one

In this order:

1. **Authentication** › **URL Configuration**: the site's exact address, no `*` (cio-dev only: the Vercel preview addresses too).
2. **Authentication** › **Sign In / Providers**: **everything off**: Email, Phone, anonymous sign-ins, manual linking, passkeys, and MFA (authenticator app, phone). (« Allow new users to sign up » stays on: the hook decides who.)
3. Don't set a mail server (« SMTP ») in Supabase's sign-in settings: the app's e-mails go another way, and Supabase would use it to write to addresses anyone types.
4. **Authentication** › **Hooks** › « Before User Created » › type Postgres, schema `private`, function `before_user_created` › **enable**.
5. **Check the database's own locks** (SQL Editor):

   ```sql
   select c.relname as "table", t.tgname as "lock", t.tgenabled = 'O' as "on"
     from pg_trigger t join pg_class c on c.oid = t.tgrelid
    where c.relnamespace = 'auth'::regnamespace and not t.tgisinternal
    order by 1, 2;
   ```

   Success: **9 lines, all `true`**: `no_audit_row`, `identities_guard`, `link_counselor`, `no_mfa`, `users_delete_guard`, `users_guard`, `users_profile`, `users_profile_address`, `no_passkey`. Anything else: stop. Run it again after a Supabase upgrade.
6. **Last:** **Sign In / Providers** › **Google** on, with the client ID and secret of step 1.

(Supabase's audit table, which would copy each name and address at every sign-in, is kept empty by the database itself. Nothing to click.)

### 4. Check it, with the testers only (10 minutes; the sign-in button comes with M2)

- A tester's school account gets in, and lands on the student screen; a counselor account on hers. Signing out and in again works.
- A personal Gmail account is refused.
- **A school account that is not on the testers' list is refused.**
- **Stop here until this one is answered: do Supabase's logs show names?** With fictitious accounts only, one sign-in that works and one that is refused, then Supabase › **Logs** › **Auth**, and **Postgres** too (after a line of « Corrections » that was refused, e.g. `select private.delete_account('inconnu@example.test');`): do the lines show a name or an address? Who can open these logs, and how long are they kept? Tell Claude (`docs/architecture.md`, 15). **No real student signs in, on any project, before Nadim has decided what to do about the answer** (rule 2: nothing about a student in logs).

### 5. Production only: open it to the school

Only once every check of step 4 has passed on production, **one real student account and each counselor account included** (does Google send the school's domain for all of them?):

```sql
begin;
update private.config set testers_only = false;
delete from private.testers;  -- no longer needed: don't keep them (rule 2)
commit;
```

### Every year, before the end of August

The class list, for the coming year: students can pick their class from **14 days before the first day of school**, and only once. With last year's list still there, they would pick a wrong class.

```sql
begin;
delete from private.classes;
insert into private.classes (name, level) values
  ('Terminale T', 'terminale'),
  ('Première T', 'premiere'),
  ('Seconde T', 'seconde');
commit;
```

(The new calendar must be in too: without it, nobody can pick a class or book.)

Never on cio-dev.

### Corrections (SQL Editor; replace the example values)

| Situation | Line |
|---|---|
| A student picked the wrong class | `select private.assign_class((select id from public.profiles where email = 'eleve.test1@example.test'), 'Première T', private.now_local()::date);` |
| A new class in the list | `insert into private.classes (name, level) values ('Seconde U', 'seconde');` |
| A new counselor account | `insert into private.counselors (email) values ('nouvelle.test@example.test');` then `select * from private.counselor_accounts();` and the table of step 2. (Its class, if it had picked one, is cleared when it is linked) |
| A counselor account leaves | If it gets her e-mails, first name another one: `update private.config set counselor_notify_email = 'bureau.test@example.test';` Then `delete from private.counselors where email = 'conseillere.test@example.test';` **and** delete the account (next line), or it would become a student's. (In the other order, the database refuses) |
| Delete an account | `select private.delete_account('eleve.test1@example.test');` It answers with the name on the account. Its past bookings and its timetable go too; it can sign in again and start fresh. `has_appointment`: the account holds an appointment to come; it is cancelled first (by the student, or by the counselor on her screen), so that both know. The dashboard's « Delete user » is refused the same way |
| « account_conflict » in the sign-in logs: IT gave an address to another person | Ask IT what happened to the **former** holder. **Renamed, still at the school:** they sign out and in once, then `select private.follow_rename('ancienne.adresse@example.test');` Their account keeps everything and takes its new address. **Left the school, or IT recreated the same person's Google account:** « Delete an account ». Then the new person signs in. `counselor_account`: the old account is a counselor's, see the next line |
| IT renames a counselor's address | Nothing: the old one keeps working in the app. To switch to the new one (always, if the old one goes to someone else): « Switch a counselor to her new address », below |
| A tester who leaves (cio-dev) | `delete from private.testers where email = 'eleve.test1@example.test';` **and** « Delete an account »: the list is only checked at the first sign-in |

**Switch a counselor to her new address.** She signs out and in once. Then, all together (`ancienne` = the old address, `nouvelle` = the new one):

```sql
begin;
insert into private.counselors (email) values ('nouvelle.test@example.test') on conflict do nothing;
update private.config set counselor_notify_email = 'nouvelle.test@example.test'
 where counselor_notify_email = 'ancienne.test@example.test';
delete from private.counselors where email = 'ancienne.test@example.test';
select private.follow_rename('ancienne.test@example.test');
commit;
```

Then she signs out and in once more. Check: `select * from private.counselor_accounts();` says `linked`.
