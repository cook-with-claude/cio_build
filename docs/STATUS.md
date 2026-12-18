# Status: read this first

_Last updated: 2026-12-18 (the proviseur's go, the counselor's answers; M1 database setup merged). Rewrite this page at the end of every session (`/wrap-up`). Keep it under one screen._

## Where we are
- **2026-12-18: the proviseur gave his formal go** (start as soon as possible), and **the counselor answered the rules e-mail** (`docs/decisions.md`, 2026-12-18). Two answers change the design: approval mode now **accepts** an unanswered request at the cutoff (she can refuse it afterwards), and the cutoff hour becomes **13:35**. The design is updated for all her answers, including the new **longer appointment** (two slots, 50 min). **Codex checkpoint (#2 + #4) on these design changes is pending. Hold (night shift included): don't build the tables, the time functions or the approval logic until its findings are handled.** The `supabase/` setup and the reference-data generator are not affected.
- **Phase 2: building the real V1.** **M0 done** (2026-12-08; the Netlify site moved to M5). Current milestone: **M1, Sign-in and data** (`docs/roadmap.md`).
- Demo frozen: https://cio-cpf.vercel.app serves the build of the `demo-final` commit itself (`4e4e5f4`, set 2026-12-03); Vercel deploys from `main` are off (`vercel.json`). Never delete that deployment in the Vercel dashboard.
- Claude Code setup committed and merged (PR #7, CI green).
- **`main` is protected** (2026-12-05): only through a pull request with green CI and up to date with `main`; no force-push. The `demo-final` tag is frozen by a ruleset. CodeQL scans weekly and on each push.
- **Technical design merged** (PR #14, 2026-12-04): `docs/architecture.md`. Codex checkpoint #1 done and handled; all choices and questions answered by Nadim.
- **Use Node 24** (pinned 2026-12-05 in `.nvmrc`; CI, Netlify and Vercel use it): Khaled, check with `node -v`.
- **Quality audit done** (session 25): new items approved for M2 (help screen for apps' built-in browsers) and M5 ("app stopped" alarm, maintenance switch, outage plan); Node 24 pinned; **minimum pilot** written in `docs/roadmap.md` (target moved to the second half of January 2027 by Nadim on 2026-12-17).
- **Development Supabase project created** (Nadim's order, 2026-12-04): `cio-dev`, ref `mjouwweswljgunggnnjs`, Frankfurt (eu-central-1), free plan, in Nadim's personal Supabase org (his `goalzone` project paused to make room). **Fake data only, ever.** The production project will be separate, under a CPF account (IT question 1).
- **None of the real app is built yet**: the dev database is empty (the local and CI test database is set up, with no tables yet); no sign-in, no e-mails. No Netlify site (now an M5 item). 179 unit tests on the demo code: all pass on Nadim's PC; 1 (the real Pronote PDF sample, kept only on Nadim's PC) is skipped elsewhere, e.g. Khaled's PC and CI.
- **Khaled's review merged** (PR #19) and **Nadim's decisions on it recorded** (session 27, `docs/decisions.md` 2026-12-08): « Déplacer » out of the pilot (not finished: it moves blindly); approval mode **in** the pilot (decided later the same day); new « Annuler les rendez-vous de la journée » + one-line closure command; her e-mails to one address; her addresses stored before her first sign-in; bookings read through server functions; pilot e-mails and success measures. **The pilot is open to every CPF account** (Nadim, 2026-12-08), so it waits on IT's class answer, or on option c for the pilot only.
- **Codex reviewed those decisions** (extra review asked by Nadim, `docs/reviews/2026-12-08-architecture-decisions.md`): 6 blocking + 6 should-fix, all real, all fixed in `docs/architecture.md` (session 27, PR #21). Then Nadim made her « Liste définitive » e-mail required in the pilot (rule 4) and confirmed Codex's two questions. Mostly: whole-day cancellations made safe against a booking at the same moment, retries, a closure in the 5 minutes before her list, the year-end run, her notification address limited to her accounts.
- **« Ajouter un rendez-vous » added to V1 and the pilot** (Nadim, session 28): when she gives a student a time in person, she records it (name optional), and nobody can book it online. Walk-ins stay possible after the launch too. Written into the scope, rule 2 and the design; built in M1 (server) and M3 (screen, look approved by Nadim first).
- **Local lint and the local database are blocked on Nadim's PC** by Windows Smart App Control (it blocks oxlint's native file, and the Supabase CLI's `supabase.exe`: checked 2026-12-18, `npm install` itself works). CI runs lint and the database tests on every push, and the night shift runs them in the cloud; nothing to change. Khaled can run `npm run test:db` on his PC.

## Next tasks, in order
0. **Nadim:** invite Khaled to `cio-dev` (Supabase dashboard → Organization settings → Team → Invite, role Developer) and to the Vercel team (`CLAUDE.local.md` sent, 2026-12-08).
1. **IT answered (2026-12-17).** Follow-ups: get access to the CPF owner account; then create the Netlify site with it (no publish, so no credits) and send IT its `….netlify.app` name (Step 1 of IT's `DNS.pdf`); tell IT that resetting the sending mailbox's password stops the app's e-mails. `docs/v1-scope.md` and `docs/roadmap.md` updated (Nadim's order); the Netlify site is now an M1 item.
2. ~~Prepare the questions for IT and the administration~~ (done; the draft covers the blockers below, plus: Supabase Pro also stops the production database from pausing; a CPF mailbox for e-mails if the Gmail option is chosen; production dashboard for IT only (Q8, decided); which counselor addresses are real sign-in accounts and who else can open the shared CIO mailboxes; 2–3 fictitious test accounts on the CPF domain; checking that private booking events in her work calendar show only « Occupé » to others). Q13's 10-minute question goes to the counselor when Calendar work starts (M4b).
3. **M1 started (night shift, 2026-12-18):** `.env.example`, `supabase/` folder, Supabase CLI 3.7.0 and CI database tests are **merged** (PR #33, 2026-12-18). Next: the reference-data generator (calendar, topics, bell grid → a migration), then tables and access rules (Codex #2; **on hold** until Codex has reviewed the 2026-12-18 design changes, see above), then the new cutoff + same-week rule in JS and SQL with shared examples (Codex #4; was task 4), then sign-in and roles (Codex #3). The development project exists (`cio-dev`; it pauses after 7 quiet days, e.g. over Christmas: resume it in the Supabase dashboard).

## Blockers: waiting on the school
**IT answered on 2026-12-17** (`docs/decisions.md`): Europe (Frankfurt), « Interne » with the calendar-write and Gmail-send permissions, a CPF sending mailbox, students pick their class for the pilot, subdomain `rdv-beyrouth.cpf.edu.lb`, one CPF owner account. Still waiting:

| Question | Who answers | What it blocks |
|---|---|---|
| Access to the CPF owner account (who holds the password; address in `CLAUDE.local.md`) | IT | Creating the production Supabase project, the Netlify site (IT needs its `….netlify.app` name to create the subdomain) and the Google Cloud project |
| Will the school pay for Supabase Pro (backups, and no pausing)? IT is asking Supabase | Administration / IT | Backups before launch (the pilot runs on the free plan) |
| A simplified version in January: small group for a week, then the whole lycée? | Administration | The pilot date |
| Production dashboard access, now that the builders maintain the app after June 2027 (Q8) | Nadim + school | Not blocking before the pilot |
| Codex review of the 2026-12-18 design changes (auto-accept, 13:35, 7:45 protected, longer appointments; `docs/codex-review.md`) | Nadim or Khaled runs Codex | The tables (Codex #2) and the time functions (Codex #4) |

Building on a **development** database with fake data can start before these are answered.

## Calendar
- Christmas break: **19 Dec 2026 → 3 Jan 2027** (no school). About 12 school days before it.
- Pilot: **second half of January 2027** (Nadim, 2026-12-17). Launch date: set by the school.
