# Status: read this first

_Last updated: 2026-12-25. What is true now, on one screen; `/wrap-up` rewrites it. What was done: `docs/session-log.md`. Why: `docs/decisions.md`._

## Where we are
- **Phase 2, building the real V1. Milestone M1, sign-in and data** (`docs/roadmap.md`), almost finished: the database side is on `main` (tables and access rules, time rules, booking and cancelling, sign-in and roles, all the counselor's actions, sudden closures, what the students' screens read), each part reviewed by Codex. Nothing on screen yet.
- **The proviseur gave his formal go** on 2026-12-18. Pilot: **second half of January 2027**; the school sets the launch date. Christmas break: 19 Dec → 3 Jan.
- **The demo is frozen** at https://cio-cpf.vercel.app (`demo-final`). Never delete that deployment in Vercel.
- **`cio-dev`** (development database, ref `mjouwweswljgunggnnjs`, fake data only) holds everything on `main` **except PR #60's migration** (`20261224000000_student_reads.sql`), sent when Nadim asks. Nobody can sign in there yet: it needs its own Google key, separate from production's. The Supabase token that lets GitHub send migrations to it ends around 2027-03-20 (`docs/runbook.md`, first section). If « Keep cio-dev awake » turns red on GitHub, resume the project in the Supabase dashboard.
- **The school's accounts exist** (2026-12-25, CPF owner account): the production Supabase project `cio-prod` (Frankfurt, free plan, empty: no migrations sent, and the free plan pauses it after quiet days) and the Netlify site (free plan, empty, never published). Their addresses are in `CLAUDE.local.md`.
- **Never with real students before the e-mails exist (M4):** cancelling a whole day, and closing the school. Nobody would be told.

## The sections (`docs/sections.md`)

| Section | State | Next |
|---|---|---|
| `[0]` Foundation | free (steps 1 and 2 merged, PR #65 and #69) | step 3, the connection to the database and one store file per side |
| `[A]` Student screens | waits for `[0]` | the week and booking a time |
| `[B]` Counselor screens | waits for `[0]`; Khaled, to confirm with him | her grid |
| `[C]` Jobs and e-mails | free (PR #60 merged) | step 1, the outbox and the timed job |

## Open pull requests
- **PR #67** (Khaled: a double-click no longer answers the next request or cancels an appointment): reviewed, nothing blocking; Nadim tries it (a double tap on « Annuler » on a real iPhone included), then merges.
- **PR #68** (Khaled, draft: the counselor's guide, outage plan and mockups; conflicts with `main`) and **PR #70** (Khaled, draft: plans of the next steps, sign-in mockups, the 12 e-mail texts; its plans predate the final PR #60). Not reviewed yet.
- **PR #48** (docs: readiness proposals before real students): Nadim reads it and says which to keep.
- **PR #55** (Dependabot, build tools).

## Next, for Nadim
1. Answer Khaled (PR #68): are 50-minute appointments in the pilot, and must the « Liste définitive » on screen match the e-mail exactly?
2. Try PR #67 and merge it. Then say who fixes the three similar bugs left (below): Khaled or Claude.
3. On claude.ai, for the « CIO build » project: turn the superpowers plugin off, paste the new project instructions and night shift prompt, set the models (`docs/cloud-project.md`). Until then, the night shift runs on the old texts.
4. Confirm with Khaled that he takes the counselor screens.
5. Two-step sign-in (2FA) on your Supabase account; Khaled on his accounts too.
6. Give the Monday of one Q1 week of 2026-2027, and ask the school whether Q1/Q2 keep alternating through holidays. Only « Compatible » waits for it, and it is optional in the pilot.
7. When IT answers (table below): put the Google key into `cio-prod` (`docs/runbook.md`, « Sign-in »), and add the subdomain to the Netlify site. Still to tell IT: resetting the owner account's password stops the app's e-mails once they are connected.

## Not to forget when building
- **Before the pilot, three double-click bugs left on the counselor's side** (found reviewing PR #67): double-clicking a request in the calendar can accept it; double-clicking « Fermer toute la journée » opens the whole day; Enter twice on « Annuler » cancels the appointment. One small pull request after #67.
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
