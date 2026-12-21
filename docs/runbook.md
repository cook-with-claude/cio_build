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
  - `send`: applies them. **Only on Nadim's word, and never while a Codex checkpoint on those migrations is pending.** A migration, once applied, is never edited: a change is a new migration.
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

## Sign-in: once per project (cio-dev, later production)

**When:** after the sign-in migration (`20261222000000_sign_in.sql`) is on that project (« Send to cio-dev », `send`), and only once Codex checkpoint #3 is handled. The migration refuses to run if the project already has accounts. Until these steps are done, **nobody** can sign in: every lock is closed by default.

**Order matters:** 1 → 2 → 3. Never do step 3 before step 2.

### 1. Google: a sign-in key for the app

Needs a Google Cloud project **inside the school's Google Workspace** (only then does « Interne » exist), so it waits for the CPF owner account. One key (« OAuth client ») per project: never the same one for cio-dev and production.

1. [Google Cloud console](https://console.cloud.google.com) › the CPF project › **Google Auth Platform** › **Audience** : **Internal** (« Interne »).
2. **Data access**: only `openid`, `email` and `profile` for sign-in.
3. **Clients** › **Create client** › type **Web application**. In « Authorized redirect URIs », one line only: `https://<project ref>.supabase.co/auth/v1/callback`.
4. Keep the client ID and the secret for step 3. Never paste the secret in a chat or a file.

### 2. The database: domain, counselor accounts, classes

Supabase › the project › **SQL Editor** › paste, **replace every example value**, **Run**. The real addresses are in `CLAUDE.local.md`. **On cio-dev: testers only, never the counselor's real addresses.**

```sql
begin;
-- The counselor accounts (lowercase), stored before their first sign-in.
insert into private.counselors (email) values
  ('conseillere.test@example.test'),
  ('bureau.test@example.test');
-- The school's domain, the one address that gets her e-mails (one of the lines
-- above), and who may sign in: true = the testers below only (cio-dev);
-- false = every account of the school (production). Never false on cio-dev.
insert into private.config (allowed_domain, counselor_notify_email, testers_only)
values ('example.test', 'conseillere.test@example.test', true);
-- cio-dev only: everyone allowed to try it, the test counselor accounts included.
insert into private.testers (email) values
  ('conseillere.test@example.test'),
  ('eleve.test1@example.test');
-- The classes students pick from: terminale, premiere or seconde.
insert into private.classes (name, level) values
  ('Terminale T', 'terminale'),
  ('Première T', 'premiere'),
  ('Seconde T', 'seconde');
-- Links the counselor accounts that have already signed in (none, the first time).
select * from private.link_counselors();
commit;
```

Success: the last result lists each counselor address with `linked = false`; it turns true by itself at that account's first sign-in. If an address is already linked, `account_name` says to whom. **Not her name? Stop and ask IT:** the address belonged to someone else before.

### 3. Supabase: open the Google door, and only that one

1. Supabase › **Authentication** › **Hooks** › « Before User Created » › type Postgres, schema `private`, function `before_user_created` › **enable**.
2. **Authentication** › **Sign In / Providers**: **Google** on, with the client ID and secret of step 1. **Everything else off**: Email, Phone, anonymous sign-ins, manual linking, passkeys, and MFA (authenticator app, phone). (« Allow new users to sign up » stays on: the hook decides who.)
3. **Authentication** › **URL Configuration**: the site's exact address, no `*` (cio-dev only: the Vercel preview addresses too).
4. Don't set a mail server (« SMTP ») in Supabase's sign-in settings: the app's e-mails go another way, and Supabase would use it to write to addresses anyone types.

(Supabase's audit table, which would copy each name and address at every sign-in, is kept empty by the database itself. Nothing to click.)

### 4. Check it (5 minutes; the sign-in button comes with M2)

- A tester's school account gets in, and lands on the student screen; a test counselor account on hers.
- A personal Gmail account is refused.
- cio-dev only: Supabase › **Logs** › **Auth**, after a tester's sign-in: do the lines show the person's name or address? Tell Claude (`docs/architecture.md`, 15).
- Before the pilot, on production: **one real student account and each counselor account** (does Google send the school's domain for all of them?).

### Corrections (SQL Editor; replace the example values)

| Situation | Line |
|---|---|
| A student picked the wrong class | `select private.assign_class((select id from public.profiles where email = 'eleve.test1@example.test'), 'Première T', private.now_local()::date);` |
| A new class in the list | `insert into private.classes (name, level) values ('Seconde U', 'seconde');` |
| A new counselor account | `insert into private.counselors (email) values ('nouvelle.test@example.test');` then `select * from private.link_counselors();` (this also clears the class that account may have picked) |
| A counselor account leaves | If it gets her e-mails, first name another one: `update private.config set counselor_notify_email = 'bureau.test@example.test';` Then `delete from private.counselors where email = 'conseillere.test@example.test';` **and** delete the account (next line), or it would become a student's |
| Delete an account | `delete from auth.users where email = 'eleve.test1@example.test';` **This also deletes its bookings.** It can sign in again and start fresh |
| « account_conflict » in the sign-in logs | IT gave an existing address to another person, or recreated someone's Google account. Check with IT. **First:** is the address in `private.counselors`? If the new person isn't a counselor, remove it from there (« A counselor account leaves »), or they would become one. Then delete the old account (line above) and have the person sign in again |
| IT renames a counselor's address | Nothing: the old one keeps working in the app. To switch to the new one: the lines of « A counselor account leaves », then « A new counselor account » |
| A tester who leaves (cio-dev) | `delete from private.testers where email = 'eleve.test1@example.test';` **and** delete the account: the list is only checked at the first sign-in |
