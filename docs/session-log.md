# Session log

**How to use it:** at the start of a session, read the newest entry (and `docs/STATUS.md`). At the end, add a new entry at the top using the template at the bottom. Sessions 1–20 (the demo phase) are in `docs/archive/session-log-demo.md`.

---

## 2026-12-30 · Session 47: double-clicks fixed, mockups chosen, `cio-dev` up to date

**Who:** Nadim + Claude Code (local)

**Goal:** clear what waited for Nadim, and get Khaled back on the project.

**Done**
- **PR #90 merged:** the last double-click bugs on the counselor's side (a request accepted by accident, a whole day opened by accident, an appointment cancelled by pressing Enter twice, clicks going through a closing window). Each one reproduced before and gone after, in Chromium, laptop and phone sizes.
- **PR #92 merged:** version A for both counselor mockups; the comfort list for her and the students, and the first-time tour, are parked.
- **PR #93 merged, and a new Supabase token:** the old one was refused since 28 December, probably because the form proposes 7 days. The new one stops on 2027-03-30.
- **`cio-dev`:** the last two migrations sent (`student_reads`, `outbox_and_tick`); the comparison says it matches the repo.
- **PR #94 merged:** a Codex review on GitHub never counts until the cloud test is done.
- **PR #88 and #89 merged:** Nadim's message for Khaled, in `docs/STATUS.md`.
- **PR #91 open:** Ctrl + click makes a slot « Temps protégé », and she can choose the key. Ready for verdicts.

**Decisions:** `docs/decisions.md`, 2026-12-30.

**Known issues / notes**
- `code-reviewer` read the first two commits of PR #90 and the first of PR #91, not the last commit of each (the closing windows; the choice of key). `qa-tester` was not run on either.
- Not tried on a real phone, a Mac, Safari or Firefox.
- PR #76 to #78 and #81 to #85 (26 to 28 December: the private-names check, the review and verdict rules, the Codex model and prompts) had no entry here; each pull request's description says what it did.

---

## 2026-12-26 · Session 46: PR #67, #74, #70 and #68 merged, Codex on #73 and #74

**Who:** Nadim + Claude Code (local)

**Goal:** clear the open pull requests, so that the next steps can start.

**Done**
- **PR #67 merged** (double-click; Nadim tried it on an iPhone), **PR #74** (the outbox and the timed job), **PR #70** (plans, e-mail texts, sign-in look), **PR #68** (counselor plan, guide, outage plan, mockups).
- **Codex #5 and #4 on #74:** nothing blocking; one race test added. **Codex #4 on #73:** six blocking findings, all replayed and true (one is small). Khaled corrects them. Both answers are in `docs/reviews/`.
- **Review of #68, corrected before merging:** the outage plan now cuts all access when names leak (a pause on bookings leaves them visible) and has a second message for the counselor; the plan follows the decisions of 26 December; the « Ajouter un rendez-vous » mockup locks its fields after a lost connection.

**Decisions:** `docs/decisions.md`, 2026-12-26.

**Known issues / notes**
- Nobody has tested yet that pausing the Supabase project closes the app, and it only exists on the free plan.
- Nothing was sent to `cio-dev`.

---

## 2026-12-25 · Session 45: PR #60 and PR #69 merged

**Who:** Nadim + Claude Code (local)

**Goal:** unblock sections `[0]` and `[C]`.

**Done**
- **PR #60 merged** (what the students' screens read, and their timetable), Codex #4's findings handled. A follow-up `code-reviewer` on the fixes: nothing blocking; its two small points are in `docs/STATUS.md` and `docs/architecture.md` 8.4. Not sent to `cio-dev`.
- **PR #69 merged** (Khaled: the student and counselor sides are split). Checked: tests, lint, build, CI, and each button of the opening screens pressed in the old and new app, both roles, phone and laptop: 148 comparisons, no difference.

**Decisions** (also in `docs/decisions.md`)
- The timetable tap ids join the list of stored data (`docs/rules.md`, rule 2).

**Known issues / notes**
- PR #69 was compared in Chrome only, in the light theme (Khaled compared the dark one too). `code-reviewer` had not answered yet when it was merged.

---

## 2026-12-25 · Session 44: the school's Supabase and Netlify accounts

**Who:** Nadim + Claude Code (local)

**Goal:** answer IT's e-mail of 21 December, which gave access to the CPF owner account.

**Done**
- **Production Supabase project created** with the owner account: `cio-prod`, its own organization, Frankfurt, free plan. Empty.
- **Netlify site created** with the owner account, free plan, no Git link, nothing published (checked: no deploy, the address answers 404).
- **Two e-mails sent to IT:** the consent screen's name and logo, the project ID and redirect address, the permissions and the sender; then the Netlify address for the subdomain, and that the name and logo are provisional.
- Files: docs only. The addresses are in `CLAUDE.local.md`.

**Decisions** (also in `docs/decisions.md`)
- The app's name and logo stay open until the CPF validates them; Nadim proposes « RDV-CIO ».

**Known issues / notes**
- The CPF Google Workspace blocks « Continue with Google » on Netlify: sign in there by e-mail and password.
- Netlify's website no longer creates an empty site; its command-line tool does (`netlify sites:create`). On Nadim's PC that tool is signed in to his personal account.
- IT was not told that a password reset on the owner account stops the app's e-mails.
- `cio-dev` needs its own Google key: not asked yet.

---

## 2026-12-25 · Session 43: Khaled's review of PR #63 handled

**Who:** Nadim + Claude Code (local)

**Goal:** answer Khaled's reviews of the night, and get PR #67 and PR #60 ready.

**Done**
- **PR #66 merged** (session 42's notes).
- **PR #63:** the lock on merged migrations has one exception, a short list of wrong calendar files never sent anywhere (`TAKEN_OUT`). The runbook, the database rule and `AGENTS.md` say the same thing. The hook also recognises a path typed with other capitals on Windows. `docs/STATUS.md` brought up to date with `main`. `code-reviewer`: nothing blocking, its two "should fix" handled. Khaled is asked to review again, then merges.
- **PR #67 reviewed** (`code-reviewer`): nothing blocking, the fix works in Chromium. Three similar bugs, already on `main`, are listed in `docs/STATUS.md`. Not tested: Safari, a real iPhone.
- **PR #60:** Codex prompt given to Nadim; no review yet.

**Decisions** (also in `docs/decisions.md`)
- The exception above, and « Liste définitive » keeps a request declined at the cutoff after its slot is closed (PR #65).

**Known issues / notes**
- Khaled now has Codex: either of them can run a checkpoint.
- **Open, before production exists:** a wrong calendar file can't be taken out once `cio-dev` has received it, even if production hasn't. What to do then isn't decided.
- On Nadim's PC, `npm run build` fails today: Smart App Control blocks its program (rolldown). Lint and the tests run. CI builds. Not worked around.

---

## 2026-12-25 · Session 42: Khaled reviews the open pull requests

**Who:** Khaled + Claude Code (local)

**Goal:** review Nadim's open pull requests and merge what is ready (`docs/sections.md`, the reviewer merges).

**Done**
- **PR #65 merged** (`[0]` step 1): the shared helpers now live in `src/state/selectors.js`, read students from the app's state, and each booking keeps its own copy of its time. One visible change, ordered by the design (architecture 13.1): a request declined at the cutoff stays in « Liste définitive » if she then closes that slot.
- **PR #64 merged:** `docs/architecture.md` is shorter and says what is built.
- **PR #63 held:** its lock on merged migrations would also forbid taking out a wrong calendar file that was never sent, which `docs/runbook.md` asks for. Two options in the review.
- **PR #60 read, not merged:** nothing found in its SQL, but Codex checkpoint #4 comes first.
- How: the `code-reviewer` agent on #63, #64 and #65; for #65 also a click-through on a local run at 1280 px, and random actions replayed on the old and the new store (the visible change above is the only difference). `npm test` on #65: 471 pass, 1 skipped (the private Pronote PDF); lint 0 errors; build OK. The database tests ran in CI only (no Docker on Khaled's PC).

**Decisions**
- None.

**Known issues / notes**
- **For `[B]` step 2:** `BookingDetailsDialog.jsx` throws if a booking's slot is gone, and « Prochains rendez-vous » can now list one (not reachable in the demo). Fall back to `timeOf(booking)`, and handle the empty student of a meeting given in person at the same time.
- **For the next edit of `docs/architecture.md`:** the four small follow-ups in PR #64's review, first the lost test on the longer-appointment « autre » (only spaces, a line break, an invisible character).
- Khaled runs pull requests on his PC (`npm run dev`), since the Vercel previews ask for an access he doesn't have.

---

## 2026-12-23 · Session 41: Codex checkpoint #4 on the closure line

**Who:** Nadim + Claude Code (local), branch `claude/project-thread-4gupqt` (PR #57)

**Plan:** replay each of Codex's findings on the local database, fix the real ones in this step's migrations (on no hosted database), prove each new test bites. No screen changes. Nothing committed, pushed or merged before Nadim says so.
- **B1 + B3 (one cause):** the import first settles the days already closed under the **old** calendar, as the timed job would, and only then changes the years. An incoming holiday never creates a list.
- **B2:** each closure gets a number and remembers its days; calling one off leaves a day closed while another closure or a holiday covers it.
- **B5 + S3:** the « look first » line gives back the exact line to run, with a code. Refused (`preview_changed`) if a meeting given in person appeared since, or if the dates differ. She can still read the meetings in person that the school cancelled.
- **B4:** the import refuses to drop a school year that still has bookings; the year-end deletion (M4) goes up to the next year's first day, so no booking falls in between.
- **S1, S2, S4, S5, S6, S8:** fixed here. **S7, S9:** written down for the calendar procedure and for M3.
- **Risks:** more code in a line used under stress, so it must be simpler to use than before, not harder. Proof: the scenarios replayed, the full database tests, each protection removed in turn, then `security-privacy-auditor` and `code-reviewer`.

**Done**
- Codex's review saved, with notes per finding: `docs/reviews/2026-12-23-closure-line.md`. 5 blocking + 9 should-fix, all real; S7 and S9 written down for later, the rest fixed.
- The line is now « look, then close »: `private.preview_closure` gives the exact line to run; closures are numbered and called off by number (`docs/runbook.md`).
- `security-privacy-auditor` and `code-reviewer`: nothing blocking; their points fixed.
- Nadim's two answers built: free times on days taken out of a school year are removed; closure names come from a fixed list.
- Results: `npm run test:db` 1758/1758, Advisors exit 0, `npm test` 455/455, lint 0 errors, build OK. 31 protections removed in turn: a test turned red each time.

**Decisions** (Nadim's, also copied to `docs/decisions.md`)
- Those two; and a second, short Codex pass on the fixes before merging PR #57.

**Known issues / notes**
- Sent to `cio-dev` the same day on Nadim's order, after the merge: preview, send, then the comparison, clean. The new check in « Send to cio-dev » read the CLI's list correctly on GitHub (1 calendar file waiting). It has not had to refuse a send there yet.
- PR #58 merged (Nadim): a build tool's update that closes GitHub's one security warning.

**Second Codex pass, same day** (`docs/reviews/2026-12-23-closure-line-second-pass.md`: 4 blocking + 6 should-fix, all real)
- Fixed: one clock for the whole import; a school year's name can't change; no booking left outside every year; a closing line runs once; an import never cancels a meeting given in person; the send check is a tested script. The year-end deletion (M4) is corrected in the design only.
- Nadim: the year-end deletion waits 7 days after the last day of school; PR #57 is merged once the reviewers and GitHub are green, with no third Codex pass.
- Results: `npm run test:db` 1785/1785, Advisors exit 0, `npm test` 459/459, lint 0 errors, build OK; 11 more protections removed in turn, a test red each time.

---

## 2026-12-23 · Daytime cloud thread: a sudden school closure (Codex checkpoint #4)

**Who:** Claude Code cloud thread (Nadim: "run the next task", in place of that night's shift), branch `claude/project-thread-4gupqt`

**Plan:** STATUS task 3, « the closure line » (architecture 9, Q12). Database and generator only: no screen, no new library, nothing applied to `cio-dev`.
- **The runbook line:** `select private.cancel_day('2027-01-20');` makes the day a day off (« Fermeture exceptionnelle », or a label of your own) and cancels what hasn't started on it. Run twice, it does nothing more. It answers how many appointments it cancelled.
- **The same steps as her « Annuler les rendez-vous de la journée »**, written once: `private.clear_day`, used by both.
- **A holiday that moves:** the generator (`npm run gen:reference`) sends each new day off through the same function, so the bookings on it are cancelled. Its « bookings exist » stop goes away. A day already gone by is only written down.
- **Who cancelled:** a new value, `school`, next to `student` and `counselor`, so the student's screen never says the counselor cancelled when the school closed (rule 7).
- **Not in this step:** the e-mails (M4, places marked), `list_days_off` and the students' reads (M2).
- **Rules, enforced on the server (9):** only the database's owner can run it, no browser role (2); school days only (4); a session under way is never cut; a closed day keeps its times and its list.
- **Risks:** it cancels for good (reopening the day doesn't bring appointments back), so a date gone by or a day that isn't a school day is refused or does nothing, and the runbook has a line to look first. A migration is permanent once applied: Codex #4 first.
- **Proof:** database tests (`44_closure`, the generated sync test with an appointment on a new day off), races with two connections, each protection removed in turn to see a test turn red. Nothing for Nadim to click on screen.

**Done**
- `security-privacy-auditor` on the plan first: one blocking point (a closure on a day that is already a holiday must survive the holiday moving) and seven smaller ones, all taken in or written in the runbook.
- Two migrations: `20261223100000_closure.sql` and the regenerated reference data (`20261223100001`, same calendar), applied nowhere but the local test database. What was built and why: `docs/architecture.md` 8.3. By hand: `docs/runbook.md`, « The school closes suddenly » and « The calendar changes ».
- Her « Annuler les rendez-vous de la journée » now runs the same shared steps (`private.clear_day`); its tests pass unchanged.
- Tests: `44_closure` (new, 72 checks), races 49 in `41_booking_races` (345 → 362), `10_reference_data_sync` (11 → 22). 33 sabotages (a check, a step or a lock removed): a test turned red each time.
- Rehearsed on a copy of the database: Fitr moved from 10 to 11 March in the calendar, with an appointment on the 11th: cancelled, the 10th a school day again.
- Reviews of the result. `code-reviewer`: one blocking point (two calendar files waiting, the second correcting the first: the first still cancels), written in the runbook since no code can see the next file. `security-privacy-auditor`: nothing blocking. Both found the lines too easy to misuse by hand. So: the answer names the weekday, the range is a first day and a number of days, and `private.reopen_day` calls a closure off without losing a holiday. Second look: a closed day no longer keeps the name of a holiday that has moved.
- Results: `npm run test:db` 1710/1710, Advisors exit 0, `npm test` 455 (454 pass, 1 skipped = private Pronote PDF), lint 0 errors, build OK.

**Known issues / notes**
- **Codex checkpoint #4** on this branch before merging; nothing goes to `cio-dev` before.
- Like her whole-day button, **the closure line and a new holiday must not meet real students' bookings before the e-mails exist (M4)**.
- New bells can't be loaded while times are open (`bell_grid_has_slots`): same as today, where every change was refused.

---

## 2026-12-23 · Session 40: Codex checkpoint #4 on the rest of the counselor's actions

**Who:** Nadim + Claude Code (local), branch `claude/project-thread-qq88lm` (PR #54)

**Plan:** check each of Codex's findings in the code and on a running database, fix the real ones in this step's migration (on no hosted database), strengthen the tests it names, prove each new test bites. No screen changes.

**Done**
- Codex's review saved, with notes per finding: `docs/reviews/2026-12-23-counselor-day-and-settings.md`. 3 blocking + 10 should-fix, all real.
- **B1:** a click that waited for its own id is refused, never recorded with an old clock. **B2:** « Annuler » of a week copy takes back everything the copy changed. **B3:** a day can't become a day off while an appointment is still to come on it.
- Also: one list for all her clicks (`private.day_cancellations` dropped); the copy locks the week it reads; a time left open when cancelling is her own choice; a protected time is protected again; 19 more invisible characters refused, on both sides.
- Left for M4, written in the architecture: `book_slot`'s first check of a retry (S5, 8.1) and which clicks the year-end deletion keeps (S3, 9).
- Tests: races 39–48 in `41_booking_races` (290 → 345), `43_counselor_day_and_settings` (221 → 277); the race file puts her settings back and removes only its own rows.
- `docs/STATUS.md` said PR #53 wasn't on `cio-dev`; it is, since 2026-12-22.
- `security-privacy-auditor` and `code-reviewer`: nothing blocking; five points fixed, the main one: a script sending bookings in a loop can no longer keep her from cancelling a day (end of the review file).
- Results: `npm run test:db` 1610/1610, Advisors exit 0, `npm test` 454/454, lint 0 errors, build OK. Each new protection removed in turn: a test turned red each time.

**Decisions** (Nadim's, also copied to `docs/decisions.md`)
- A week copy keeps the copied week's slot length; a protected time is protected again after a cancelled meeting; a holiday moved back follows the hour in force.
- Commit, push and merge PR #54 once the reviewers and CI are clear: merged. Then send it to `cio-dev`: sent the same day, preview first, comparison clean.

---

## 2026-12-23 · Night shift: the rest of the counselor's actions (Codex checkpoint #4)

**Who:** Claude Code cloud thread (night shift), branch `claude/project-thread-qq88lm`

**Plan:** STATUS task 3, the next M1 step (architecture 7.3, 7.5, 8). Database only: no screen, no new library, nothing applied to `cio-dev`.
- **« Ajouter un rendez-vous »:** `add_in_person_booking(date, start, name, topic, request_id)`: a confirmed meeting on any time with no appointment, from now on; creates the slot if the time was closed, opens it if it was protected.
- **« Copier la semaine précédente » and « Annuler »:** `copy_previous_week(week_start, batch_id)`, `undo_copy(batch_id)`: fills only empty times, from today on, school days only, one length per week; « Annuler » leaves what a student has booked since.
- **Her settings:** `update_settings(slot length, cutoff hour, approval mode, request_id)`. Before a new hour counts, `private.settle_day` records the days already closed under the old one (and the day that closes because she saves), so a closed day never reopens and its list keeps its time. The timed job (M4) will use the same `settle_day`.
- **« Annuler les rendez-vous de la journée »:** `cancel_day(date, request_id)`: every appointment of the day not started yet, then the free open times.
- **Not in this step:** the closure line (`private.cancel_day`, with the generator), the e-mails (M4), her calendar (M4b), the reads for M2, any screen.
- **Rules, enforced on the server (9):** counselor accounts only (2); her typed name 40 characters, no topic « Autre », no hidden characters (2); school days, bell grid, lunch, one length per week (4); a closed day never reopens (4); every action safe to send twice.
- **Risks:** a migration is permanent once applied, so Codex #4 reviews it first. `update_settings` and `cancel_day` take the settings lock for themselves, so nothing else runs meanwhile; same lock order everywhere, the clock read once after the locks.
- **Proof:** database tests (each refusal sent directly, as a student and signed out too), two-connection races, the inventories of who may run what, each protection removed in turn to see a test turn red. Nothing for Nadim to click on screen.

**Done**
- `security-privacy-auditor` on the plan first; its points taken in before building.
- Migration `20261223000000_counselor_day_and_settings.sql` (applied nowhere but the local test database). What it does, why, and what M3 and M4 must do: `docs/architecture.md` 8.2. One new error code (`name_invalid`), one new column (`slots.before_meeting`: what a time was before a meeting given in person opened it).
- Tests: `43_counselor_day_and_settings` (new, 221 checks), races 33–38 in `41_booking_races` (207 → 290), inventories in 21 and 31.
- **The race file was about to break by itself:** it never closed its connections and used 85 of the 97 the test database allows. It now hangs up between races (26 at most), and a missing lock fails after 10 seconds instead of hanging.
- Proved the tests bite: about 90 sabotages (a check or a lock removed, the clock read too early…). They showed one missing test, added: two devices saving her settings at the same moment. The 6 no test catches are each covered by a second protection (a trigger, another lock), except two that only matter for a copy or its undo waiting at the very second of midnight.
- Reviews of the result, nothing blocking. `code-reviewer`: the first version of the copy left out every time where she had received someone in person, even times she had opened; now the copy gives back what she had chosen (re-checked: a meeting recorded before the week is copied, and a protected time on a cancelled day, fixed too). `security-privacy-auditor`: five small points, fixed or written in 8.2 for M4.
- Results: `npm run test:db` 1495/1495, Advisors exit 0, `npm test` 450 (449 pass, 1 skipped = private Pronote PDF), lint 0 errors (old warnings), build OK.

**Known issues / notes**
- **Codex checkpoint #4** on this branch before merging; nothing goes to `cio-dev` before.
- `cancel_day` sends no e-mail until M4: never with real students before.
- `docs/roadmap.md` left alone: PR #48 is changing that file.

---

## 2026-12-22 · Session 39: Codex checkpoint #4 on the counselor's first actions handled

**Who:** Nadim + Claude Code (local), branch `claude/project-thread-eonvud` (PR #53)

**Plan:** check each of Codex's findings in the code, fix the real ones in the migration (applied to no hosted database), add the tests they name, prove each new test bites. No screen changes.

**Done**
- Codex's review saved, with notes per finding: `docs/reviews/2026-12-22-counselor-actions.md`. 3 blocking + 8 should-fix, all real.
- **B1:** each click on her grid carries a request id (`private.grid_requests`), so a late retry never undoes a newer choice. **B2:** her account is checked again after the waits. **B3:** the week lock is taken before the clock is read.
- Also: a request on a day that became a closure can only be refused; her reads work out the first day once; the student's account id is no longer sent; the reason for a longer time is no longer sent once it is declined.
- Tests: races 28–32 in `41_booking_races` (147 → 207), `42_counselor` (147 → 194). The race file no longer removes slots it didn't create.
- Left for later, written in architecture 8.1: one copy of the longer-time rule (M4, S7); tests on the live data conversion (M3, S8) and reloading her slots after a cancellation (M3, S2).
- `code-reviewer` and `security-privacy-auditor`: nothing blocking; their small points fixed (end of the review file).
- Results: `npm run test:db` 1191/1191, Advisors INFO only, `npm test` 450/450, lint 0 errors, build OK. Seven protections removed in turn: a test turned red each time.

**Decisions** (Nadim's, also copied to `docs/decisions.md`)
- The reason for a longer time is no longer shown to her once it is declined; her last click wins when two devices disagree.
- Commit, push and merge PR #53 once CI is green. `cio-dev`: only when he asks.

---

## 2026-12-22 · Daytime cloud thread: the counselor's reads and first actions (Codex checkpoint #4)

**Who:** Claude Code cloud thread, on Nadim's order (« Run the next task now »), branch `claude/project-thread-eonvud`

**Plan:** STATUS task 3, the next M1 step (architecture 6, 7.2, 7.5, 8): what she reads, then opening, blocking and accepting. Database only: no screen, no new library, nothing applied to `cio-dev`.
- **Reads:** `counselor_slots(from)`, `counselor_bookings(from)`, `counselor_students(from)` (dropped at the review, below): everything dated from that day on (default: today). Bookings come with their effective status (a request past its cutoff already reads as accepted). Students: id, name and class only, of those with a booking in that window.
- **Her grid:** `set_cell(date, start, kind)` (open, protected or none: the state she wants, not a toggle), `open_day(date)` (fills empty cells; an empty 7:45 becomes protected), `close_day(date)` (removes free open slots only).
- **Her answers:** `answer_request(booking, answer)` (accept, accept_long, refuse) and `cancel_booking(booking, close_slot)` (also how she refuses after the cutoff).
- **Not in this step** (the next one): `add_in_person_booking`, « Copier la semaine précédente », `update_settings`, `cancel_day`. Moving stays out of the pilot.
- **Rules, enforced on the server (9):** counselor accounts only (2); school days, bell grid, lunch, one length per week (4); a booked cell is never touched; a longer time she can no longer give is dropped in the same transaction; past the cutoff she cancels instead of answering.
- **Risks:** a migration is permanent once applied, so Codex #4 reviews it first. Two actions at once: same lock order as `book_slot` (settings, day, booking, slots), the clock read once after the locks.
- **Proof:** database tests (each refusal sent directly, as a student and signed out too), real two-connection races, the inventories of who may run what. Nothing for Nadim to click on screen.

**Done**
- `security-privacy-auditor` on the plan first; its four points taken in before building: a table constraint is never the expected refusal (Postgres would copy a student's words into the error), missing values refused, every answer × state written down, the school day checked on a change too. Also: her list holds only active bookings and late cancellations.
- Migration `20261222100000_counselor_actions.sql` (applied nowhere but the local test database). What it does and why: `docs/architecture.md` 8.1; three new error codes in 7.4.
- Tests: `42_counselor` (new, 147 checks), races 20–27 in `41_booking_races` (94 → 147), inventories in 21 and 31.
- Proved the tests bite: 18 sabotages of the functions (a lock removed, the clock read too early, a check removed…), each turns a test red.
- Reviews of the result, nothing blocking. `code-reviewer`: a list of students read apart from the bookings can miss one, so each booking now carries its student's name and class and `counselor_students()` is gone; « 25 min » past the cutoff on a 50-minute appointment now says `already_answered`; a race on the settings lock added. `security-privacy-auditor` (about 8,000 random actions: no raw error, no false success): a cancelled or refused booking no longer carries the topic or the student's words.
- Results: `npm run test:db` 1084/1084, Advisors INFO only, `npm test` 450 (449 pass, 1 skipped = private Pronote PDF), lint 0 errors (old warnings), build OK.

**Known issues / notes**
- **Codex checkpoint #4** on this branch before merging; nothing goes to `cio-dev` before.
- Next step: the rest of her actions (`add_in_person_booking`, copy and undo, `update_settings` with `private.settle_day`, `cancel_day`), then `my_bookings`, `list_bookable_slots`, `list_days_off` and the timetable functions for M2.
- `docs/roadmap.md` (M1 progress line) left alone: PR #48 is changing that file.

---

## 2026-12-22 · Session 38: Codex checkpoint #3 on sign-in handled

**Who:** Nadim + Claude Code (local), branch `claude/project-thread-4agcu3` (PR #51)

**Plan:** check each finding of `docs/reviews/2026-12-22-sign-in.md` in the code, fix the real ones in `20261222000000_sign_in.sql` (applied nowhere yet, so edited in place), prove them with tests. Rules: 2, 4 (cancelling always possible, booking during breaks), 9. Risk: a wrong trigger blocks every sign-in, so the real sign-in program is run again.

**Done**
- 5 blocking + 12 should-fix; notes per finding in the review file. Main change: **the counselor role is only given by a Google sign-in made after her address was stored** (`link_counselor`), never by an address match.
- An account with an appointment to come can be neither promoted nor deleted. New for the runbook: `counselor_accounts()`, `follow_rename()`, `delete_account()`. The class can be picked from 14 days before school starts.
- Runbook « Sign-in »: Google switched on last, production opened in a last step, a stop at the logs question, a yearly class-list step.
- Reviewers: nothing blocking; their points fixed.
- Results: `npm run test:db` 884/884 on the real Supabase image, here on Nadim's PC (first time); Advisors INFO only; `npm test` 450/450; lint 0 errors; build OK; whole sign-ins with Supabase's real program (v2.199.0).

**Known issues / notes**
- The real sign-in check is not in CI: **[PROPOSAL]** for M5. The weekly check of the `auth` triggers still waits for Nadim's order (`docs/roadmap.md`, Parked).
- PR #51 merged on Nadim's order (`e6ecbd9`; CI: 884 database checks, 449 JS tests + 1 skipped).

**Decisions** (Nadim's, also in `docs/decisions.md`): signed out after 30 days without opening the app; an appointment survives a class correction; the builders' first names may stay in the docs.

---

## 2026-12-22 · Night shift: sign-in and roles (Codex checkpoint #3)

**Who:** Claude Code cloud thread (night shift), branch `claude/project-thread-4agcu3`

**Plan:** STATUS task 3, the next M1 step (architecture 4.1–4.3). Database side only: no screen (the sign-in screen is M2), no new library, nothing applied to `cio-dev`.
- **Who gets in** (one check, `private.sign_in_refusal`, asked twice: by the "Before User Created" hook, and again by a trigger on `auth.users`): Google only; an address exactly on `allowed_domain`; Google's own `hd` value equal to it; and, while `private.config.testers_only` is on (the default, so forgetting it closes the door), an address on the testers' list. A trigger on `auth.identities` checks `hd` again at every sign-in.
- **What is kept** (rule 2): the photo link and everything else Google sends beyond the name is dropped before it is stored; an account's address, password, phone and metadata can't be changed afterwards.
- **The profile** is created by a trigger: lowercase address, a cleaned name (or one made from the address if nothing usable is left), and the link to a stored counselor address. `profiles.email` can't differ from the account's address.
- **Roles:** `private.is_counselor()`, `public.my_role()`, `private.link_counselors()` (runbook, for an account that already exists).
- **Class** (option c, decided for the pilot): `private.classes` (the fixed list, filled by the runbook: real class names can't be in this public repo), `private.assign_class`, `public.list_classes()`, `public.choose_my_class()` (once per school year).
- **Rules involved:** 1, 2, 6, 9. **Risks:** a trigger that fails blocks every sign-in, so it is tried with the real Supabase sign-in program against a fake Google, not only with SQL; a migration is permanent once applied, so Codex #3 reviews it first.
- **Proof:** database tests (hook, triggers, roles, classes, deletion as the sign-in service's own database user), then the real sign-in program locally. Nadim clicks nothing on screen.

**Done**
- Migration `20261222000000_sign_in.sql` (not applied to any hosted project). What it does and why: `docs/architecture.md` 4.1 to 4.3, « Built ». It refuses to run where accounts already exist.
- Tests: `50_sign_in` (new, 112 checks); `41_booking_races` 59 → 75 (two classes picked at once; deleting an account, a first and a later sign-in as Supabase's own database user); inventories in 11, 21, 31; fixtures in 20, 21, 22, 40, 41 now write their accounts with triggers off.
- `supabase/config.jsonc`: the hook and Google are on for local work; the key's names (`SUPABASE_AUTH_EXTERNAL_GOOGLE_CLIENT_ID` / `_SECRET`) are only needed for a real local sign-in.
- Tried with Supabase's real sign-in program (v2.199.0) against a fake Google on a throw-away stack, not in CI. It showed two things SQL tests can't: the hook only sees new accounts (so `identities_guard` re-checks each sign-in), and Supabase attaches a new Google account to an old one with the same address (now refused, `account_conflict`).
- Proved the tests bite: no `hd` check, no lock in `choose_my_class`, a second Google account allowed, two `@` accepted: each one turns a test red.
- `docs/runbook.md`: « Sign-in, once per project », its SQL run as written on the local database.
- Reviews. `security-privacy-auditor`: two holes, both fixed and tested: a student could store unlimited free text as the name of an "authenticator app"; and a student whose old address, renamed by IT, later became a counselor's would have become a counselor. Also fixed: the audit table is kept empty by a trigger instead of a click to remember. `code-reviewer`: nothing blocking; fixed: a class picked in the summer would have been last year's, for the whole new year (now refused before the first day of school: Claude's choice, for Codex and Nadim to confirm); later sign-ins tested as the service's own user; runbook lines for a renamed counselor. The real sign-in program was run again after the fixes.
- Results: `npm test` 450 (449 pass, 1 skipped = private Pronote PDF), lint 0 errors (old warnings), build OK, `npm run test:db` 813/813, Advisors INFO only.

**Known issues / notes**
- **Codex checkpoint #3** on this branch before merging; nothing goes to `cio-dev` before.
- **Blocked:** a real sign-in needs a Google key made inside the school's Google Workspace (CPF owner account).
- **For Nadim:** sessions never end by themselves (architecture 4.1, point 5).
- **For Nadim, privacy:** Supabase's sign-in logs (not the database) show names and addresses, at least locally: to check on `cio-dev` (architecture 15).
- `.env.example` doesn't list the two Google key names (night-shift rule: never edit `.env` files); `supabase/README.md` does.
- To check on `cio-dev`: whether the dashboard's hook list shows a function of the `private` schema (documentation says any schema; not seen on screen).
- To ask IT: do all accounts, students' and hers, share one Google domain; can students edit their Google name (the first one is kept).
- A teacher's account counts as a student and can pick a class: already an OPEN item for the launch (`docs/v1-scope.md`).
- The weekly drift check still ignores the `auth` triggers (`docs/roadmap.md`, Parked): it needs a workflow change, left for Nadim to order.

---

## 2026-12-21 · Session 37: Codex checkpoint #4 on `book_slot` handled

**Who:** Nadim + Claude Code (local), on branch `claude/project-thread-wmjhmn` (PR #47), then `docs/codex-offline-prompt` (PR #49) and `docs/wrap-up-session-37`

**Plan:** Nadim ran Codex in Local mode (no GitHub sign-in: PR #49 writes that into `docs/codex-review.md`). Check each finding of `docs/reviews/2026-12-21-book-slot.md` in the code, fix the real ones, prove them with tests. Rules: 2 (store the minimum: one new private table of request ids), 4 (time: the October clock change, the cutoff and session start after a wait), 9 (the server is the referee: the domain check, maintenance, the text check). Risk: the database tests can't run on Nadim's PC (no Docker), so the SQL is proven by CI after a push.

**Done**
- Codex's review saved as written, with notes per finding: 5 blocking + 9 should-fix, all real except S3 (no failure, documented) and one point of S5 (a hosted database refuses the test's password); B3 only against a writer outside the lock order, fixed anyway.
- `20261221000000_book_slot.sql` (not applied anywhere yet, so edited in place): one clock instant (`private.now_moment()`, B2); the caller checked first, domain included (`private.account_refusal`, new error `not_school_account`, B4); the day's rules before "open and free" (B5); second-tap ids kept (`private.booking_retries`, B1); cancellation locks its slots before the clock (B3); the trigger also runs on a move to another day (S1); config row locked first (S2); `private.trim_text` (S7); a waiting longer time dropped on any cancellation (S8).
- Tests: `40_book_slot` 97 → 128 checks; `41_booking_races` 38 → 59 (blocked-by checks with `pg_blocking_pids`, timeouts, exact-id clean-up, one run at a time, 4 new races); new generated `33_text_cases` (29 texts); `31_time_rules` guards `now_moment`.
- JS: `src/lib/text.js` (the twins of the SQL text functions) used by `topicError` and the « Autre » counter; `src/lib/textCases.test.js`; one renderer for the three generated files (S9: `30` and `32` unchanged byte for byte).
- Docs: architecture 7.3b, 7.4 (`not_school_account`), 7.5 (lock order with the config row), 14; `supabase/README.md`.
- Reviewers: `security-privacy-auditor` (nothing blocking; 3 should-fix fixed: retry ids capped at 5 per booking, no-config test, unlinked counselor address), `code-reviewer` (1 blocking fixed: a `select` sent through `dblink_exec` in races 10-11; small points fixed).
- Results here: `npm test` 450/450, lint 0 errors (4 old warnings), build OK, generated files up to date. Database tests: CI, after the push.

**Decisions** (Nadim's, also in `docs/decisions.md`)
- Q1 count bookings, not attempts; Q2 keep the first booking; the B5 leftover accepted; emoji with a hidden selector stay refused, with « Ce texte contient un caractère non accepté. »
- Push to the PR #47 branch so CI runs the database tests; then « merge all »: **PR #47 merged** (`9ded005`, CI: 683 database checks pass, Advisors clean) and **PR #49 merged** (`bc45114`: Codex in Local mode with an offline prompt, `docs/codex-review.md`; both entries kept in `docs/decisions.md` after a small clash).

**Known issues / notes**
- cio-dev still lacks the time rules and `book_slot`: « Send to cio-dev » on Nadim's click (explained this session).
- PR #48 (night-shift readiness proposals) still open, for Nadim to read.
- Wrap-up: STATUS (next: sign-in and roles, Codex #3), roadmap M1 progress, `docs/v1-scope.md` (« Autre » refuses hidden characters, Nadim's decision).

---

## 2026-12-21 · Night shift: `book_slot` and `cancel_my_booking` (Codex checkpoint #4)

**Who:** Claude Code cloud thread (night shift), branch `claude/project-thread-wmjhmn`

**Plan:** STATUS task 3, the next M1 step: the two student functions, the race tests with two database connections, the table's second lock for « one upcoming booking », every time rule re-checked after the locks (Codex #4 S7) and the shared cancellation examples (Codex #4 S6). Rules involved: 2 (only the listed data; free text only « Autre » ≤ 25 and the longer-time words ≤ 30), 4 (cutoff, same week, horizon, school days, Terminale rule, cancelling always possible until the session), 9 (the server is the referee). Risks: a migration is permanent once applied, so Codex #4 reviews before `cio-dev`; the race file commits fake rows and a test clock on the local database for its duration. Nothing to click for Nadim beyond the pull request (no screen changes).

**Done**
- New migration `20261221000000_book_slot.sql`: `public.book_slot`, `public.cancel_my_booking` (signed-in users only, owner's rights, caller from `auth.uid()`), private helpers (`lock_day`, `current_school_year`, `effective_status`, `cancellation_kind`, `booking_answer`) and the trigger `bookings_one_upcoming`. Details and choices: `docs/architecture.md` 7.3b; two new error codes in 7.4.
- Tests: `40_book_slot` (97 checks, every refusal sent as a student at chosen moments), `41_booking_races` (38 checks: real races through `dblink`), generated `32_cancel_cases` (31) with its JS twin `src/lib/cancelCases.test.js` (`test/cancel-cases.json`, `npm run gen:rule-cases` writes both generated files); inventories updated in 20, 21, 31. `supabase/README.md`: how the race file behaves, stop the local database on shared Wi-Fi.
- Proved the tests bite: the clock read before the locks fails race 5; `>` instead of `>=` at the session's start fails the cancellation examples and 40; the trigger without its profile lock fails race 9.
- Reviews: `code-reviewer` and `security-privacy-auditor`, nothing blocking. Fixed: the day re-checked under the lock in `cancel_my_booking`, the slot rows locked before the clock, maintenance after a retry, a late-cancelled request stored as accepted automatically, missing tests (another student's request id, a retry after a cancellation, the next slot taken, a free cancellation of 50 minutes, the end of a 50-minute session, the trigger's own race), the race file stops on anything but a local test database and deletes its rows by id only.
- Results: `npm test` 414 (413 pass, 1 skipped = private Pronote PDF), lint 0 errors (4 old warnings), build OK, `npm run test:db` 602/602 (several runs in a row), Advisors INFO only.

**Known issues / notes**
- **Codex checkpoint #4** on this branch before merging; nothing goes to `cio-dev` before.
- No e-mails yet (outbox in M4; the places are marked in the code). `list_bookable_slots` and `my_bookings` aren't built.
- Hosted Advisors may flag the two functions as « security definer executable by authenticated »: intended (architecture 7.3b).
- Not checked: whether hosted Postgres logs the arguments of a refused call (a refused « Autre » text could reach the logs); check on `cio-dev` before the pilot.

---

## 2026-12-20 · Session 36: Codex checkpoint #4 handled

**Who:** Nadim + Claude Code (local), on branch `claude/project-thread-dfubg4` (PR #45)

**Plan:** handle Codex checkpoint #4 (`docs/reviews/2026-12-20-time-rules.md`): check each finding in the code, then fix. Rules involved: 4 (cutoff, same week, calendar), 8 (visible changes: Nadim approved them in this session), 9 (the server is the referee).
- **Nadim's answers (this session):** Q1 a cutoff moved earlier closes the day when she saves, and its list goes 5 minutes after that; S1/S2 fixed now (13:35 in her list and as the default, old texts rewritten); same-week day note « Réservable demain avant 13h35 » (her hour); Q2 « Calendrier scolaire non disponible » on days past the listed years.
- **Changes:** JS rules learn recorded closures (`closedDays`, the twin of `private.days_closed`), and the demo records them when she changes the hour (B1); one list of cutoff hours and the default (S1); one day check (`dayBookingBlock`) shared by the screens and her tooltips, and the student check always needs a level (S4, S9); bad or missing hour blocks, « 13:35:00 » reads as 13:35 (S4); S7 (a dialog confirmed after the cutoff) deferred to `book_slot`, as Codex suggests, with its test written into architecture 14; shared examples with recorded closures and the midnight cases (S5, S6); calendar tests on their own fixtures (S3); a real clock check in SQL (S8); counts and texts (S2, S10).
- **Proof:** `npm test`, build, CI (lint, database tests, Advisors); `code-reviewer`, `security-privacy-auditor`, `qa-tester` on the result.

**Done**
- Codex's review saved as written, with notes per finding (`docs/reviews/2026-12-20-time-rules.md`): B1 and S4 reproduced, S3 reproduced with a fictional 2027–2028 year; all 10 should-fix items real; fixed except S7 (with `book_slot`) and the SQL half of S6 (list time with the tick, cancellation with `cancel_my_booking`), both written into architecture 14.
- Nadim's answers recorded in `docs/decisions.md`; design updated (`docs/architecture.md` 7.3, 14).
- Reviewers: `security-privacy-auditor` nothing blocking (the day note leaks nothing, checked over a whole year; generator can't be injected); fixed its should-fix (this entry had claimed S7 was fixed). `qa-tester` nothing blocking; fixed: the same-week note only on a day with a slot to take tomorrow, today's and tomorrow's closing times kept in her tooltips after an hour change, 13h34/13h35 in the demo clock, « avant 13h35 » never split. `code-reviewer` nothing blocking (22,960,000 hour-change checks, no day reopened); fixed: the note follows « Seulement les créneaux compatibles », a fictional test year that can't clash (2098–2099), a guard, STATUS count.
- Pushed (Nadim's « push it when the code review is back »); CI green (tests, lint, build, database, Advisors, CodeQL); **PR #45 merged** on Nadim's « merge PR 45 » (`5ef7d40`). Wrap-up: STATUS, `docs/v1-scope.md` (the same-week note and the « Calendrier scolaire non disponible » label, Nadim's decisions).
- Files: `src/lib/rules.js`, `dates.js`, `messages.js`, `src/state/useDemoStore.js`, `src/components/student/{availability.js,StudentView.jsx,MyBookingCard.jsx,BookingDialog.jsx}`, `src/components/counselor/{CounselorView.jsx,SettingsSheet.jsx}`, `src/components/DemoClock.jsx`, `src/data/mockData.js`, tests next to them, `test/rule-cases.json`, `test/ruleCases.js`, `scripts/rule-cases.mjs`, `supabase/tests/database/30_*.sql` and `31_*.sql`, docs.
- Results: `npm test` 378/378, lint 0 errors (4 old warnings; it runs on this PC now), build OK, `30_rule_cases` up to date (153 checks), `31_time_rules` plan 41 (database tests run in CI only: Docker isn't running here).

**Known issues / notes**
- Demo only: with the demo clock moved back before a recorded closure, the booking dialog's « annuler librement jusqu'au … » can show the recorded time (`lockMoment` has no `now`). An unreadable hour would crash her tooltip text; the database forbids one.
- The same-week note tells a student a free slot exists on a day whose cells all read unavailable (they saw it that morning and will see it the next): a small step past "only what the cells show", taken for a true message.

---

## 2026-12-20 · Session 35 (daytime cloud thread): the time rules (cutoff and same week)

**Who:** Claude Code cloud thread (branch `claude/project-thread-dfubg4`), in place of tonight's night-shift step

**Plan:** STATUS task 3, next M1 step after PR #39 (`docs/architecture.md` 7.3 and 14, "Build order": time functions with the new cutoff and same-week rules, in JS and SQL, with shared examples, **Codex checkpoint #4**). Rules involved: 4 (Asia/Beirut; no same-day; cutoff at her hour exactly 2 calendar days before, weekends and holidays included; same-week rule; horizon today + 14 days; official calendar), the Terminale-only rule until the end of the Toussaint break, 9 (the server is the referee: the SQL functions are what `book_slot` will call).
- **JS (`src/lib/rules.js`, `dates.js`):** a day locks at the cutoff hour exactly 2 calendar days before (no more "last school day before"); new `sameWeekClosed`; `studentBookingBlock` gives every reason in one order (`closed`, `not-school-day`, `same-week`, `too-far`, `terminale-only`); `isSchoolDay` is false outside every listed school year (architecture 7.2), so `nextSchoolDay` stops at the end of the calendar instead of looping; `previousSchoolDay` and `daysLockingOn` go (day D's « Liste définitive » is simply D − 2, on any day of the week).
- **Screens (no new look):** a day of the current week is shown « Réservations closes » after the cutoff hour, as the server will refuse it; her tooltip on such a slot gets one new sentence. Nothing else changes on screen.
- **SQL (new migration):** `private.now_local()` (the database clock in Beirut, read when called, not at the start of the transaction), `lock_moment`, `is_locked` (also reads `days_closed`, so a listed day never reopens), `same_week_closed`, `within_horizon`, `toussaint_end`, `level_blocked`, and `booking_block` (all reasons, same order as the JS). Private, never callable from the browser. No browser function yet: `book_slot` is the next step.
- **Shared examples:** `test/rule-cases.json` (the `v1-scope.md` table, 13:34 / 13:35 / 13:36, another hour, midnight, both summer-time switches, holidays, after a break, Toussaint, the end of the school year). A JS test runs them on `rules.js`; a generator writes a database test that runs the same cases on the SQL; `npm test` fails if that file is out of date. Plus hand-written SQL tests (a closed day stays closed when she moves the hour later, the clock is read live, null level).
- **Not in this step:** `book_slot`, `list_bookable_slots`, the tick, `update_settings`, the 13:35 option in her settings screen and the demo's other old behaviours (M2/M3). Nothing is applied to `cio-dev`.
- **Risks:** a migration is permanent once applied to a hosted project, so Codex #4 reviews before `cio-dev`. Time-zone data: Node and Postgres each carry their own copy; the summer-time cases prove they agree today.
- **Proof:** `npm test`, lint, build, `npm run test:db`, Advisors (CI). Nothing to click for Nadim beyond the PR: the visible change in the local app is a lock on the rest of this week after the cutoff hour (15:00 in the demo's settings).

**Done**
- `src/lib/rules.js`: `lockDay` = D − 2; `sameWeekClosed`; `studentBookingBlock(date, now, settings, level)` with every reason (`closed`, `not-school-day`, `same-week`, `too-far`, `no-level`, `terminale-only`); `nextSummary` = one list per school day, on D − 2 (`daysLockingOn` removed). `src/lib/dates.js`: `isSchoolDay` false outside the listed years, `nextSchoolDay` returns null past the calendar (`previousSchoolDay` removed). Screens: same-week days read « Réservations closes » after the hour (student), one new tooltip sentence for her; the « Liste définitive » button hides once no school day is left; the fake data still loads after June 2027.
- `supabase/migrations/20261220100000_time_rules.sql`: `private.now_local`, `lock_moment`, `is_locked` (with `days_closed`), `same_week_closed`, `within_horizon`, `toussaint_end`, `level_blocked`, `booking_block`. Not callable by any API role.
- Shared examples: `test/rule-cases.json` (43 groups, 142 day checks, corrected in session 36 after Codex #4 S10: the v1-scope table, 13:34 / 13:34:59 / 13:35 / 13:36, 12:00, 15:00 and 20:00 hours, midnight given in UTC, both summer-time switches, holidays, after a break, Toussaint, no level, a 3-week horizon, end of the year, before the first day). Run on JS (`src/lib/ruleCases.test.js`) and on the database (`30_rule_cases.test.sql`, generated; `npm test` fails if stale). Hand-written `31_time_rules` (37): live clock, a closed day stays closed when she moves the hour later, every missing value blocks, volatility, empty search_path everywhere, the list of owner's-rights functions, no API role can run them.
- Proved the tests bite: a 1-day cutoff fails 30 (e.g. the v1-scope table rows), a `now()`-based clock fails 31's live-clock check.
- Results: `npm test` 351 (350 pass, 1 skipped = private Pronote PDF), lint 0 errors (4 old warnings), build OK, `npm run test:db` 421/421 (three runs in a row), Advisors: INFO only (as before).
- Reviews: plan audited first (nulls must block; one clock read passed to every rule; volatility; caller's rights + inventory test): all folded in. Then `code-reviewer` and `security-privacy-auditor` on the code: nothing blocking. Fixed: `same_week_closed` with a null day or hour; a `no-level` reason on both sides (it was `terminale-only` in SQL and ok in JS); the clock check covers every function; a circular time-zone test dropped; a 3-week horizon case; calendar and fake-data comments. Not a bug: one reviewer's `test:db` failed once while the other reviewer ran it at the same moment on the same database; three runs in a row pass.

**Known issues / notes**
- **Codex checkpoint #4** on this branch before merging; nothing goes to `cio-dev` until it is handled.
- For `book_slot` (next step): run with the owner's rights; read the hour and horizon from `settings`; take the day lock, then `now_local()` once; check « open and free » before `booking_block`; `class_unknown` before the level. `update_settings` must record past lock moments in `days_closed` before moving the hour.
- Still the demo's: 15:00 default, no 13:35 in her settings list, auto-decline instead of auto-accept (M2/M3).

---

## 2026-12-20 · Session 34: Codex tooling, Codex checkpoint #2 handled

**Who:** Nadim + Claude Code (local)

**Goal:** see what the night shift built; set Codex up; run and handle Codex checkpoint #2 on PR #39.

**Done**
- Codex setup (Nadim's order): `AGENTS.md` got a `## Code Review Rules` checklist; Supabase's two skills installed for Codex at user level on Nadim's PC (`docs/codex-review.md` has the command for Khaled). PR #40, merged.
- Nadim decided: Codex reports only and may add a suggested fix (a diff); it doesn't change files or make branches (`docs/decisions.md`, 2026-12-20). Written into `AGENTS.md` and the prompt.
- Codex checkpoint #2 came back (`docs/reviews/2026-12-20-database-schema.md`): 3 blocking + 7 should-fix + 3 questions. Each checked in the code; all real. Fixed in the (not yet applied) migration: deferred hold checks as `security definer` (B1, proven: the old code fails the new `22_commit_checks` test with `permission denied for schema private` on a throwaway branch, deleted after), late reason only with a student's cancellation (B2), one exact timetable shape (B3), week and account locks (S1, S2), domain checks (S3), requested longer appointments on the bell grid (S4), more tests (S6), LF line endings for SQL (S7). Deferred with a reason: S5 (with `copy_previous_week`), the two-connection race tests (with `book_slot`).
- `code-reviewer` and `security-privacy-auditor` on the fixes: nothing blocking; their should-fix items applied (8 period starts only + a JS test against `PERIODS`, null = « À vérifier », counselor link only on the school's domain, lock tests, guard tests for future deferred checks and forced row-level security, `is_long_pair` helper).
- `main` merged into the branch (PR #40). Checks: `npm test` 200/200 on Nadim's PC (the 2 Windows line-ending failures are gone); `npm run lint` 0 errors (4 old warnings); `npm run build` OK; CI database tests **242/242** on Postgres 17; Supabase advisors: INFO only.

**Decisions** (Nadim's, also copied to `docs/decisions.md`)
- Codex reports, it doesn't fix (2026-12-20).

- Later the same session (Nadim's orders): PR #39 merged; decisions recorded (Q1/Q2 once per school year for everyone; an emptied week is not prepared), PR #41 merged. « Send to cio-dev » built (PR #42, `docs/runbook.md`): GitHub environment `cio-dev` (main only, no admin bypass), token in it (scoped to cio-dev: project settings read, database, database token access and migrations read-write, connection pooling read; 90 days; set from Nadim's clipboard, never printed). Preview, then send: the 3 migrations are on cio-dev, comparison clean. Drift test: a hand-made `grant select on public.slots to anon` turned the check red with that exact statement; revoked, green again. `database` CI job now required on `main` (Nadim's yes). Night-shift instructions on claude.ai: the « Send to cio-dev » sentence added (via Nadim's browser); `docs/cloud-project.md` synced with the live text (it lacked the merge exception).

**Known issues / notes**
- The Supabase CLI warns that `--linked` becomes `--remote` in v4 (we pin 3.7.0): switch the workflow when upgrading.
- Renew the cio-dev token before ~2027-03-20 (runbook steps 2–3).

---

## 2026-12-20 · Session 33 (night shift): main tables and access rules

**Who:** Night shift (Claude Code cloud thread, branch `claude/project-thread-npz70c`)

**Plan:** STATUS task 3, third step of M1 (`docs/architecture.md` 19 "Build order": tables + row-level security + tests, **Codex checkpoint #2**). Rules involved: 2 (store only the listed minimum; free text only where allowed, with its length), 4 (bell grid, lunch, school days only), 6 (fake data only in tests), 9 (the database itself refuses a broken row, even past the functions).
- **Changes:** one migration with the tables of architecture 5: `public.profiles`, `settings` (one row, 13:35, 25 min, approval on), `slots` (never two at once; a trigger keeps them on the bell grid, on school days, one length per week, and keeps a held slot open), `bookings` (every check constraint in the sketch, plus the request-id indexes), `slot_holds` (one appointment per slot; holds released when a booking stops being active; a check at commit that every active booking holds exactly the right slots), `timetables`; and in `private`: `config`, `counselors`, `days_closed`, `day_cancellations`, plus `private.is_school_day()`. Row-level security on everything. Browser rights: signed-in users may read their own profile, their own timetable and the settings, nothing else; no writes at all (writes come with the functions); signed-out visitors get nothing.
- **Not in this step:** no function a browser can call (no `book_slot`, `my_bookings`, `my_role`, `list_bookable_slots`…), no sign-in trigger or hook, no counselor read access (they need `is_counselor()`: sign-in and roles step, Codex #3), no time rules (cutoff, same week: Codex #4), no outbox or job tables (M4), no calendar tables (M4b). Nothing is applied to `cio-dev`.
- **Risks:** once applied to a hosted project, a table can only change through a new migration, so Codex #2 must review before `cio-dev`. The reference-data migration already refuses to re-run once `public.bookings` exists (until the generator calls `private.cancel_day`): unchanged, already in STATUS.
- **Proof:** pgTAP tests: the forbidden rows straight into the tables (as the owner, past any function); one appointment per slot; holds released on cancel; a broken hold refused at commit; student A sees none of B's rows and can't write anything; signed-out sees nothing; an inventory of every browser right in `public` that fails on anything unexpected. Plus `npm test`, lint, build, Advisors in CI. Nothing for Nadim to click: no screen changes.

**Done**
- `supabase/migrations/20261220000000_main_tables.sql`: `public.profiles`, `settings` (one row: 25 min, 13:35, approval on, horizon fixed at 2 weeks), `slots`, `bookings`, `slot_holds`, `timetables`; `private.counselors`, `config`, `days_closed`, `day_cancellations`; helpers `private.is_clean_text`, `is_school_day`, `week_start`, `is_timetable_grid`; guards: slots on the bell grid / school days / one length per week / day and time never change / a held slot stays open; topic from the student's level list; holds freed when a booking ends; a commit-time check that every active booking holds exactly its slot (two in one bell period for a granted 50 min); a counselor row links only to the account with its exact address, and a counselor account never has a class.
- Rights: signed-in users read their own profile, own timetable and the settings (only with a profile); nothing else, no writes; signed-out and `service_role` get nothing; `bookings` keeps a student-own policy as a second lock.
- Tests: `20_tables` (113 checks: every forbidden row straight into the tables, hidden characters, deleting) and `21_access_rules` (29: A vs B, no profile, no user id, signed out, the policy alone, full inventories of rights, policies and functions). Checked that the inventories fail on a stray grant, that the hold check fires at a real commit, and, with two sessions, that booking and protecting the same slot at once never both succeed (both orders).
- Results: `npm test` 199 (198 pass, 1 skipped = private Pronote PDF), lint 0 errors (4 old warnings), build OK, `npm run test:db` 194/194, Advisors: INFO only (RLS without policies on server-only tables, intended; unindexed foreign key on one-row `private.config`; unused new indexes).
- Reviews: plan audited first (8 should-fix, all folded in). Then `code-reviewer` and `security-privacy-auditor` on the code: nothing blocking. Fixed: a race where a slot could be protected while a booking took it (`for share` in the hold check); more invisible characters and stacked accents refused; a counselor row could be linked to any account; timetables could hold words; a counselor profile could get a class; the fixture of `21` now passes the commit check; tests for deleting an account and a slot; `week_start` defined once; `int` as in the design. Left for later steps (in STATUS): a table-level lock for « one upcoming booking » (with `book_slot`), the sign-in trigger cleaning Google names (Codex #3).
- `docs/architecture.md` 5: what was built and how it differs from the sketch (all stricter).

**Known issues / notes**
- **Codex checkpoint #2** on this branch before merging; nothing goes to `cio-dev` until it is handled.
- Calendar changes are blocked until `private.cancel_day` exists (the generated migration refuses to run once `bookings` exists).

---

## 2026-12-19 · Session 32: merges, keep-alive, Supabase quality checks

**Who:** Nadim + Claude Code (local)

**Done**
- Merged PR #36 (night shift: reference data; not applied to `cio-dev`, waits for Codex #2) and Dependabot PR #35 (9 minor updates, CI green).
- PR #37 merged: `.github/workflows/keep-cio-dev-awake.yml` pings `cio-dev` twice a day (storage bucket list, publishable key in a GitHub secret, URL in a variable) so the free project doesn't pause over the break. Manual run: green, `cio-dev answered HTTP 200`.
- Supabase plugin connected to the « CIO CPF » organization (the only one holding `cio-dev`; the claude.ai Supabase connector only sees another organization).
- CI now runs `npm run db:advisors` (Supabase's Advisors on the throw-away database, red on any warning; runs even if the database tests fail). Proven with a temporary table without RLS: the Advisors reported `rls_disabled_in_public` (ERROR) and failed the step; the table was then removed. Today's only notes are INFO (unindexed foreign key on `private.days_off`; private tables with RLS and no policies, which is intended).
- Definition of done: Advisors item added. Parked: « Send to cio-dev » button + drift check (after Codex #2), the CLI deprecation of `db advisors`. New `docs/supabase-pro-checklist.md`.

**Decisions** (Nadim's, also copied to `docs/decisions.md`)
- Khaled gets Supabase (Developer), not Vercel.

**Known issues / notes**
- Nadim still to do: 2FA on his Supabase and GitHub accounts; invite Khaled to « CIO CPF » as Developer (only the dashboard can invite).

---

## 2026-12-19 · Session 31 (night shift): reference data in the database

**Who:** Night shift (Claude Code cloud thread, branch `claude/project-thread-4646ha`)

**Plan:** STATUS task 3, second step of M1 (`docs/architecture.md` "Build order": the reference-data generator). The database gets its own copy of the official calendar, the topic lists and the bell grid, generated from the same JS files the app uses (`schoolCalendar.js`, `topics.js`, `rules.js`), so the two can never disagree (architecture 5 "Private tables" and 14 "Reference data in sync"). Rules involved: 4 (bell grid 7:45–15:00, lunch 11:55–12:25 never bookable, official CPF calendar), 6 (public repo: the calendar is the one public exception; no names), 9 (later functions read these tables instead of trusting the browser).
- **Changes:** a hand-written migration creates the `private` schema (never reachable from the browser) and four tables: `school_years`, `days_off` (source `calendar` or `closure`), `topics`, `slot_starts` (each start time with its bell period). A generator script (`npm run gen:reference`) writes a migration that fills them, plus a database test that checks the database matches the JS. Re-running it only touches `calendar` rows, so a sudden closure stays.
- **Not changed:** no screen, no `public` table, no booking rule, no change to `rules.js`, `dates.js`, `topics.js` or `schoolCalendar.js` logic.
- **Risks:** migrations are permanent once applied to a hosted project; nothing is applied to `cio-dev` (Nadim does that later). Until `private.cancel_day` exists, a calendar update can't cancel bookings on a new holiday: the generated migration refuses to run once a bookings table exists, so the generator must be updated first.
- **Proof:** JS tests (validation refusals, the generated files are up to date, CI fails otherwise), generated pgTAP sync test, hand-written pgTAP tests on the grid (11:55 and anything crossing a bell or lunch absent, for all five lengths), the private schema closed to browser roles, constraints refusing bad rows, a closure surviving a re-run. Nothing for Nadim to click: no screen changes.
- **Codex:** these private tables are part of the database schema, so Codex checkpoint #2 reviews them with the main tables (next step). Not a checkpoint on its own.

**Done**
- `supabase/migrations/20261219000000_private_reference_tables.sql`: the `private` schema (no right for `anon`, `authenticated`, `service_role` or `authenticator`) and `school_years`, `days_off`, `topics`, `slot_starts`, with row-level security as a second lock and checks that refuse a slot crossing its bell, at lunch, outside 7:45–15:00, or of a length she can't pick.
- `scripts/reference-data.mjs` + `npm run gen:reference`: builds the rows from the JS files, refuses a wrong calendar (missing first/last day, no or two Toussaint breaks, a Toussaint break without 1 November, impossible dates, overlapping years or days off, a day off outside its year, odd characters in a label), unknown or repeated topics, and a bell grid that disagrees with `daySlotTimes()`. Writes `20261219000001_reference_data.sql` (MERGE statements: rerunnable, never touch closures) and the sync test `10_reference_data_sync.test.sql`.
- Tests: 20 new JS tests (`scripts/reference-data.test.js`, incl. "the committed files are up to date"); 11 generated + 33 hand-written database checks. Checked that they fail on a changed topic, a lunch slot, a closure already present and a private function left runnable; and that the generated migration refuses to run once `public.bookings` exists.
- Results: `npm test` 199 (198 pass, 1 skipped = private Pronote PDF), lint 0 errors (4 old warnings), build OK, `npm run test:db` 52/52.
- Reviews: `code-reviewer` and `security-privacy-auditor`, nothing blocking. Fixed: lunch refused by the table itself; closures never name a school year; labels refuse `$`, `\` and invisible characters; whole-number slot lengths; duplicate topic ids; the Toussaint break must include 1 November; tests for the API roles, private functions, sequences and default privileges; a bigger re-import test (closure on a calendar date, topics reordered, a slot changed and removed); `2026-27` → `2026-2027` and `period` → `period_start` in `architecture.md`; STATUS notes below. Not taken: the auditor's per-schema `alter default privileges ... revoke execute`, because Postgres can't remove the "everyone may run new functions" default for one schema only (checked: it is a no-op); instead every function migration must revoke, and a test fails otherwise.

**Known issues / notes**
- Don't apply these migrations to `cio-dev` before Codex #2.
- When `bookings` and `private.cancel_day` are built, the generator must call `cancel_day` for new calendar days off (STATUS task 3).

---

## 2026-12-18 · Session 30: the proviseur's go, the counselor's answers

**Who:** Nadim + Claude Code (branch `docs/counselor-answers-2026-12-18`; docs only, no app code)

**Done**
- Read the proviseur's go and the counselor's two e-mails (her answers to the rules e-mail). Recorded in `docs/decisions.md` and `docs/STATUS.md` (with a hold on the tables, time functions and approval logic until the design is updated).
- Drafted Nadim's reply to the counselor (in the chat, not in the repo: it names her).

**Impact on the design (applied later the same session)**
- **Auto-accept at the cutoff** (biggest). `architecture.md`: `effective_status()` (a pending request on a locked day reads as confirmed, not refused), tick step 1 (accept + « confirmé » e-mail, `auto_declined` becomes `auto_accepted`), the one-booking check, `cancel_my_booking` (such a booking now needs the late-cancellation reason), `answer_request` / refusing afterwards (simplest: reuse her « Annuler » with a kind e-mail), her « Liste définitive » card, the e-mail list (10), tests R9 and section 14. `v1-scope.md` item 5, `rules.md` if it names the decline. Demo store: `cutoffSummary`. Codex #2 and #4.
- **Cutoff 13:35** (confirmed by her the same day). Allowed values: add 13:35 (schema `cutoff_time` check, `SettingsSheet.jsx`), default 13:35, list at 13:40; « 15:00 / 15:05 » in `rules.md` rule 4, `v1-scope.md`, `CLAUDE.md`, `architecture.md` 7.3 and the 14:59/15:00/15:01 tests. Codex #4.
- **7:45 closed by default, like protected time; she can open it.** « Ouvrir la journée » makes 7:45 protected instead of open; small rule in `rules.md`/`v1-scope.md` and `set_cell`/`open_day`.
- **Title « RDV au CIO ».** `index.html` and the app header (M2).
- **Roadmap:** no new milestone. All of it fits M1 (design + server) and M2/M3 (screens), before the pilot. Calendar (M4b): she agreed to busy/free only, no design change. **Longer sessions (new):** a student asks for up to two slots in a row, no extra e-mail for her; design to choose with Nadim.

**Later the same session:** her follow-up answers (13:35; 7:45 protected by default; Calendar busy/free OK; longer appointments) and Nadim's design for longer appointments (next slot stays bookable; unanswered → 25 min). All applied to rules, scope, roadmap, `CLAUDE.md` and the design (`architecture.md`: `auto_accepted`, `long_reason` / `long_status` / `part_of`, `accept_long`, new tests). Then Nadim added honest friction: a link to one screen with a required reason (fixed list, « Autre » ≤ 30 characters, « N'écrivez rien de personnel »); rule 2 updated. `npm test`: 179/179. **Codex checkpoint #2 + #4 pending** on these changes.

**Decisions:** see `docs/decisions.md`, 2026-12-18.
- **Night shift (Nadim):** PR #33 merged. `npm install` works on Nadim's PC, but Smart App Control blocks `supabase.exe` (like oxlint): the database tests run in CI and the cloud only. [PROPOSAL] approved: `docs/cloud-project.md` step 7 asks for merge checks, not a second local review. Parked for M2: 2–3 independent night pull requests.
- **Codex review back** (`docs/reviews/2026-12-18-counselor-answers.md`): 6 blocking + 9 should-fix, all verified and real, none disputed. Fixed in the design: one booking per appointment + `slot_holds` (replaces the `part_of` row), whole-appointment end time and cancelling, a day lock, one shared settlement `private.settle_day`, `accept_long` rules and retries, reason constraints, bell periods, calendar update, tests; stale 15:00 instructions in the definition of done and the 3 reviewer agents. Nadim answered Codex's 4 questions (approval on by default; 25-min weeks only; « Refuser » = extra time only; student e-mail + reminder state the length).

---

## 2026-12-18 · Session 29 (night shift): database setup for M1

**Who:** Night shift (Claude Code cloud thread, branch `claude/project-thread-flqhcd`)

**Plan:** STATUS task 3, first step of M1 (`docs/architecture.md` "Build order": set up `supabase/` + CLI + the CI database job). Rules involved: 5 (free tools only), 6 (public repo: names only in `.env.example`, fake data only), 9 (the database tests that will prove every rule start here). No table, no migration, no sign-in yet. Check: `npm test`, `npm run lint`, `npm run build`, `npm run test:db` locally, then CI's new `database` job green.

**Done**
- Supabase CLI added as a dev tool, pinned at **3.7.0** (approved in the design, choice 14; it ships its own binary for Windows ARM, so it runs on Nadim's Surface).
- `supabase/` folder: `config.jsonc` (local stack: e-mail sign-in off, anonymous off, Realtime and file storage off, local addresses on the Vite dev server), `migrations/` (empty), `seed.sql` (empty, fake data only), `tests/database/00_setup.test.sql`, a short `README.md`.
- First database tests (pgTAP, 8): Postgres 17, the Asia/Beirut time zone, and six guards on everything later added to `public` (what the browser can reach): row-level security on every table; views run with the caller's rights; no materialized views or foreign tables; signed-out visitors get no right at all (column rights included) and can't run any function; signed-in users never write a table directly. Each guard checked to fail on an object made without its lock, and to pass on a correctly locked one.
- GraphQL endpoint off locally (`api.schemas` = public only; architecture 6). Checked on the running local stack: no sign-in method is on, an e-mail sign-up is refused (`email_provider_disabled`).
- `.env.example` (names only), `npm run db:start / db:reset / test:db / db:stop`, CI job `database`.
- `docs/architecture.md`: `config.toml` → `config.jsonc` (3 places), and `db push --remote` (CLI 3 pushes to the local database without it).
- Reviews: `code-reviewer` and `security-privacy-auditor`, nothing blocking. Fixed: guards widened (column rights, writes, views, functions), `.gitkeep` in `migrations/`, README warnings on `--remote` and `config push`. Not taken: switching off Supabase's automatic access to new tables only locally (`auto_expose_new_tables`), because cio-dev and production keep it on; a local-only switch would hide a migration that forgets to revoke. Migrations revoke it themselves, and the guards check it.

**Known issues / notes**
- The CLI's version 3 writes `supabase/config.jsonc`, not `config.toml` as `docs/architecture.md` says. Same settings, new file format.
- Google sign-in is not configured yet (sign-in step, Codex #3). Until then nobody can sign in to the local stack.
- The new CI job `database` is not a required check yet: GitHub only requires `check`. Nadim can add it in the `main` ruleset.
- Local telemetry: the CLI sends anonymous usage data from PCs unless `SUPABASE_TELEMETRY_DISABLED=1` is set (CI sets it).
- `cio-dev`'s Postgres version not checked (the connector refused the read): to confirm it is 17 before the first `db push`.

---

## 2026-12-08 · Session 28: meetings given in person

**Who:** Nadim + Claude Code (branch `docs/manual-booking`; docs only, no app code)

**Plan:** Nadim asked whether the plan covers every double booking before M1 starts. The race cases R1–R12 are covered on paper (tests written in M1). The real gap is walk-ins (R13): they stay possible after the launch, and the plan only asked her to close the slot. Nadim's fix: she records the meeting in the app. Rules involved: 1 (as quick as closing the slot), 2 (a typed name of a minor), 8 (a new screen element, look approved first), 9 (the server keeps the time from online booking). Check: `npm test`, CI green on the pull request.

**Done**
- `docs/v1-scope.md`: counselor item 12, « Ajouter un rendez-vous »; student item 6 points to it.
- `docs/rules.md` rule 2: the typed name is listed as the second free-text exception, and deleted at year end; rule 9 lists its length check.
- `docs/architecture.md`: `source` and `in_person_name` on `bookings`, `topic` optional for in-person meetings, an index for their retries; `add_in_person_booking`; its rule in 7.2; in 7.5, the race with a student booking online and two counselor accounts creating a slot in the same empty cell (the no-overlap rule's refusal is caught, never a raw error, never undoing a copy); no reminder, no e-mail, shown in her list and calendar; tests in 14, including the no-overlap rule on its own; privacy table.
- `docs/roadmap.md`: M3 and the minimum pilot include it; the pilot briefing now says to record walk-ins, and to close any other time she commits to outside the app until M4b.
- `docs/decisions.md`: Nadim's four answers.

**Decisions** (Nadim's, also copied to `docs/decisions.md`)
- « Ajouter un rendez-vous » in V1 and in the pilot; name typed by her, optional; topic optional from the list; rule 2 updated.

**Known issues / notes**
- Claude's details, **confirmed by Nadim** after PR #23 (merged): name at most 40 characters; « Autre » left out of her topic list (no extra free text); allowed on protected time; allowed past the cutoff and beyond the horizon.
- Codex checkpoints #2 and #4 cover this with the first tables. The screen's look is shown to Nadim before M3 builds it.

---

## 2026-12-08 · Session 27: decisions on Khaled's review

**Who:** Nadim + Claude Code (branch `docs/khaled-review-decisions`; docs and the lint config only, no app code)

**Plan:** merge Khaled's review (PR #19), walk Nadim through each item with a recommendation, then write his decisions into the design, the scope, the roadmap and STATUS. Rules involved: 1 (no extra work for her: first sign-in, sick day), 2 (timetable stays the student's), 8 (the new button's look), 9 (effective status read on the server). Check: `npm test`, CI green on the pull request.

**Done**
- Khaled's review merged (PR #19, CI green).
- Nadim's decisions recorded (`docs/decisions.md`, 2026-12-08) and applied in `docs/architecture.md` (4.3, 5, 6, 7.2, 8, 9, 10, 14, 16, 19), `docs/v1-scope.md`, `docs/roadmap.md` (M0 closed, Netlify site → M5, pilot e-mails, success measures, briefing on walk-ins, `cio-dev` on the handover list) and `docs/STATUS.md`.
- `.oxlintrc.json` ignores `.claude/**` (the design-skill scripts).
- The counselor's notification address added to `CLAUDE.local.md` only.
- `npm test`: 179 pass on Nadim's PC.

**Decisions** (Nadim's, also in `docs/decisions.md`)
- « Déplacer » out of the pilot and marked not finished: she moves blindly, since she can't see when the student is free. In the pilot she can only cancel.
- Timetable import stays optional (making it compulsory was weighed and dropped: it doesn't let her see it, it blocks shy students on phones, it can't be checked, and it changes what the school approved).
- All of Claude's recommendations on Khaled's review accepted, except pilot access (item 9), which stays OPEN: Nadim prefers every CPF account and will talk to Khaled first.

**Known issues / notes**
- Khaled's "179 → 178 + 1 skipped" is machine-dependent: the skipped test needs the private Pronote sample PDF, which only Nadim's PC has.
- Local `npm run lint` fails on Nadim's PC: Windows Smart App Control blocks oxlint's native file. CI runs lint.
- No new Codex checkpoint for this docs change: the schema changes (her notification address, counselor rows before sign-in, booking reads, `cancel_day`) go to Codex #2 with the first tables, and `cancel_day`'s booking logic to Codex #4.
- Her notification address is one of the shared CIO mailboxes: the e-mails carry students' names and late-cancellation reasons, so IT's answer on who else opens that mailbox matters (already in the IT draft).

**Later the same session: Codex review of these decisions** (asked by Nadim; branch `docs/codex-decisions-fixes`)
- Review saved: `docs/reviews/2026-12-08-architecture-decisions.md`, with Claude Code's notes on each finding.
- All 12 findings checked against the design and the demo code (`useDemoStore.js` `cutoffSummary`, `CounselorView.jsx` toast and holiday check, `WeekView.jsx` day-off label): all real, none disputed. All fixed in `docs/architecture.md` (4.3, 5, 6, 7.4, 7.5, 8, 9, 10, 14, 16, 19); roadmap M4 row aligned.
- Nadim: the « Liste définitive » e-mail is required in the pilot (rule 4 kept, no exception); Codex's two questions confirmed as applied. Recorded in `docs/decisions.md`. PR #21 merged.
- Then Nadim: **approval mode is in the pilot**, and **the pilot is open to every CPF account** (branch `docs/pilot-approval-access`). `CLAUDE.local.md` sent to Khaled. The Supabase invite can't be sent from Claude Code's tools: Nadim does it in the dashboard.
- Then Nadim: class fallback = option c for the pilot only, **only with IT's permission** (a question for the IT message); she gets **at most one e-mail a day** when requests are waiting. PR #22 merged.

---

## 2026-12-08 · Session 26: review

**Who:** Khaled + Claude Code (branch `khaledsandbox`; no app code changed)

**Goal:** Khaled's first session: get to know the project, then review the technical design, the V1 scope as an MVP for the pilot, and M0.

**Done**
- Repo cloned on Khaled's PC; Node 24.14.1 checked; `npm test` 178 pass + 1 skipped (179), lint exits 0, build OK.
- New review: `docs/reviews/2026-12-08-architecture-khaled.md`, in 4 parts:
  1. design gaps left after Codex #1: no recipient for her e-mails among her 3 accounts; no fast path for sudden closures; direct reads still show raw `pending`; her first sign-in shows the student screen; nothing starts `calendar-sync`; approval mode switched off with requests waiting. Plus stale lines (Q10, Q12) and risks (Gmail token revoked on password change, year-end "not used" undefined, `cio-dev` missing from the handover list);
  2. the V1 scope as a pilot MVP: all "at once" e-mails in the pilot; approval mode and moving could wait; a « cancel the day » action (sick day, closures, Q12); walk-ins; pilot success criteria; the Terminale-only rule can't apply in January;
  3. M0 checked: demo freeze verified (a fresh build of `demo-final` gives the same file names as the live demo), CI green, `main` rules, Netlify site missing (blocked on IT);
  4. pilot access (open to all CPF accounts vs a pilot list) and 13 real-world race / double-booking scenarios, 6 of them not yet in the design's tests.

**Decisions** (Nadim's, also copied to `docs/decisions.md`)
- None. Everything in the review is a finding or a [PROPOSAL] for Nadim.
- Noted from Khaled: the pilot is a small group of Terminale students (already the roadmap's plan).

**Known issues / notes**
- Khaled needs: `CLAUDE.local.md` (privately, not through GitHub), an invite to `cio-dev` (Supabase) and to the Vercel team (previews are behind a Vercel login).
- To decide before the first M1 tables: review items 1, 3, 4 (they change the schema, Codex #2), and pilot access (item 9).
- [PROPOSAL] close M0 and move "Netlify site" to M5; ignore `.claude/**` in `.oxlintrc.json`; add `.env.example` at M1.
- Khaled's PC is x64: Docker Desktop and the local Supabase stack should run there (unlike risk 11 for the Surface ARM). Neither is installed yet.

---

## 2026-12-05 · Session 25: quality audit

**Who:** Nadim + Claude Code

**Goal:** look at the whole project with fresh eyes (design, code, pipeline, settings) and find what to improve before real students use it. Change nothing for the sake of it.

**Done**
- Audit: design, code, CI, GitHub security settings, dependencies, checked against current sources. Solid already: the design, `main` protection, secret scanning and push protection, 0 open alerts, `npm audit` clean, `cn` is shadcn's official package.
- Found and approved (see `docs/decisions.md`): Google refuses sign-in inside apps' built-in browsers (Instagram, maybe Pronote/Moodle) → help screen at M2; the GitHub scheduled check would be switched off after 60 quiet days → a "dead man's switch" alarm at M5; a maintenance switch and outage plan at M5; Node 22 ends April 2027 → Node 24 pinned.
- Docs that contradicted Nadim's decisions fixed: "one counselor account" (architecture, rules 9, v1-scope, roadmap M1, the security auditor agent), the separate « Rendez-vous CIO » calendar, the design's "DRAFT" status, Q8 "still open", "no Supabase project".
- Minimum pilot written in `docs/roadmap.md`, working date Mon 4 Jan 2027 until the school sets one.
- Dependabot PR #11 (9 minor/patch updates) checked locally (179 tests, lint, build) and merged.
- `.nvmrc` (24), CI reads it, `engines` in `package.json` for Vercel.

**Decisions** (Nadim's, also copied to `docs/decisions.md`)
- All of the above approved; **no privacy notice page**.

**Known issues / notes**
- On Nadim's Surface, Windows Smart App Control blocks the new `oxlint` program from the update ("An Application Control policy has blocked this file"), so `npm run lint` fails locally only. CI lints on Linux. Not worked around.
- The Law 81/2018 sentence for the administration was given in chat; Nadim adds it to the on-hold draft outside the repo.

---

## 2026-12-05 · Session 24: follow-up on the dossiers, pipeline locked

**Who:** Nadim + Claude Code.

**Goal:** check that the 2 Dec e-mail and dossiers cover what the build needs; harden the pipeline.

**Done**
- Reviewed the 2 Dec e-mail and both dossiers. Good as sent. Their answers won't close everything: decisions made after 2 Dec (calendar write, three counselor accounts, no allowed list, a CPF sending mailbox, staff accounts, test accounts) go to IT; the counselor's rules e-mail is still unanswered; IT has hands-on setup to do. Two small errors in the PDFs (diagram says « liste autorisée »; presentation says the list arrives « la veille ») are corrected in the IT draft.
- IT message updated (admin questions removed, the changes since the dossier added, a 30-minute setup meeting before 19 Dec requested). Kept outside the repo (path in `CLAUDE.local.md`); on hold until the administration answers.
- GitHub: `main` protected (PR + green `check`, no force-push or deletion, admins included); `demo-final` tag frozen by a ruleset. CodeQL found already on (0 alerts). PR #16 merged.

**Decisions** (Nadim's, also copied to `docs/decisions.md`)
- See `docs/decisions.md`, 2026-12-05.

**Known issues / notes**
- Reminder to the CPE if no answer from the administration by Thu 10 Dec.
- Database access-rule tests (M1), Supabase security advisors (once tables exist) and Playwright (M2) are still to come.

---

## 2026-12-04 · Session 23: Nadim's answers on the technical design

**Who:** Nadim + Claude Code.

**Goal:** get every choice and question in `docs/architecture.md` (sections 17–18) answered.

**Done**
- All 21 choices and Q8, Q10–Q13 answered and marked in `docs/architecture.md`; logged in `docs/decisions.md` (2026-12-04).
- Design changed where Nadim asked: the timetable is saved with the student's account (`public.timetables`, student-only); several counselor accounts (`private.counselors`); bookings go into her work calendar as private events; free/busy read from her work and personal calendars every minute; personal e-mails (name, topic, time).
- Real counselor addresses stored in `CLAUDE.local.md` only (3 distinct; checked that none is in a tracked file).

**Decisions** (Nadim's, also copied to `docs/decisions.md`)
- See `docs/decisions.md`, 2026-12-04.

**Known issues / notes**
- The rules e-mail to the counselor was sent after the 2026-12-02 meeting; waiting for her reply.
- New questions for IT: which counselor addresses are real sign-in accounts; who else can open the shared CIO mailboxes. For Nadim (before M4b): is her personal calendar inside her CPF account or a separate account?
- Branch `docs/architecture` not pushed yet; merge on Nadim's word.

---

## 2026-12-03 · Session 22: demo freeze checked, technical design drafted

**Who:** Nadim + Claude Code

**Goal:** STATUS tasks 1–3: commit the Claude Code setup, freeze the demo URL on `demo-final`, write `docs/architecture.md`.

**Done**
- Task 1 was already done: the setup was merged on 2026-12-03 (PR #7, CI green), along with PRs #8, #12, #13. STATUS hadn't caught up.
- Task 2, checked and tightened: Vercel deploys from `main` are off (`vercel.json`; merges #12 and #13 made no deployment). The URL was serving the build of `7c5e9db` (PR #8): same app code and runtime libraries as `demo-final`, newer build tools. On Nadim's order, promoted the build of the `demo-final` commit (`4e4e5f4`) to production with `vercel promote`; checked with `vercel inspect` and by loading the page.
- Task 3: `docs/architecture.md` (plan only, no code) on branch `docs/architecture`: sign-in and roles, data model, access rules, every rule enforced by the database, the one-minute "tick", e-mails, Google Calendar, environments, replacing the demo store, tests, privacy, risks, 16 choices to approve, doc conflicts listed without picking. Facts on Supabase (pausing, auth hook), Netlify (credits) and Google (Internal apps) checked in their docs.
- Reviewed by `security-privacy-auditor` and `code-reviewer`; their findings were handled in the design (see the end of `docs/architecture.md`).
- `docs/STATUS.md` rewritten.

- Nadim answered the doc conflicts and questions. Applied to `docs/rules.md`, `docs/v1-scope.md` (incl. the corrected examples table), `CLAUDE.md`, `PRODUCT.md`, `.claude/agents/code-reviewer.md`, `docs/architecture.md` §18, and the stale lunch comment in `src/lib/rules.js` (comment only).

- **Codex checkpoint #1** came back (`docs/reviews/2026-12-03-architecture.md`, run by Nadim). 8 blocking issues and 9 should-fix: all checked against the design and the code, all real, all handled in `docs/architecture.md` (notes per finding at the end of the review file). Main ones: owner check on cancelling, clock read after locks, changing the cutoff hour can't reopen a day, no bookings outside a listed school year, safe retries, checks on moves, "at least once" e-mails, calendar ids kept for the year-end clean-up. Its questions became Q10–Q13; new choices 20–21.

**Decisions** (Nadim's, also copied to `docs/decisions.md`)
- Students see only « Disponible »; horizon = today + 14 days; the same-week rule follows her « Heure limite » (15:00 by default); old cutoff wording replaced (screen texts with the time logic).
- Class and level right each school year; end of year = last day of the official calendar; empty « Liste définitive » still sent, kindly worded; names in calendar events; message previews removed.
- Netlify publishes the live app only on purpose; testing on Vercel pull-request previews.
- The 21 design choices (§17) still wait for approval, except #11 (decided); Q10–Q13 too.

**Known issues / notes**
- Codex checkpoint #1 handled; the design merges once Nadim has answered §17 and Q10–Q13.
- No Supabase project created (Nadim's instruction).
- PR #11 (Dependabot, 9 updates) is still open.

---

## 2026-12-02 · Session 21: Claude Code set up for phase 2

**Who:** Nadim + Claude (chat, working in this folder; no app code changed)

**Goal:** bring the project files up to date after the administration's agreement, and set Claude Code up for the real build.

**Done**
- `CLAUDE.md` rewritten for phase 2 (short briefing + docs map). Old version: in git history.
- `docs/v1-scope.md` now describes the live V1: sign-in, e-mails, Google Calendar (read + write), retention, hosting; the "NOT in V1" list updated.
- `docs/rules.md`: student data source OPEN (no list), retention, data location, no Pronote/Moodle integration, rule 5 (school-paid plans possible), new rule 8 (match `demo-final`) and rule 9 (the server enforces every rule).
- New: `docs/STATUS.md`, `docs/roadmap.md`, `docs/decisions.md`, `docs/definition-of-done.md`, `README.md`, `CLAUDE.local.md` (gitignored: real names).
- Archived: the demo-phase log → `docs/archive/session-log-demo.md`; `apple-design-experiment.md` → `docs/archive/`.
- `PRODUCT.md`, `docs/vision.md`, `docs/edt-import-spec.md`: status lines updated.
- Claude Code: `.claude/settings.json` (permissions), 3 reviewer agents (`code-reviewer`, `security-privacy-auditor`, `qa-tester`), 4 routines (`/start`, `/feature`, `/ship-check`, `/wrap-up`), 2 path-scoped rules (`.claude/rules/`).
- **New time rules** written into `docs/rules.md` (rule 4) and `docs/v1-scope.md` with examples: cutoff exactly 2 calendar days before (weekends and holidays included), same-week bookings only before 15:00 (agreed with the counselor), the « Liste définitive » also in the app. Not in the code yet (STATUS task 4).
- **Codex checkpoints:** `docs/codex-review.md` (when, how, prompt to paste), `docs/reviews/`, `AGENTS.md` (Codex's entry point); wired into `CLAUDE.md`, `/feature`, `/wrap-up`, `/ship-check`, the definition of done and the roadmap.
- CI: `.github/workflows/ci.yml` (tests, lint, build on every push and pull request).
- `.gitignore` cleaned (duplicates removed; `CLAUDE.local.md`, `.claude/settings.local.json`, `.netlify` added).

**Decisions:** see `docs/decisions.md`, 2026-12-02.

**Known issues / notes**
- Nothing is committed yet. First task next session: review and commit (see `docs/STATUS.md`).
- The 3 Dependabot branches on GitHub are still unreviewed (`hono`, `@hono/node-server`, npm minor/patch).
- `CLAUDE.local.md` exists only on Nadim's PC. Send it to Khaled privately (not through GitHub).

---

## YYYY-MM-DD · Session N: title

**Who:**

**Goal:**

**Done**
-

**Decisions** (Nadim's, also copied to `docs/decisions.md`)
-

**Known issues / notes**
-
