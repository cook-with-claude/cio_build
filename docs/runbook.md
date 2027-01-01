# Runbook

_Step-by-step procedures that someone runs by hand, with the exact clicks. Real addresses and secrets never go in this file (public repo): they are typed in at the moment, per environment. More sections come with M5 (production)._

## cio-dev: « Send to cio-dev » (development database only)

The workflow `.github/workflows/send-to-cio-dev.yml` applies the repo's migrations (`supabase/migrations`) to the development project `cio-dev`, because Nadim's PC can't run the Supabase CLI. It runs only from `main`, so only reviewed, merged migrations can reach cio-dev. A weekly check (Mondays) turns red if cio-dev was changed outside the repo.

### Setup, once

1. **GitHub environment** (done by Claude Code, 2026-12-20): GitHub › the repo › Settings › Environments › `cio-dev`, « Deployment branches »: `main` only, administrators can't bypass it. Its secrets are given only to runs from `main`.
2. **Supabase token, limited to cio-dev** (Nadim):
   1. Sign in to Supabase with **Nadim's personal e-mail and its password, not the GitHub button**: that button opens another account, which is empty. The right account shows the organization « CIO CPF » with `cio-dev` in it. Never create a new organization. Then: your avatar (top right) › **Account preferences** › **Access Tokens** › **Generate new token**.
   2. Name: `github-send-to-cio-dev`. Expiry: **90 days. The form proposes 7 days: change it.** (Probably what stopped the token made on 2026-12-20, refused on the 28th.)
   3. Resource access: **Project** › « CIO CPF » › **only `cio-dev`** (never the whole organization, never a « legacy token »). Permissions, checked with a green `preview` run on 2026-12-30: **Read and write** on « Database » and « Migrations »; **Read only** on « Project settings », « API keys », « API key secrets » and « Connection pooling »; everything else stays on « No access ». The form then says « High risk »: expected, this token can change the database. The access can't be changed after creation.
   4. Copy the token (it starts with `sbp_`). Supabase shows it only once.
3. **Put it in the GitHub safe box** (Nadim): GitHub › the repo › Settings › Environments › `cio-dev` › **Environment secrets** › **Add environment secret**. Name: `CIO_DEV_SUPABASE_ACCESS_TOKEN`. Value: paste the token. **Add secret**. Then close the Supabase tab; never paste the token anywhere else (not in a chat, not in a file).
   **Current token: made on 2026-12-30, stops on 2027-03-30. Renew it by Monday 2027-03-22** (steps 2 and 3; use the pencil next to the secret), run `preview`, then write the new dates here.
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

## The private names (once per PC)
Before Claude commits, pushes or writes a pull request on a PC, `scripts/private-names.mjs` stops it if a real name or a school e-mail address would become public (`docs/rules.md`, rule 6). It compares with a list that never goes into the repo:

1. Create the file `.claude/private-names.txt`, saved as UTF-8 (git ignores it).
2. Write one name per line: the family names of the staff, and of any student whose data is on this PC. Accents, capitals and hyphens don't matter. A line starting with `#` is a comment.

Without the file, only the e-mail addresses are checked, and a message says so. It doesn't see a commit made by hand, a picture, a PDF or a text file saved as UTF-16, nor the night shift (the cloud doesn't run the repo's hooks): the reviews still look.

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

## The app is broken or stopped (outage plan)

**Take your time: the worst case is « the old way ».** Students go to the office without an appointment, as before. Appointments already booked stay valid.

Do the steps in order: **look → pause bookings → tell the counselor → repair → come back → write it down.**

> **What exists today (2026-12-25):** the database and its maintenance switch, on `cio-dev`, with fake data. The app on screen is still the demo: it isn't connected to the database, so the switch changes nothing on it. A step marked **(from M2)**, **(from M4)** or **(from M5)** can't be done before that milestone is built.
>
> **To settle before the pilot:** who can open the production dashboards (`docs/architecture.md`, Q8). Every step below needs that person.

**Who hears about it:** today, whoever notices. **(From M5)** the alarm e-mails the maintainers when the app stops working. It says that something is wrong, not what: start at step 1.

### 1. Look: what is broken? (5 minutes)

Go down the table and stop at the first line that fits.

| Look at | If you see | It is | Go to |
|---|---|---|---|
| The app, or what someone tells you | **Someone sees another person's name or appointment** | A privacy leak | **« Cut all access », just below, now** |
| Supabase › the project's home page | « Paused », or a **Resume project** button | The database is asleep: nothing works | Step 4, « Paused database » |
| [status.supabase.com](https://status.supabase.com) | An incident in progress | Supabase itself is down: nothing to repair, only wait | Step 3 |
| The site's address, on your phone, **without** the school's Wi-Fi **(from M5)** | « Site not available » | Netlify's monthly credits are used up. It lasts until next month, unless the school decides otherwise | Step 3, then tell Nadim |
| The same | A blank page or an error | The website. [netlifystatus.com](https://www.netlifystatus.com) says if it's Netlify. If not, it may be our last version | Step 2, then step 4, « Bad new version » |
| The sign-in button **(from M2)** | Nobody can sign in | Sign-in | Step 4, « Sign-in » |
| The alarm, or a student who booked and got no e-mail **(from M4)** | The app works, e-mails don't leave | The e-mails, or the timed job that sends them | Step 4, « E-mails » |
| The app | Wrong times, double bookings | A bug | **Step 2 now**, then step 4, « Bad new version » |

**Only one person has the problem?** It isn't an outage. If they opened the link inside Instagram or another app: open it in Safari or Chrome. Otherwise: « Corrections », in the sign-in section above.

**Cut all access (a privacy leak only).** Pausing bookings is not enough: everyone can still read. This stops the whole app, for everyone.

1. Supabase › **the right project** (check its name at the top) › **Settings** › **General** › **Pause project** › confirm. The data is kept. Success: the project says it is paused, and the app shows nothing more after a reload. A page already open keeps what it shows until then.
2. Tell Nadim at once: he decides with the school who must be told. Write down when it started and who saw what, **outside this repo**.
3. Step 3, message B. Don't resume the project before the bug is found, corrected and checked: resuming opens the app again.

> **This button exists only on the free plan** ([Supabase's page](https://supabase.com/docs/guides/platform/free-project-pausing)). Supabase Pro is needed before the pilot (Nadim, 2026-12-30), so another way must be written here and tested before moving to it.

### 2. Pause new bookings (the maintenance switch)

Use it when the app answers but can't be trusted. **If the database is paused or down, skip this step:** the switch is in the database, and nobody can book anyway.

1. Supabase › **the right project** (check its name at the top) › **SQL Editor**. Paste, then **Run**:

   ```sql
   update private.config set maintenance = true where id returning maintenance;
   ```

   Success: one line, `maintenance` = `true`. It works at once, with nothing to publish. **No line at all?** The project was never set up (sign-in section, step 2): nobody can book there anyway.
2. **Not sure if it is on?** This only looks:

   ```sql
   select maintenance from private.config;
   ```

   `true` = bookings are paused. `false` = the app is open.

| While it is on | |
|---|---|
| A student books | **Refused by the database**, even from a page already open |
| A student cancels | Still works, with a reason if it's late, as usual |
| Appointments already booked | Stay valid. Requests waiting for an answer too: they still count as accepted at the deadline |
| The counselor | Everything still works: her list, answering, cancelling, opening times, adding an appointment |
| Signing in | Still works |
| What students see **(from M5)** | A calm message instead of the booking screens. Before M5, only the refusal: no message explains why |
| Lists and e-mails **(from M4)** | Keep leaving |

**It doesn't stop the counselor's side.** If the bug damages what she does, say so in step 3 (« ne l'utilisez pas pour le moment »).

### 3. Tell the counselor (one message, nothing for her to do)

One e-mail, from Nadim or Khaled. **Never a student's name in it.**

**Message A: the app is stopped, but the appointments are right.** Copy:

> Bonjour,
>
> L'application de rendez-vous est momentanément en pause. Vous n'avez rien à faire : les rendez-vous déjà pris restent valables, et les élèves peuvent passer à votre bureau comme avant. Nous vous écrirons dès qu'elle fonctionne de nouveau.
>
> Bien cordialement,

**Message B: the appointments may be wrong** (wrong times, double bookings, a privacy leak), or you aren't sure. Message A would promise something false. Copy:

> Bonjour,
>
> L'application de rendez-vous est momentanément en pause, car nous vérifions une erreur. Certains rendez-vous affichés peuvent être inexacts : merci de ne pas vous y fier pour le moment. Les élèves peuvent passer à votre bureau comme avant. Nous vous écrirons dès que tout est vérifié.
>
> Bien cordialement,

- **She can't open the app either** (database or website down)? She can't see her appointments there. **(From M4)** add: « La liste définitive de chaque jour est dans vos e-mails. » Each day's list reaches her 2 days before, so she already has the nearest days, unless the e-mails are what broke.
- **Students:** nothing to send. They go to the office, as before.
- One message now, one when it's over. No technical details, no questions.

### 4. Repair

**Paused database.** Supabase's free plan puts a project to sleep after about 7 quiet days, and e-mails the project's owner about a week before.

1. Supabase › the project › **Resume project** › confirm. Wait until the home page no longer says it is paused.
2. Check the database's own locks: sign-in section above, step 3, point 5 (resuming can install a small Postgres update). Success: 9 lines, all `true`.
3. On `cio-dev`: GitHub › **Actions** › **Keep cio-dev awake** › **Run workflow**. Success: green. This robot is what should have kept it awake: if it is red, its message says why.
4. **(From M4)** The timed job catches up by itself **if it is switched on** (« E-mails » below, point 1): lists and e-mails for the days to come leave, those of past days don't.

**Sign-in (from M2).** Nobody can sign in:

1. [Google's status page](https://www.google.com/appsstatus/dashboard/): an incident? Wait.
2. Students are refused, but the testers get in: the app is still closed to the school. This only looks:

   ```sql
   select testers_only from private.config;
   ```

   `true` = testers only. On production, open it with the sign-in section, step 5, **only if all its checks have passed**. On `cio-dev`, `true` is normal: leave it.
3. Otherwise, compare Supabase › **Authentication** with the sign-in section, step 3: **Google** on, the hook on, the site's exact address. **Never switch on another way to sign in** to get around it.

**E-mails (from M4).** The app tries each e-mail 5 times, then marks it `failed` and the alarm rings. Bookings aren't affected.

1. **Is the timed job switched on?** It starts switched off (Nadim, 2026-12-26), and then nothing leaves: no list, no request accepted at the deadline is written down. In production, off is a fault. _The lines to look and to switch it on will be written here at M4, with the switch._
2. **Then find the cause.** The most likely: the password of the mailbox that sends them was changed, which cuts the app's access. The mailbox has to be connected again.
3. Then each failed e-mail is sent again, or dropped if it's too late to be useful. **The alarm rings until none is left.** _The exact lines will be written here at M4, with the table they use. Don't invent one._
4. The counselor's list didn't leave? It's also in the app, on her screen.

**Bad new version (from M5).** Keep bookings paused (step 2), then « Undo a bad release », at the end of this page.

**Anything else, or not sure:** leave bookings paused and ask for a developer (or Claude Code), with what you saw in step 1. A day of pause costs little.

### 5. Come back

1. Check **before** opening again: the site opens on a phone **(from M5)**, a student account and a counselor account sign in **(from M2)**, and each sees its own screen. On production, don't book a test appointment: it would land in the counselor's list.
2. Open bookings again (only if you paused them):

   ```sql
   update private.config set maintenance = false where id returning maintenance;
   ```

   Success: one line, `maintenance` = `false`.
3. An hour or two later, on a school day, check that students are booking. This counts, and shows no name:

   ```sql
   select count(*) from public.bookings where source = 'online' and created_at > now() - interval '2 hours';
   ```

   More than `0`: bookings go through. `0` doesn't prove a problem (a quiet moment): look again later.
4. **(From M4)** A new booking's e-mail arrives within a few minutes, and **(from M5)** the alarm is quiet again.
5. Tell the counselor:

   > Bonjour,
   >
   > L'application de rendez-vous fonctionne de nouveau. Vous n'avez rien à faire. Merci de votre patience.
   >
   > Bien cordialement,

### 6. Write it down (5 minutes, the same day)

In `docs/session-log.md`, five lines: when it started and ended; what people saw; the cause; what repaired it; what would stop it from happening again. **The repo is public: no name, no address, no screenshot, no copied log.** If a step of this page was wrong or missing, correct the page too.

## Undo a bad release

_Written 2027-01-01 from [Netlify's documentation](https://docs.netlify.com/deploy/manage-deploys/manage-deploys-overview/) (roadmap, R3). **Not rehearsed yet:** nothing is published, so no button below has been clicked. Nadim rehearses it once before the pilot (end of this section). Until then, treat the button names as approximate._

Think of a shop window: the previous display is still in the back room, and one click puts it back. **But the window and the stockroom are separate:** putting the old website back changes nothing in the database.

**1. Pause bookings first** if appointments could be wrong (« Pause new bookings », above).

**2. Did that release also change the database?** Look at its pull requests on GitHub: a file in `supabase/migrations/` means yes.

| | Do |
|---|---|
| **No** | Go to 3 |
| **Yes** | **Don't put the old website back before a developer (or Claude Code) has checked that it works with the new database.** If it does, go to 3. If not, stay paused and repair with a new migration |

**3. Put the previous website back**

1. Netlify › the site › **Deploys**. The list is newest first; the one online says « Published ».
2. Open the last one that worked, **from production** (not a « Deploy preview »), and click **Publish deploy**.
3. Success: it now says « Published ». Open the real address in a private window: the old version is there. A page already open must be reloaded.
4. The next production release would replace it. If Netlify is set to publish automatically, click **Lock to stop auto publishing** on the same page until the correction is ready. (We publish only on purpose, so it should already be off.)

**4. Come back** with « Come back », step 5 above, then correct the bug in a pull request as usual.

**The database is never rolled back by a button.** A correction is a new migration, tested in CI, sent the usual way. Restoring a backup is the last resort: everything booked or cancelled since is lost, and it is the school's and Nadim's decision.

### The rehearsal (once, before the pilot, by Nadim)
Before any student uses the site. It costs one more publish (15 credits out of 300).

1. Version A is online. Publish a version B with a small visible difference.
2. Start a timer and do step 3 above. **Goal: under 5 minutes** until A is back.
3. Check in Netlify that going back used no credit.
4. Publish B again if it is the one to keep. That may count as a new publish: look at the credits.
5. Write the time in `docs/session-log.md`, correct the button names here, and delete the « Not rehearsed yet » note.
