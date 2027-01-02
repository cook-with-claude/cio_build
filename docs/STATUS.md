# Status: read this first

_Last updated: 2027-01-02. What is true now, on one screen; `/wrap-up` rewrites it. What was done: `docs/session-log.md`. Why: `docs/decisions.md`._

## Khaled: start here
**For Claude Code, when the person is Khaled** (git name `smoky`, GitHub `smoky0y`, or he says so): before anything else, once per session, tell him that sign-in is merged, so his section, the counselor screens, can start, and offer to start on step 1. If he asked for something else, do it right after. Check on GitHub that the steps below are still open, and skip what is done.

**Then show him the whole picture below, all three parts, short,** also when he only asks « what's for me to do? ». There is a lot, so say first that only the two steps below are his to do now. After that, one step at a time: explain it, wait for his answer, then the next.

### 1. What he has to do, in this order
1. **Read the new rule on merging** (`docs/morning-brief.md`, « One yes, or both »): building what is already in the plan needs one yes, his or Nadim's. Big new decisions still need both. If he disagrees, he tells Nadim.
2. **The test of the Codex reviews in the cloud, PR #86,** his own idea. Guide him through `docs/test-scheduled-codex.md` on that branch, one step at a time, with the proof of each step, on the next pull request that needs a Codex review (no longer #79). Step 1 takes a few minutes: which effort levels ChatGPT shows for GPT-6.3 Astra. If it is only Light or Medium, he posts it and stops there: that is a result too.

### 2. What changed since 30 December
- **Merged:** #73 (the connection to the database), #79 (each action puts its e-mail in the outbox), #91 (Ctrl + click makes a slot « Temps protégé »), #99 (sign-in). On #79, #91 and #99, Nadim's yes was enough, by the new rule.
- **Codex checkpoints are run by Claude Code from the PC's terminal** (`docs/codex-review.md`, « How »). A review on GitHub still never counts, until the test above is done.
- **On his section:** both mockups are chosen, version A (« Ajouter un rendez-vous », « Annuler les rendez-vous de la journée »); a list of comfort features waits in `docs/roadmap.md`, Parked. The choices: `docs/decisions.md`, 2026-12-30.

### 3. What comes after, so he sees where it leads
- **His section can start:** her grid first. The plan is ready: `docs/counselor-screens.md`. His night shift takes one step a night by itself.
- **Small ones, for whoever is free:** the small pull request with Nadim's answers on #73 (« Liste provisoire », the 50-minute sentence), then the version check in the database (two tabs or two devices, its own Codex checkpoint).
- **When he has five minutes:** two-step sign-in (2FA) on his accounts, and Supabase's two skills for Codex if he hasn't installed them (`docs/codex-review.md`, « Codex setup »).

_Remove this part once the two steps of « What he has to do » are done._

## Where we are
- **Phase 2, building the real V1. Milestone M1, sign-in and data** (`docs/roadmap.md`), almost finished: the database side is on `main` (tables and access rules, time rules, booking and cancelling, sign-in and roles, all the counselor's actions, sudden closures, what the students' screens read, the outbox and the timed job's first step, each action's e-mail put in the outbox), each part reviewed by Codex. Sign-in is on `main` too; the student and counselor screens behind it are still empty.
- **The proviseur gave his formal go** on 2026-12-18. Pilot: **second half of January 2027**; the school sets the launch date. Christmas break: 19 Dec → 3 Jan.
- **The demo is frozen** at https://cio-cpf.vercel.app (`demo-final`). Never delete that deployment in Vercel.
- **`cio-dev`** (development database, ref `mjouwweswljgunggnnjs`, fake data only) holds the migrations of `main` up to 2026-12-30. **Not sent yet:** `20261227000000_action_emails.sql` (PR #79); Nadim's click. Nobody can sign in there yet: it needs its own Google key, separate from production's. The Supabase token that lets GitHub send migrations to it was replaced on 2026-12-30 and works; renew it by 2027-03-22 (`docs/runbook.md`, first section). If « Keep cio-dev awake » turns red on GitHub, resume the project in the Supabase dashboard.
- **The school's accounts exist** (2026-12-25, CPF owner account): the production Supabase project `cio-prod` (Frankfurt, free plan, empty: no migrations sent, and the free plan pauses it after quiet days) and the Netlify site (free plan, empty, never published). Their addresses are in `CLAUDE.local.md`.
- **Never with real students before the e-mails exist (M4):** cancelling a whole day, and closing the school. Nobody would be told.

## The sections (`docs/sections.md`)

| Section | State | Next |
|---|---|---|
| `[0]` Foundation | steps 3 and 4 merged (PR #73, sign-in PR #99) | the sign-out after 30 days, its own database pull request: a live build is refused on Netlify until then |
| `[A]` Student screens | free | the week and booking a time |
| `[B]` Counselor screens | Khaled; free. Double-click bugs fixed (PR #90); both mockups chosen, version A | her grid (plan: `docs/counselor-screens.md`), then the comfort list (`docs/roadmap.md`, Parked) |
| `[C]` Jobs and e-mails | free (steps 1 and 2 merged, PR #74 and #79) | step 3, sending, with a fake sender until the school's mailbox exists |

**One database pull request at a time.** Waiting: the sign-out after 30 days, the version check, and Claude's small one for her screens (closed days, server clock, appointments a closure cancelled; Codex checkpoint; `docs/counselor-screens.md`, section 0).

## Open pull requests
- **PR #86** (docs: test of the Codex reviews in the cloud): Khaled follows its steps.

## Next, for Nadim
1. Khaled does the test in PR #86 (above). Send the new migration to `cio-dev` (`docs/runbook.md`).
2. **Codex checkpoints: run by Claude Code on a PC only,** until that test is finished; a review on GitHub never counts (`docs/codex-review.md`).
3. The school is working on Supabase Pro (IT). Once yes: `docs/supabase-pro-checklist.md`.
4. By Monday 2027-03-22: renew the Supabase token (`docs/runbook.md`, first section); a reminder is in Nadim's calendar.
5. Two-step sign-in (2FA) on your Supabase account; Khaled on his accounts too.
6. Give the Monday of one Q1 week of 2026-2027, and ask the school whether Q1/Q2 keep alternating through holidays. Only « Compatible » waits for it, and it is optional in the pilot.
7. IT hasn't answered about the DNS yet, probably on holiday: Nadim sends the next message once they do. When IT answers (table below): put the Google key into `cio-prod` (`docs/runbook.md`, « Sign-in »), and add the subdomain to the Netlify site. Still to tell IT: resetting the owner account's password stops the app's e-mails once they are connected.
8. **Khaled tested the Codex reviews and proposes options: tell Nadim, and ask for an answer.** `docs/options-khaled-found.md` (his proposal, not a decision).

## Not to forget when building
- **Before moving to Supabase Pro:** write and test another way to cut all access. The pause button exists only on the free plan (`docs/runbook.md`, « Cut all access »).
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
| Will the school pay for Supabase Pro (backups, no pausing)? IT is asking Supabase | Administration / IT | Backups before the pilot. Nadim wants it before the pilot (2026-12-30): the free plan can pause and has no backups. Once yes: `docs/supabase-pro-checklist.md` |
| A simplified version in January: a small group for a week, then the whole lycée? | Administration | The pilot date |
| Who can open the production dashboard, now that the builders maintain the app after June 2027 (Q8)? | Nadim + school | Nothing before the pilot |
