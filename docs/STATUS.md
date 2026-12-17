# Status: read this first

_Last updated: 2026-12-08 (session 28). Rewrite this page at the end of every session (`/wrap-up`). Keep it under one screen._

## Where we are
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
- **Local lint is blocked on Nadim's PC** by Windows Smart App Control (it blocks oxlint's native file). CI runs lint on every push; nothing to change unless Nadim wants to run it locally.

## Next tasks, in order
0. **Nadim:** invite Khaled to `cio-dev` (Supabase dashboard → Organization settings → Team → Invite, role Developer) and to the Vercel team (`CLAUDE.local.md` sent, 2026-12-08). **Add to the IT message:** if they can't say soon where the class comes from, may students pick their class themselves, for the pilot only? (Nadim's fallback, 2026-12-08: only with IT's permission.)
1. **IT message: on hold until the administration answers** the 2 Dec e-mail and dossiers (Nadim, 2026-12-05). Draft updated 2026-12-05 (kept outside the repo; path in `CLAUDE.local.md`); copy the CPE when sent. If no answer from the administration by **Thu 10 Dec**, a short reminder to the CPE. When it goes out, say plainly that each week of delay on the answers is a week off the pilot; if the pilot uses a volunteer list, add a line about it; and tell IT that resetting the sending mailbox's password would stop the app's e-mails (Gmail option).
2. ~~Prepare the questions for IT and the administration~~ (done; the draft covers the blockers below, plus: Supabase Pro also stops the production database from pausing; a CPF mailbox for e-mails if the Gmail option is chosen; production dashboard for IT only (Q8, decided); which counselor addresses are real sign-in accounts and who else can open the shared CIO mailboxes; 2–3 fictitious test accounts on the CPF domain; checking that private booking events in her work calendar show only « Occupé » to others). Q13's 10-minute question goes to the counselor when Calendar work starts (M4b).
3. **M1 started (night shift, 2026-12-18):** `.env.example`, `supabase/` folder, Supabase CLI 3.7.0 and CI database tests are in a pull request (branch `claude/project-thread-flqhcd`, waiting for Nadim's merge). Next: the reference-data generator (calendar, topics, bell grid → a migration), then tables and access rules (Codex #2), then the new cutoff + same-week rule in JS and SQL with shared examples (Codex #4; was task 4), then sign-in and roles (Codex #3). The development project exists (`cio-dev`; it pauses after 7 quiet days, e.g. over Christmas: resume it in the Supabase dashboard).

## Blockers: waiting on the school
| Question | Who answers | What it blocks |
|---|---|---|
| The Lebanese/European data rule: where may the data be stored? | Administration / IT | Creating the **production** Supabase project (its region can't be changed later) |
| Where do each student's name, class and level come from without a list? How do we keep staff accounts from booking? | IT (contact in `CLAUDE.local.md`) | Topic list per level, the Terminale rule, the counselor's view of who booked |
| Which CPF address owns the accounts (Supabase, Netlify, Google Cloud, e-mail)? | IT | Creating the real accounts |
| Subdomain name (« orientation » was rejected) | Administration | Final URL and the Google sign-in setup for production |
| Mark the app « Interne » in the CPF Google Workspace | IT | Google sign-in lock, Google Calendar read + write, Gmail sending |
| Will the school pay for Supabase Pro (backups, and no pausing)? If not, Supabase on CPF servers? | Administration | Backups and a reliable production database before launch |
| After June 2027: we keep maintaining, or full handover? | Administration | Not blocking; shapes the handover docs |
| The rules e-mail (**sent by Nadim after the 2026-12-02 meeting, waiting for her reply**): weekend lists, same-week rule, Calendar read + write, cancelling, her feedback after trying the demo | The counselor | The time logic and the Calendar work |

Building on a **development** database with fake data can start before these are answered.

## Calendar
- Christmas break: **19 Dec 2026 → 3 Jan 2027** (no school). About 12 school days before it.
- Pilot: **second half of January 2027** (Nadim, 2026-12-17). Launch date: set by the school.
