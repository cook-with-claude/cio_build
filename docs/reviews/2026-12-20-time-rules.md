# Codex checkpoint #4: booking, cutoff and time logic (2026-12-20)

_Run by Nadim on branch `claude/project-thread-dfubg4` (commit `4afc0cd`), compared with `main` (`ad5009c`). Pasted as Codex wrote it. Claude Code's notes per finding are at the end._

---

Recommendation: fix the JavaScript and SQL disagreement before merging. The core date calculations passed my checks, but changing the cutoff hour exposes a discrepancy that the shared tests miss.

I reviewed all 25 changed files and the relevant existing database migrations. No files or branches were changed.

## 1. Blocking issues

### B1. Changing the cutoff hour can reopen a closed day in JavaScript

Files

- src/lib/rules.js:102–105, 127–129, 184–190
- src/state/useDemoStore.js:161–162
- supabase/migrations/20261220100000_time_rules.sql:55–66
- docs/architecture.md:365, 777

The database checks private.days_closed to remember that a day has already closed. JavaScript calculates everything from the current cutoff setting, with no knowledge of previous closures.

I reproduced this scenario using the branch's actual JavaScript functions.

Wednesday 20 January 2027 closes on Monday 18 January at 13:35. At 14:00, the counselor changes her cutoff to 18:00.

| Result | Before change | After change |
|---|---|---|
| Wednesday bookable in JS | No | Yes |
| Cancellation | Reason required | Free |
| List time | 13:40 | 18:05 |
| Cancelled slot available to another student | No | Yes |
| Counselor notified of cancellation | Yes, with valid reason | No |

SQL correctly keeps Wednesday closed if its closure has been recorded.

This conflicts with the approved decision that a closed day stays closed and its list time never moves.

Suggested fix: make the recorded closure and original list time available to the JavaScript rules. Use them for availability, cancellation, counselor tooltips and list previews.

Add a shared regression test covering a cutoff change after closing, including cancellation and the original list time.

This is a confirmed disagreement in the reviewed code. The production booking function has not been built yet, so I am not claiming a live database bypass.

## 2. Should fix

### S1. The application still starts with the wrong cutoff and cannot select 13:35

Files

- src/data/mockData.js:44–48
- src/components/counselor/SettingsSheet.jsx:26
- supabase/migrations/20261220000000_main_tables.sql:101–105
- docs/rules.md:19–20

The database defaults to 13:35. The running application defaults to 15:00, and the counselor's dropdown excludes 13:35 entirely.

On Monday at 14:00, the application therefore offers Wednesday and Thursday bookings that the intended default rules forbid.

Claude explicitly acknowledges this deferral in docs/session-log.md:31. I would accept the deferral for this database checkpoint, but it remains blocking before the pilot.

Suggested fix: define the permitted cutoff hours and default in one JavaScript module. Use it in settings, mock data and the test-case validator.

### S2. Students and the counselor are still told the old booking rule

Files

- src/components/student/MyBookingCard.jsx:87–89
- src/components/counselor/SettingsSheet.jsx:91–95
- src/components/student/availability.js:68–71
- src/components/student/StudentView.jsx:19–23
- src/lib/messages.js:156–157

The student instructions still say Friday is the deadline for Monday and Tuesday. The counselor instructions still say deadlines move to the last school day before a holiday.

Both statements contradict the new implementation.

Additionally, a temporary same-week restriction is displayed simply as « Réservations closes ». A student looking at Thursday on Monday evening could reasonably conclude that Thursday is permanently closed, even though it becomes bookable again on Tuesday morning.

docs/v1-scope.md:124 specifically calls for an explanation of this restriction.

Suggested fix: update the obsolete text and distinguish permanent closure from the temporary same-week restriction. For example:

> Pour cette semaine, vous pouvez réserver chaque jour avant 13 h 35, dans la limite de deux jours avant le rendez-vous.

Use the actual configured hour.

### S3. Adding next year's calendar breaks existing tests

Files

- src/data/schoolCalendar.test.js:68, 108
- src/lib/rules.test.js:224–225
- supabase/tests/database/31_time_rules.test.sql:98–99

Several tests assume that 2026–2027 will always be the last registered school year.

I added a fictional 2027–2028 calendar in memory only and reran the relevant JavaScript tests.

| Result | Count |
|---|---:|
| Passed | 179 |
| Failed | 3 |

The failures concerned the next school day, the next list and the Toussaint restriction during summer.

The two SQL assertions also depend on the absence of the next school year.

Suggested fix: use isolated, explicitly limited calendar fixtures for missing-calendar tests. Test both situations separately, with and without the following school year.

This matters for the handover because src/data/schoolCalendar.js:4–19 explicitly instructs future maintainers to append a school year annually.

### S4. JavaScript can accept missing or differently formatted settings

Files

- src/lib/rules.js:94–105, 113–114, 159–166
- supabase/migrations/20261220100000_time_rules.sql:61–65, 77–81
- supabase/tests/database/31_time_rules.test.sql:72–92

SQL deliberately blocks bookings when the cutoff is missing. JavaScript does not.

I reproduced these results for Wednesday, during its Monday cutoff day.

| JavaScript input | Result |
|---|---|
| cutoffTime: '13:35', at 13:35 | Closed |
| cutoffTime: '13:35:00', at 13:35 | Bookable |
| cutoffTime: null, at 14:00 | Bookable |
| Missing cutoffTime, at 14:00 | Bookable |

The first discrepancy happens because JavaScript compares time strings of different lengths.

The real database integration is unfinished, so I am unsure whether the future data conversion will already remove seconds.

There is a related ambiguity at line 164. An undefined student level bypasses the level check because the counselor's tooltip intentionally omits the level.

Suggested fix: normalize database times to HH:MM at the application boundary, reject invalid settings, and separate the day-only check from the student eligibility check.

### S5. The midnight test cases cannot detect an incorrect date change

Files

- test/rule-cases.json:136–144
- src/lib/ruleCases.test.js:18–23
- scripts/rule-cases.mjs:37–43

The Sunday 23:59:59 and Monday 00:00 examples expect exactly the same answers for all four tested dates.

A mistake that keeps the booking date on Sunday after midnight could pass both cases.

Add 1 February 2027 to the two existing groups.

| Beirut time | Expected result for 1 February |
|---|---|
| Sunday 17 January, 23:59:59 | too-far |
| Monday 18 January, 00:00 | ok |

I verified both expected results against the branch.

Also add a case for Monday evening followed by Tuesday midnight, proving that Thursday becomes bookable again after the temporary same-week restriction ends.

### S6. The shared tests do not cover the list timing or changed-cutoff scenario

Files

- test/ruleCases.js:22–45
- scripts/rule-cases.mjs:38–43
- supabase/tests/database/31_time_rules.test.sql:54–68
- supabase/migrations/20261220100000_time_rules.sql:40–50
- docs/architecture.md:651–656

Every generated SQL example tests private.booking_block. The shared format cannot represent an existing closure, a cancellation result or a list delivery time.

The handwritten SQL test inserts a closure with a hardcoded 13:40 list time. It never verifies that SQL calculates that time.

The database migration itself calculates the cutoff moment only. The five-minute list delay is currently a comment referring to M4.

Suggested fix: add shared examples for recorded closures and cancellation boundaries. When the database list calculation is implemented, test the five-minute delay, changed settings, weekend deliveries and a school closure between cutoff and delivery.

Until then, describe list timing as implemented in JavaScript and planned in SQL.

### S7. An already-open booking dialog can confirm after the deadline

Files

- src/App.jsx:24–27
- src/components/student/BookingDialog.jsx:40–48
- src/components/student/StudentView.jsx:147–155
- src/state/useDemoStore.js:185–195

The availability screen checks the new rules. The booking action itself checks the slot and topic but does not recheck the deadline, horizon or level.

I reproduced a confirmation for Thursday at 15:01 Monday using the demo's 15:00 setting, although studentBookingBlock returned same-week.

A student could open the dialog before the deadline, spend a minute choosing a topic and confirm afterwards.

This is existing demo behaviour. The live booking endpoint must resolve it.

Suggested fix: the future book_slot must check eligibility after acquiring its locks. Show confirmation only once the server accepts the request. Add a test that opens the dialog before cutoff and submits after it.

### S8. The database clock test can pass with the wrong timezone

File: supabase/tests/database/31_time_rules.test.sql:14–31

The live-clock assertion checks only that the returned time is at least 0.3 seconds ahead of the transaction start.

A clock incorrectly running one hour ahead would also pass.

The following daylight-saving assertions test PostgreSQL's timezone conversion directly, independently of private.now_local().

Suggested fix: additionally compare private.now_local() against a live Beirut reference clock with a small permitted difference in both directions. Keep the existing transaction-start test.

### S9. Calendar and availability rules are repeated unnecessarily

Files

- src/lib/rules.js:159–167
- src/components/student/availability.js:10–19, 68–76
- test/ruleCases.js:11–14
- src/components/counselor/SettingsSheet.jsx:26

Maintaining JavaScript and SQL versions is an approved architectural decision. Inside JavaScript, however, there are additional copies of the eligibility checks and permitted cutoff hours.

The settings discrepancy in S1 already demonstrates how these copies can diverge.

Suggested fix: extract a single day eligibility function shared by availability, day notes and counselor tooltips. Keep student-level restrictions separate because Première and Seconde students are supposed to see available slots before Toussaint.

### S10. The reported shared test count is incorrect

Files

- docs/STATUS.md:25
- docs/session-log.md:23
- supabase/tests/database/30_rule_cases.test.sql:11

The session log claims 41 groups and 143 day checks.

I counted 43 groups and 142 day checks. The generated SQL correctly declares plan(142).

The additional JavaScript test checks that every answer category appears. It is not another shared booking example.

## 3. Questions about intent

### Q1. What happens when the counselor moves the cutoff earlier?

References: docs/architecture.md:365, 441–448

Suppose the current cutoff is 15:00. At 14:00 Monday, she changes it to 13:35.

Wednesday was still open when she changed the setting, but its new theoretical deadline has already passed.

Should Wednesday close immediately and its list go out at 14:05, or should the overdue 13:40 list go out immediately?

Recommendation: close immediately and send the list five minutes after the actual closure. Record that decision before implementing update_settings.

### Q2. What should users see when the next school calendar is missing?

References: src/lib/dates.js:56–62, 85–89, src/components/WeekView.jsx:141–145

Dates outside the registered school years are correctly unavailable. However, dayOffLabel() returns null after the final registered year.

The week view can therefore display an empty calendar-off icon without explaining why the day is unavailable.

Recommendation: display « Calendrier scolaire non disponible » until the new calendar is loaded.

## 4. What I checked and found fine

### Time calculations

I independently ran 465,696 booking-rule comparisons covering the registered school year and surrounding dates, multiple cutoff hours, booking distances and student levels. With valid settings and no previously recorded closure, I found zero differences from the specified rules.

I also ran 924 list-preview comparisons, with zero discrepancies under those same assumptions.

| Check | Result |
|---|---|
| Monday closes Saturday | Pass |
| Tuesday closes Sunday | Pass |
| Weekend and holiday cutoffs | Pass |
| Exactly 13:35 is closed | Pass |
| 13:34:59 remains open | Pass |
| Same-week restriction follows the counselor's hour | Pass |
| Later weeks remain available after the hour | Pass |
| Today + 14 days inclusive | Pass |
| Today + 15 days refused | Pass |
| Christmas break and year transition | Pass |
| Both Beirut daylight-saving transitions | Pass |
| Toussaint restriction through 1 November inclusive | Pass |
| All levels eligible from 2 November | Pass |
| Dates outside registered school years refused | Pass |
| List preview at cutoff + 5 minutes | Pass |

Relevant implementation: src/lib/dates.js:9–46, 68–99, src/lib/rules.js:88–205, supabase/migrations/20261220100000_time_rules.sql:31–154.

### Database access and privacy

- The new functions use a fixed empty search_path and caller permissions.
- Execution rights are explicitly revoked from browser and API roles at 20261220100000_time_rules.sql:157–166.
- Existing table permissions and ownership policies remain unchanged at 20261220000000_main_tables.sql:620–668.
- No new student data fields, secrets, student logging or real personal data were introduced by the reviewed changes.
- The database's horizon is constrained to exactly two weeks at 20261220000000_main_tables.sql:105.

I found no new route for one student to read or modify another student's records in this change.

### Concurrency and server enforcement

These remain unverified at application level. The branch deliberately stops before implementing the booking endpoint.

| Protection | Current state |
|---|---|
| Two bookings occupying the same slot | Database primary key exists, 20261220000000_main_tables.sql:280–284 |
| Duplicate request identifier | Unique indexes exist, lines 243–244 |
| Clock read after waiting for locks | Clock helper exists, calling sequence unfinished |
| Same student booking two different slots concurrently | Pending |
| Retry after a lost response | Pending |
| Counselor closing a day during booking | Pending |
| Non-CPF sign-in refusal | Pending |
| Automatic acceptance at cutoff | Pending |
| Actual list email delivery | Pending |

These are documented future steps in docs/architecture.md:373–389, 818 and docs/session-log.md:16, 30–31. I would require their direct database and concurrency tests before the pilot.

### Verification evidence

- 308 targeted JavaScript tests passed using the branch's files loaded in memory.
- 349 JavaScript tests passed in the broader run excluding the private PDF test file.
- The generated SQL matches the JSON and generator.
- git diff --check passed.
- GitHub CI passed tests, lint, build, database tests and Supabase Advisors.
- I verified the database CI result remotely. I did not independently run PostgreSQL locally.

Final verdict: one blocking disagreement, ten should-fix findings and two intent questions. Resolve B1 before accepting checkpoint #4. Keep the remaining live booking, authentication and concurrency work explicitly tracked for the following milestones.

---

## Claude Code's notes (2026-12-20)

Each finding was checked in the code (B1 and S4 reproduced with the branch's own functions; S3 reproduced by adding a fictional 2027–2028 year in the working copy, then restoring the file) before any change. No migration changed. Nadim answered the two questions and approved the visible changes in the same session (`docs/decisions.md`, 2026-12-20).

**Blocking**
- **B1: real, fixed.** Reproduced: Wednesday 20 January, hour moved to 18:00 at 14:00 → JS said bookable and "free" cancellation. Now `rules.js` knows recorded closures (`closedDays`, the twin of `private.days_closed`), and `closuresBeforeHourChange` gives what to record when the hour changes: today, tomorrow and the day after (the days whose cutoff is on or before today), each with its real closing moment and list time; later days lock on a later date, so they follow the new hour. (Recording today and tomorrow too came from `qa-tester`: without it her tooltips rewrote their closing time with the new hour.) `isLocked`, `dayBookingBlock`, `studentBookingBlock`, `cancellationKind`, `lockMoment` and `nextSummary` all take them, so availability, cancellation, her tooltips and the list preview agree. The demo records them in `updateSettings(changes, at)`. Tests: rules (booking, late cancellation, lock moment, list kept at 13:40/15:05, moving back and forth records nothing more), the store (cancel needs a reason after the change; the list keeps its time), the student screen, and shared examples with `closed` that run on both sides (`private.days_closed` filled just before the SQL check). Cancellation and list time can't be shared with SQL yet (no `cancel_my_booking`, no list computation in SQL): added to the tests of architecture 14 for those steps.

**Should fix**
- **S1: real, fixed** (Nadim: now, not at M2/M3). `CUTOFF_TIMES` and `DEFAULT_CUTOFF_TIME` (13:35) live in `rules.js`; her settings list, the fake data and the shared-example checker use them; a test reads the migration and keeps the list and the default equal to `settings.cutoff_time`. Tests that relied on the old 15:00 default now say 15:00 explicitly.
- **S2: real, fixed.** Both help texts describe the new rule (Saturday for Monday, Sunday for Tuesday, weekends and breaks included, the same-week rule). A same-week day now reads « Réservable demain avant 13h35 » (her hour, clock icon; Nadim's wording choice); « Réservations closes » stays for days past their cutoff. It is true: a same-week day not yet past its cutoff locks at least a day later, so tomorrow before the hour it is open (tested at Tuesday 00:00; `security-privacy-auditor` checked it on every day of the year, every hour). It shows only when the day has an open, free slot (`qa-tester`: otherwise it promised a slot that didn't exist); without one the day reads « Aucun créneau disponible » as before. The list comment in `messages.js` is updated.
- **S3: real, fixed.** Reproduced: 3 failures with a 2027–2028 year added. The missing-calendar tests now use their own two-year fixture (with and without the next year) or the last listed day, whichever it is; the SQL Toussaint tests use `max(last_day) + 15` and a fictional next year inserted inside the test. With a fictional 2027–2028 year added, the only failures left are the two "reference data out of date, run `npm run gen:reference`" checks, which are meant to fail until the generator runs.
- **S4: real, fixed.** Reproduced all four rows. `cutoffHour` reads `13:35` or `13:35:00` as 13:35 and gives null for anything else; a null hour blocks every rule (closed, same week) and the list preview; an unreadable horizon blocks too. The level ambiguity is gone: `dayBookingBlock` (the day only, for the screens and her tooltips) is separate from `studentBookingBlock`, which treats a missing level as `no-level`.
- **S5: real, fixed.** 1 February added to both midnight groups (too-far / ok), and a Tuesday 00:00 group shows Thursday and Friday open again after Monday evening.
- **S6: partly now, partly with the functions that don't exist yet.** Recorded closures are in the shared format now (B1). The architecture now says plainly that list timing is implemented in JS only and that `list_due_at` is computed by `settle_day` (M4), with the list-time tests Codex lists (5-minute delay, changed hour both ways, weekend deliveries, a closure between cutoff and list) added to section 14 for that step.
- **S7: real, deferred to `book_slot` (agreeing with Codex).** It is the demo's existing behaviour; the demo has no server to refuse. Added to architecture 14: `book_slot` re-checks every time rule after its locks, a dialog opened before the cutoff and confirmed after gets `day_closed` / `same_week_closed`, and the screen shows success only once the server accepts.
- **S8: real, fixed.** New checks: Beirut's current offset (from `pg_timezone_names`, another path than `at time zone`) is 2 or 3 hours, and `now_local()` equals the UTC clock plus that offset within 2 seconds either way. The transaction-start check stays.
- **S9: real, fixed.** One day check (`dayBookingBlock`) is used by `isBookable`, the day notes and her tooltips; the cutoff hours exist once. Level checks stay separate, so Première and Seconde still see slots before Toussaint.
- **S10: real, fixed.** It was 43 groups and 142 checks (session 35's entry corrected). Now 47 groups, 153 checks; `31_time_rules` has 41.

**Questions (Nadim's answers, `docs/decisions.md` 2026-12-20)**
- **Q1:** close at once, list 5 minutes after the save (Codex's recommendation). In the design (7.3) and in the JS (`closuresBeforeHourChange`); `update_settings` does the same when it is built.
- **Q2:** « Calendrier scolaire non disponible » (`NO_CALENDAR_LABEL` in `dates.js`) on days before the first or after the last listed year.
