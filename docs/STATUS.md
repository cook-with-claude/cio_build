# Status: read this first

_Last updated: 2026-12-30. What is true now, on one screen; `/wrap-up` rewrites it. What was done: `docs/session-log.md`. Why: `docs/decisions.md`._

## Khaled: start here
**For Claude Code, when the person is Khaled** (git name `smoky`, GitHub `smoky0y`, or he says so): whatever he says first, even « hi », give him Nadim's message below **before anything else**, once per session. Then offer to start on step 1 straight away. If he asked for something else, do it right after.

**How to say it:** like a friend giving him a push: energetic, warm, a bit of pressure, never a reproach. First work out how long he has been away: the time since the last thing he did himself on GitHub (a commit, a merge, a verdict or a comment; the automatic night shift comments don't count). Say the real number. If it is less than a day, leave that sentence out. Check on GitHub that the steps below are still open, and skip what is done.

> Come on, Khaled, time to work! You've been away from this project for {how long}. And Nadim tells me you've been using Claude and Claude Code all along, just not for this project!
>
> Nadim needs your help. He's been working on this project, and he needs your support right now. Getting Codex into our workflow now will make everything easier later: it catches what we miss, so we can move faster and build something better. And we need to get moving: there's only 1 week left, and the pilot starts in January, soon after we're back at school.
>
> Come on, Khaled, hop on. Zerg it. You got it, bud.

**What he has to do, in this order:**
1. **His verdict on PR #73** (the connection to the database). Nadim has answered; only Khaled's answer is missing, and sign-in and every screen wait for it. Explain the pull request in a few plain sentences, then ask him: « 73 yes », or « 73 no » and why. The verdict is his: the push is to answer, not to say yes. Record it and act on it as `docs/morning-brief.md` says. Before midnight is best: the night shift can then start on sign-in.
2. **The test of the Codex reviews in the cloud, PR #86.** Guide him through `docs/test-scheduled-codex.md` on that branch, one step at a time. PR #79 (the e-mails) waits for it.
3. **His verdict on PR #91** (Ctrl + click makes a slot « Temps protégé »). Quick: it can go right after step 1.

_Remove this part once all three are done._

## Where we are
- **Phase 2, building the real V1. Milestone M1, sign-in and data** (`docs/roadmap.md`), almost finished: the database side is on `main` (tables and access rules, time rules, booking and cancelling, sign-in and roles, all the counselor's actions, sudden closures, what the students' screens read, the outbox and the timed job's first step), each part reviewed by Codex. Nothing on screen yet.
- **The proviseur gave his formal go** on 2026-12-18. Pilot: **second half of January 2027**; the school sets the launch date. Christmas break: 19 Dec → 3 Jan.
- **The demo is frozen** at https://cio-cpf.vercel.app (`demo-final`). Never delete that deployment in Vercel.
- **`cio-dev`** (development database, ref `mjouwweswljgunggnnjs`, fake data only) holds every migration on `main` (the last two sent on 2026-12-30, checked: it matches the repo). Nobody can sign in there yet: it needs its own Google key, separate from production's. The Supabase token that lets GitHub send migrations to it was replaced on 2026-12-30 and works; renew it by 2027-03-22 (`docs/runbook.md`, first section). If « Keep cio-dev awake » turns red on GitHub, resume the project in the Supabase dashboard.
- **The school's accounts exist** (2026-12-25, CPF owner account): the production Supabase project `cio-prod` (Frankfurt, free plan, empty: no migrations sent, and the free plan pauses it after quiet days) and the Netlify site (free plan, empty, never published). Their addresses are in `CLAUDE.local.md`.
- **Never with real students before the e-mails exist (M4):** cancelling a whole day, and closing the school. Nobody would be told.

## The sections (`docs/sections.md`)

| Section | State | Next |
|---|---|---|
| `[0]` Foundation | step 3 is PR #73, corrected; waits for Khaled's verdict | step 4, sign-in: look approved (`docs/mockups/connexion.html`), waits for #73 |
| `[A]` Student screens | waits for `[0]` | the week and booking a time |
| `[B]` Counselor screens | Khaled; waits for `[0]`. Double-click bugs fixed (PR #90); both mockups chosen, version A | her grid (plan: `docs/counselor-screens.md`), then the comfort list (`docs/roadmap.md`, Parked) |
| `[C]` Jobs and e-mails | free (step 1 merged, PR #74) | step 2, each action puts its e-mail in the outbox; `cancel_booking` and `cancel_my_booking` take back a queued confirmation, with the outbox checked in race 6 (`docs/reviews/2026-12-26-outbox-and-tick.md`) |

**One database pull request at a time:** `[C]` step 2 first, then Claude's small one for her screens (closed days, server clock, appointments a closure cancelled; Codex checkpoint; `docs/counselor-screens.md`, section 0).

## Open pull requests
- **PR #73** (Khaled, `[0]` step 3: the connection to the database): corrected, Codex checkpoint #4 closed by Nadim on 2026-12-29. **Ready for verdicts:** Khaled's is missing. Don't build on it before it is merged.
- **PR #79** (`[C]` step 2, each action puts its e-mail in the outbox): don't merge or correct it before the test in PR #86 is finished.
- **PR #86** (docs: test of the Codex reviews in the cloud): Khaled follows its steps.
- **PR #48** (docs: readiness proposals before real students): Nadim reads it and says which to keep.
- **PR #91** (`[B]`, Ctrl + click makes a slot « Temps protégé », the key chosen in « Réglages »): green, **ready for verdicts:** Khaled's is missing. No reviewer has read its last part, the choice of key: `code-reviewer` before merging.
- **PR #87** (Dependabot, 6 small updates).

## Next, for Nadim
1. Khaled gives his verdicts on PR #73 and #91, and does the test in PR #86 (above). Sign-in waits for #73.
2. **Codex checkpoints: by hand on a PC only,** until that test is finished; a review on GitHub never counts (`docs/codex-review.md`).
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
