# Codex checkpoint #4, second pass: the fixes to the closure line and the calendar import (PR #57)

_Run by Nadim, 2026-12-23, on branch `claude/project-thread-4gupqt` at `eeb1506`, on the changes since `140adda` (first pass: `2026-12-23-closure-line.md`). Codex's answer as received; Claude's notes per finding are at the end._

---

Recommendation — hold the merge. I reproduced four blocking issues, including a cutoff bypass and a way for a student to change their level after a calendar correction.

Verified claude/project-thread-4gupqt at eeb1506. Reviewed only the changes since 140adda, with the existing functions they depend on.

For readability, closure.sql, day.sql, signin.sql and book.sql below refer to the migrations beginning 20261223100000, 20261223000000, 20261222000000 and 20261221000000, respectively.

## 1. Blocking issues

### B1. An import crossing the cutoff can still reopen a closed day

Reproduced with two PostgreSQL connections.

closure.sql:434–440,467–473
scripts/reference-data.mjs:226–231,260
docs/architecture.md:386,415–418

settle_before_import reads the clock before taking the day locks. add_holiday takes those locks later and reads a different time.

I held the 11 March day lock for 1.2 seconds while importing a moved holiday.

| Beirut time, 9 March 2027 | Actual result |
|---|---|
| 13:34:59.501 | Settlement decides Thursday is still open. |
| 13:35:00.704 | The import cancels Thursday's pending appointment. |
| Immediately afterwards | auto_accepted = false, no days_closed record. |
| After moving the cutoff to 18:00 and restoring the calendar | Another authenticated student's booking returns pending. |

The original 13:40 list disappears too.

The competing lock in this test was deliberately held directly, as in race 49. Normal application writers also take the settings lock, but crossing the boundary between the two clock reads requires no competing writer.

Fix: Follow day.sql:464–472. Acquire the relevant day locks under the old calendar, then read the authoritative clock. Use that same instant consistently for settlement and cancellation. Add this boundary regression.

### B2. Correcting a year's name resets the student's one-time class choice

Reproduced with an authenticated student.

scripts/reference-data.mjs:230–239,271–280
signin.sql:634–644,735–742
book.sql:437–451
docs/v1-scope.md:20, docs/rules.md:29

The import renames the calendar year without updating profiles.class_year.

On 5 October, before Toussaint, I tested a student already registered in Seconde.

| Action | Result |
|---|---|
| Choose Terminale again | class_already_set |
| Book 12 October | terminale_only |
| Apply the generated renamed-year import | Succeeds |
| Book again | class_unknown |
| Choose Terminale | Succeeds |
| Book 12 October | pending |

The rename also leaves existing timetable years unchanged (20261220000000_main_tables.sql:498–503).

Fix: Give the school year a stable identity, or explicitly migrate its dependent references when correcting its name. If neither is implemented, refuse renaming an in-use year.

### B3. Moving the first day later defeats school_year_has_bookings

Reproduced.

scripts/reference-data.mjs:236–237,268–280
docs/architecture.md:578–581
docs/rules.md:10

The guard considers bookings dated on or after the year's current first day. An earlier correction can move bookings outside that range.

1. Record a named in-person meeting for 14 September 2026.
2. Close that day.
3. Import the same year with its first day changed to 15 September.
4. Replace the year with 2027–2028.

The import succeeded. The cancelled booking dated 14 September still contained the typed name. Its original school year was gone.

I also tried changing the start date and renaming the year together. That produced school_year_has_bookings. The same logical correction therefore gives different results depending on the order of imports.

The future year_end_runs guard would prevent the first scenario once implemented, but the current guard does not provide its claimed protection.

Fix: Preserve the booking's original school-year identity, including for in-person appointments. Check that identity when removing a year. Test corrections at both ends of the year.

### B4. Extending an already-deleted year defeats the new deletion design

Reproduced the calendar and booking steps. The deletion job is still a design.

docs/architecture.md:578–582,587
scripts/reference-data.mjs:231–239
day.sql:277–285
docs/rules.md:10

Consider a calendar mistakenly shortened to 16 June.

- On 17 June the planned deletion runs and records that year's year_end_runs entry.
- The calendar is corrected back to 30 June.
- The counselor records a named meeting for 18 June. PostgreSQL accepted this in my test.
- On 1 July the year already has a deletion record. The documented job skips it.

The new meeting survives its school year's end. The 13-month safety cap is too late.

Fix: Define what happens when a year already processed by the deletion job is extended. Either refuse the extension pending an explicit recovery procedure, or schedule another deletion covering the newly admitted dates. Test this before implementing M4.

## 2. Should fix

### S1. A repeated closure command can create an extra closure or cancel a new booking

Reproduced both cases.

closure.sql:218–223,324–335,351–357
docs/architecture.md:422,572

The preview code represents the calendar state. It does not identify a particular execution.

- I closed a day for a strike, previewed another closure for weather, then executed that second command twice. Both executions succeeded with different numbers. Calling off the strike and the last weather closure left the other weather closure active.
- I closed a day, reopened it, opened a slot, booked it as a student and replayed the original confirmation line that same day. It cancelled the new booking.

The second case is particularly relevant after a lost response or when someone reuses SQL Editor history.

Fix: Give each preview a unique operation identifier and remember successful executions through the confirmation's validity period, including after reopening. A retry should return its original outcome or refuse.

### S2. The calendar import still cancels unseen in-person appointments

Reproduced.

closure.sql:467–474,497–502
scripts/reference-data.mjs:259–261
docs/runbook.md:91–96

I previewed 11 March with zero appointments, recorded a meeting in person, then imported Fitr on that date. The meeting was cancelled. The counselor could retrieve it afterwards.

I accept the distinction for manual closures. A newly booked online student receives the planned cancellation message. An in-person student has no address.

I don't accept the import exception as fully resolving B5. The calendar procedure never tells the operator to check again or notify the counselor about meetings added after preview.

Fix: Refuse an import that encounters upcoming in-person meetings requiring cancellation, with a specific error and a documented resolution using the reviewed closure procedure. Alternatively, provide an explicit, reliable post-import reconciliation and notification procedure.

### S3. The several-calendar-files check can fail open

Reproduced using the workflow's shell logic locally.

.github/workflows/send-to-cio-dev.yml:114–131

| Simulated output or failure | Result |
|---|---|
| Two ordinary, distinct calendar filenames | Stopped |
| One calendar filename repeated | Allowed |
| Entirely unreadable output | Stopped |
| One recognized filename followed by an unrecognized migration format | Allowed |
| Two calendar files, simulated sort failure | Allowed |

Line 121 only establishes that something looks recognizable. Line 126 suppresses errors with || true. The checkbox also skips the entire check, including whether the list is readable.

Fix: Always validate the complete pending list. Treat parsing and command errors as failures. Apply the checkbox only to the final decision about multiple successfully identified calendar files.

### S4. The new import makes database tests depend on the actual date

Reproduced by running the generated migration with three simulated dates.

20261223100001_reference_data.sql:18–20
closure.sql:436–440
44_closure.test.sql:63,212
32_cancel_cases.test.sql:38
41_booking_races.test.sql:56–58

| Migration date | Failure |
|---|---|
| 4 January | Closure test 16 expects no recorded days but finds 4 and 5 January. |
| 12 January, 13:36 | The cancellation test inserts an already-recorded 14 January. PostgreSQL returns 23505. |
| 8 March | The race suite refuses to start because 8 March is already settled. |

The current suite passes during Christmas break. CI builds its database from migrations on every run (.github/workflows/ci.yml:28–43).

Fix: Give tests a deterministic initial calendar and clock. Keep the real migration's settlement behavior covered separately. Preserve the race suite's protection against deleting unrelated data.

### S5. The runbook permits a damaging calendar correction when there are no appointments

docs/runbook.md:91–92
closure.sql:81–84
scripts/reference-data.mjs:259–263

The runbook says to stop when a mistaken holiday has appointments.

I instead gave 11 March just one free 08:40 slot. The preview showed zero appointments. I imported the mistaken holiday and then the correction.

The date became a school day again, with no slot.

Fix: Stop for any mistakenly added holiday that would remove availability or cancel bookings. Explain the recovery procedure when the incorrect migration has already reached another project and cannot be edited.

### S6. The reopening instructions still omit possible answers

docs/runbook.md:59–62,78–86
closure.sql:284–288,407–412

An entirely weekend range returns no confirmation line. Reopening a date removed from the school year returns no longer a closure. A missing number returns No closure number …, nothing done.

The instructions don't explain these outcomes. They also say confirmation works for exactly what was previewed, although online appointments may change.

Fix: Document these outcomes, the online-booking exception, and how to recover after losing the closure number. Explicitly tell the operator to verify the dates belonging to that number before reopening.

## 3. Questions about intent

Q1. Does previously protected time survive a shortened year after an in-person meeting was cancelled?

scripts/reference-data.mjs:284–286, day.sql:622–629, docs/decisions.md:7

I protected 08:40, recorded an in-person meeting there, then cancelled it without closing its slot. The slot became open, with before_meeting = protected. Shortening the year deleted it entirely.

Unsure whether Nadim's decision covers that hidden protection. I recommend restoring it consistently with clear_day.

Q2. How much calendar complexity should future maintainers inherit?

scripts/reference-data.mjs:268–280,369–395, docs/architecture.md:580

The year-removal check now reconstructs ownership from mutable date ranges and names. The generated database test contains four copies of the import.

I recommend a stable school-year identifier and a shared database operation for applying validated calendar data. These would simplify corrections, retention and testing.

## 4. Earlier findings

| Finding | Verdict |
|---|---|
| B1 | Partly closed. Original shortening scenario now returns day_closed, with the original list time. The cutoff-crossing import remains vulnerable. |
| B2 | Closed for independent overlaps. Reopening one operation preserves the other. Repeated confirmation remains unsafe. |
| B3 | Closed. Empty-calendar and extended-year cases no longer create the spurious lists. |
| B4 | Not closed. The shortened-end case is covered. Displaced first-day bookings and extension after deletion remain unresolved. |
| B5 | Partly closed. Manual confirmation rejects new and replacement in-person meetings. Calendar imports still cancel them unseen. |
| S1 | Closed for the reported collision. The guard refused my planted cancelled meeting and closure, preserving both. |
| S2 | Partly closed. Ordinary multiple-file detection works. Failure handling and the override need correction. |
| S3 | Partly closed. The generated command protects dates and range. Retry behavior and runbook omissions remain. |
| S4 | Closed. Explicit closure names survive holiday changes, including overlapping closures. |
| S5 | Partly closed. The holiday foreign-key failure is resolved. Renaming still invalidates existing class assignments. |
| S6 | Partly closed. The settled-day regression now tests a real booking. The second test inherits an already-changed hour instead of changing it during closure (44_closure.test.sql:424–429). Outside-year reopening still lacks a committed regression. |
| S7 | Deferral acceptable temporarily. Calendar assertions should follow official dates. Race mechanics remain unnecessarily coupled to those dates. The new date-dependent failures need fixing now. |
| S8 | Closed. Copying skipped obsolete 08:40 and retained valid 10:05. |
| S9 | Deferral accepted until M3. I reproduced the skipped recorded list. docs/architecture.md:546 explicitly requires the correction and test when connecting live screens. |

## 5. What I ran

| Check | Result |
|---|---|
| git log -1 | Correct commit eeb1506 |
| git diff 140adda..HEAD | 15 changed files reviewed |
| git diff --check 140adda..HEAD | Passed |
| npm test | 455 passed, zero skipped |
| npm run test:db | 1,758 passed across 16 files |
| npm run gen:reference -- --check | Up to date |
| Additional PostgreSQL scenarios | Findings above reproduced, including a two-connection cutoff race |
| Workflow shell checks | Multiple-file detection and failure cases tested locally |
| Final database verification | Zero bookings, slots, closures, settled days and test clicks. Normal clock restored. |
| Final Git status | Correct branch, clean working tree |

All additional database scenarios used fake data and rolled-back transactions. No files changed, no branches created, no GitHub or hosted database access. I did not execute the GitHub workflow or the unbuilt deletion job.

---

## Claude Code's notes per finding (2026-12-23)

4 blocking + 6 should-fix, all real. Each was read in the code, not replayed on the old version first; the proof is the new tests, each seen red with the old behaviour put back where the table says « seen red ». Corrected in this step's own migrations, on no hosted database.

| Finding | What was done |
|---|---|
| B1 | The import reads the clock once, after taking the locks of the days that may be closing, and uses that moment to the end. Race 50 crosses 13:35 while the import waits (seen red) |
| B2 | A school year's name is its fixed identity: it must be its two years (`2026-2027`), following each other, checked by the generator and by the table (seen red). A rename can no longer happen |
| B3 | A year can't be taken out while any booking would be left outside the years kept, whichever end moved (seen red). **Not done: a school-year column on bookings;** this check needs nothing more to store |
| B4 | Design only, the job isn't built (M4): a run is recorded for a year **and its last day**, so a year put back is wiped again at its real end. Nadim: the deletion also waits 7 days after the last day of school |
| S1 | The code also counts the closures made so far: any closure voids every line given before it, even once called off (seen red). So two separate dates are looked at and closed one at a time (runbook) |
| S2 | The import refuses a new day off with a meeting given in person on it (`holiday_has_meetings`, with the day; seen red). The day is closed by hand first. This replaces the first pass's answer to B5 for imports |
| S3 | The check is now a tested script (`scripts/waiting-calendar-files.mjs`) that reads the CLI's JSON summary. Anything unclear stops the send, box ticked or not. Tried on the CLI's real output, then on GitHub with the real send of 2026-12-23 (one calendar file: let through). Never yet had to refuse one there |
| S4 | `supabase/seed.sql` (local and CI databases only) empties `private.days_closed` after the migrations. Checked with planted January and March days |
| S5 | Runbook: any wrong day stops the send, appointment or not; what to do if it was already sent. Looking now also counts the free times to remove |
| S6 | Runbook: the missing answers, a lost number, checking the days before calling off. Two tests corrected or added: her hour changed while the day is closed; a day called off outside the school year |
| Q1 | Yes: the import and a closure now remove free times with the same function, which gives protected time back (seen red) |
| Q2 | The year's name is its identity (B2). **Not done: moving the import into one shared database function;** it runs about once a year and is generated and tested as it is |

**Reviewers after the fixes.** `security-privacy-auditor`: nothing blocking. `code-reviewer`: one blocking, fixed: the send check refused every send, because the CLI prints its JSON summary by itself only when an AI agent runs it (`--output-format json` added, with a test). Also fixed from them: a typo in a school year's last day could still rename it (the two years must follow each other); the send check refuses the test seed file; two runbook gaps; the deletion design when a year is shortened twice. **Left as it is:** a day closed before its cutoff, then called off, follows her hour in force: Nadim's answer to Q3 (first pass) for a holiday, applied the same way to a closure.

**Results:** `npm run test:db` 1785/1785, Advisors exit 0, `npm test` 459/459, lint 0 errors, build OK. 11 protections removed or put back as before, one at a time: a test turned red each time.
