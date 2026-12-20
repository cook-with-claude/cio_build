# Runbook

_Step-by-step procedures that someone runs by hand, with the exact clicks. Real addresses and secrets never go in this file (public repo): they are typed in at the moment, per environment. More sections come with M1 (counselor accounts, `private.config`) and M5 (production)._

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
