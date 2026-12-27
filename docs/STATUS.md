# Status: read this first

_Last updated: 2026-12-26. What is true now, on one screen; `/wrap-up` rewrites it. What was done: `docs/session-log.md`. Why: `docs/decisions.md`._

## Khaled: start here
**For Claude Code, when the person is Khaled** (git name `smoky`, GitHub `smoky0y`, or he says so): whatever he asks first (« what's next? », « what did Nadim leave for me? », or a task), tell him this **before anything else**, in plain language, then offer to guide him one step at a time. His own request comes right after if he prefers.
1. **Nadim asks him to set up his own Claude night shift** (05:00, counselor screens) **and to connect Codex to GitHub.** In short, why: Claude builds while he sleeps, he answers from his phone in the morning, and fewer reviews are pasted by hand. Everything is ready to paste: `docs/khaled-night-shift.md`.
2. **Then PR #73 is his to correct:** 16 points, at the end of `docs/reviews/2026-12-26-live-data.md`. Everything on screen waits for it.
3. PR #67, #68, #70 and #74 are merged: he updates his copies before working.

_Remove this part once both are done._

## Where we are
- **Phase 2, building the real V1. Milestone M1, sign-in and data** (`docs/roadmap.md`), almost finished: the database side is on `main` (tables and access rules, time rules, booking and cancelling, sign-in and roles, all the counselor's actions, sudden closures, what the students' screens read, the outbox and the timed job's first step), each part reviewed by Codex. Nothing on screen yet.
- **The proviseur gave his formal go** on 2026-12-18. Pilot: **second half of January 2027**; the school sets the launch date. Christmas break: 19 Dec → 3 Jan.
- **The demo is frozen** at https://cio-cpf.vercel.app (`demo-final`). Never delete that deployment in Vercel.
- **`cio-dev`** (development database, ref `mjouwweswljgunggnnjs`, fake data only) holds everything on `main` **except two migrations** (`20261224000000_student_reads.sql`, PR #60; `20261226000000_outbox_and_tick.sql`, PR #74), sent when Nadim asks. Nobody can sign in there yet: it needs its own Google key, separate from production's. The Supabase token that lets GitHub send migrations to it ends around 2027-03-20 (`docs/runbook.md`, first section). If « Keep cio-dev awake » turns red on GitHub, resume the project in the Supabase dashboard.
- **The school's accounts exist** (2026-12-25, CPF owner account): the production Supabase project `cio-prod` (Frankfurt, free plan, empty: no migrations sent, and the free plan pauses it after quiet days) and the Netlify site (free plan, empty, never published). Their addresses are in `CLAUDE.local.md`.
- **Never with real students before the e-mails exist (M4):** cancelling a whole day, and closing the school. Nobody would be told.

## The sections (`docs/sections.md`)

| Section | State | Next |
|---|---|---|
| `[0]` Foundation | step 3 is PR #73, being corrected by Khaled | step 4, sign-in: look approved (`docs/mockups/connexion.html`), waits for #73 |
| `[A]` Student screens | waits for `[0]` | the week and booking a time |
| `[B]` Counselor screens | Khaled; waits for `[0]` | her grid (plan: `docs/counselor-screens.md`) |
| `[C]` Jobs and e-mails | free (step 1 merged, PR #74) | step 2, each action puts its e-mail in the outbox; `cancel_booking` and `cancel_my_booking` take back a queued confirmation, with the outbox checked in race 6 (`docs/reviews/2026-12-26-outbox-and-tick.md`) |

**One database pull request at a time:** `[C]` step 2 first, then Claude's small one for her screens (closed days, server clock, appointments a closure cancelled; Codex checkpoint; `docs/counselor-screens.md`, section 0).

## Open pull requests
- **PR #73** (Khaled, `[0]` step 3: the connection to the database): **don't merge or build on it.** Codex #4 found real problems, all checked (`docs/reviews/2026-12-26-live-data.md`). The list of corrections is at the end of that file.
- **PR #48** (docs: readiness proposals before real students): Nadim reads it and says which to keep.
- **PR #55** (Dependabot, build tools).

## Next, for Nadim
1. Khaled sets up his night shift and corrects PR #73 (above); if GitHub asks, approve the Codex app for this repo only. Sign-in waits for #73.
2. Say who fixes the three double-click bugs left (below): Khaled or Claude.
3. On claude.ai, for the « CIO build » project: check that the superpowers plugin is off (the new texts are installed).
4. Look at the two counselor mockups (`docs/mockups/ajouter-rendez-vous.html`, `annuler-journee.html`): A or B for each. Before `[B]` step 4.
5. Two-step sign-in (2FA) on your Supabase account; Khaled on his accounts too.
6. Give the Monday of one Q1 week of 2026-2027, and ask the school whether Q1/Q2 keep alternating through holidays. Only « Compatible » waits for it, and it is optional in the pilot.
7. When IT answers (table below): put the Google key into `cio-prod` (`docs/runbook.md`, « Sign-in »), and add the subdomain to the Netlify site. Still to tell IT: resetting the owner account's password stops the app's e-mails once they are connected.
8. **Khaled tested the Codex reviews and proposes options: tell Nadim, and ask for an answer.** `docs/options-khaled-found.md` (his proposal, not a decision).

## Not to forget when building
- **Before the pilot, three double-click bugs left on the counselor's side** (found reviewing PR #67): double-clicking a request in the calendar can accept it; double-clicking « Fermer toute la journée » opens the whole day; Enter twice on « Annuler » cancels the appointment. One small pull request after #67.
- **Before the pilot:** test on `cio-dev` that pausing the project really closes the app (`docs/runbook.md`, « Cut all access »).
- **M3:** disable her buttons while the server answers: the double-click protection only lasts half a second.
- **M2:** signed out after 30 days without opening the app, built before any real booking can be read.
- **Any time, small:** the « 60 taps in a row » test of `45_student_reads` counts 50 ids but not which ones stay; check that the newest do (review of PR #60).
- **M4b:** the 10-minute calendar question for the counselor (Q13, `docs/architecture.md`).

## Waiting on the school

| Question | Who answers | What it blocks |
|---|---|---|
| The production Google key (client ID and secret; IT has the project ID and redirect address since 2026-12-25). Ask too for a second key for `cio-dev` | IT | Any sign-in |
| The subdomain's DNS line (IT has the Netlify address since 2026-12-25), and the `DNS.pdf` IT mentioned but never attached | IT | The live address |
| The app's name and logo: Nadim proposes « RDV-CIO »; what IT received is provisional | CPF | Nothing before the pilot |
| Which counselor addresses are real sign-in accounts, who else can open the shared CIO mailboxes, and 2 or 3 fictitious test accounts | IT | The sign-in tests on `cio-dev`, then the pilot |
| Will the school pay for Supabase Pro (backups, no pausing)? IT is asking Supabase | Administration / IT | Backups before the launch. The pilot runs on the free plan, which can pause and has no backups, against choice 12 in `docs/architecture.md`: Nadim settles it before M5. Once yes: `docs/supabase-pro-checklist.md` |
| A simplified version in January: a small group for a week, then the whole lycée? | Administration | The pilot date |
| Who can open the production dashboard, now that the builders maintain the app after June 2027 (Q8)? | Nadim + school | Nothing before the pilot |
