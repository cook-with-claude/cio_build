# PR #60 review — `codex-review-60`

**Recommendation: hold the merge.** I found two blocking issues and six issues that should be fixed.

Reviewed commit `24d56be` using the local `origin/main...HEAD` diff. No files or branches were changed.

Below, `student_reads.sql` refers to `supabase/migrations/20261224000000_student_reads.sql`. Database test filenames refer to `supabase/tests/database/`.

## 1. Blocking issues

### B1. The server returns exact times that students cannot currently book

**`student_reads.sql:145–150`**  
**`45_student_reads.test.sql:367–374`**

Rule 2 (`docs/rules.md:13`) says students see only bookable slots and their own booking. `docs/v1-scope.md:83` explicitly says times that cannot be booked are omitted.

The query deliberately includes `same_week` days.

**Scenario:** Monday at 14:00, the counselor opens Friday at 08:40. She closes it again at 16:00. Throughout those two hours, the database returns that exact time to students, although booking it is impossible.

This contradicts the justification in `docs/architecture.md:561` that students would see those times tomorrow anyway.

`book_slot` correctly refuses the booking. The problem is what the read returns.

**Suggested fix:** Return a day-level indication that a free time exists for tomorrow's note. Return individual free slots only on currently bookable days.

```diff
- join days d on d.day = s.date and (d.reason is null or d.reason = 'same_week')
+ join days d on d.day = s.date and d.reason is null
```

The day-level indication must also account for the compatible-only filter when timetable matching is implemented.

Change the test to require the note's information while excluding the individual times.

### B2. A retried timetable action can undo a newer decision

**`student_reads.sql:219–245, 250–261`**  
**`docs/architecture.md:422–428`**

Neither timetable function distinguishes a retry from a new action. The profile lock serializes saves, but it cannot identify an outdated request.

**Scenario:**

1. A student saves timetable A. The database commits, but the phone loses the reply.
2. On their laptop, the student deletes the timetable.
3. The phone retries its original save.
4. Timetable A is stored again without the student choosing to restore it.

The reverse also works. A delayed deletion can erase a newly saved timetable.

There is a separate concurrency problem. While a first save is uncommitted, `delete_my_timetable` can find no visible row, report success, and leave the timetable present once the save commits.

Race 51 (`41_booking_races.test.sql:1735–1751`) covers two saves and account removal. It does not cover these cases.

**Suggested fix:** Give timetable changes a revision number that survives deletion. Lock the same profile in both functions, check the expected revision, and reject stale changes. Keep no previous timetable contents.

Add tests for both retry orders, replacement after a lost reply, and simultaneous save/delete in both orders.

## 2. Should fix

### S1. A refusal in progress at cutoff can temporarily appear as confirmed

**`student_reads.sql:82–99`**  
**`20261222100000_counselor_actions.sql:498–502, 552–557`**  
**`45_student_reads.test.sql:253–275`**

Reading the clock first fixes one ordering problem. It does not cover a counselor transaction that has already decided to refuse a request but has yet to commit.

For example, the counselor refuses at 13:34:59.9. At 13:35, while her transaction remains open, `my_bookings()` can still read the previously committed pending row and report it as automatically confirmed. The refusal then commits.

The existing test performs the refusal inside the clock function, in the same transaction. That cannot reproduce this case.

**Fix:** Synchronize reads of unsettled requests with decisions already in progress, then read the clock and booking again. Add a genuine two-connection race test.

### S2. The two student reads can produce a contradictory screen

**`student_reads.sql:72–99, 121–168`**  
**`docs/architecture.md:569–572`**  
**`src/components/student/MyBookingCard.jsx:203–227`**

Loading both functions together does not give them a shared database snapshot.

Two concrete cases:

- `my_bookings()` returns pending at 13:34:59. `list_bookable_slots()` returns a closed day and 13:35. The existing card offers neither cancellation button because the booking is pending but cancellation is already late.
- The counselor grants 50 minutes between the two reads. The booking can say 10:05–10:55 while the slots response still lists 10:30–10:55 as free.

I reproduced both contradictory states using the existing JavaScript logic. The live store is still unbuilt, so these are integration risks.

**Fix:** Prefer one database response containing bookings, slots, day reasons and a common clock reading. Otherwise, explicitly detect both directions of disagreement and reload before displaying them.

### S3. The server time is ambiguous during Beirut's autumn clock change

**`student_reads.sql:132, 158`**  
**`45_student_reads.test.sql:20–27, 305`**

The response contains a local timestamp without a UTC offset.

I checked these two instants locally using `nowInBeirut`:

| UTC instant | Beirut time |
|---|---|
| 2026-10-24 20:30 | 23:30 |
| 2026-10-24 21:30 | 23:30 |

The response cannot distinguish them. This matters because the live store intends to correct a phone's clock using this value (`docs/architecture.md:777`).

**Fix:** Read `private.now_moment()` once, derive Beirut time from it, and also return the unambiguous instant, for example as Unix milliseconds. Test both occurrences of 23:30.

### S4. Missing settings silently hide existing bookings

**`student_reads.sql:92–99, 151–156`**  
**`45_student_reads.test.sql:454–459`**

`my_bookings()` starts from `public.settings` and joins bookings. With no settings row, it returns an empty list even when the student has an appointment.

Meanwhile, `list_bookable_slots()` can still return that student's held slots through its independent `union all`.

The missing-settings test uses a student without bookings, so it misses the inconsistency.

**Fix:** Handle missing settings explicitly. Preserve access to existing appointments and cancellation, or return a clear configuration error instead of an apparent empty booking history. Test with a student who has a confirmed appointment.

### S5. Adding next year's calendar will break the new tests

**`45_student_reads.test.sql:433–436, 469–490, 526–536`**

The tests assume 2026–2027 is the final listed school year. They also insert `2027-2028` twice in separate test sections.

Once the real 2027–2028 calendar is added:

- July 2027 becomes « Vacances d’été » under the implemented logic.
- The tests still expect « Calendrier scolaire non disponible ».
- The fixture inserts conflict with the existing school-year primary key.

I confirmed the July label change using the JavaScript calendar helper.

**Fix:** Derive the last listed year dynamically and use an isolated fictional year for the transition tests, as `31_time_rules.test.sql:112–124` already does.

Also replace the whole-year check at lines 473–476. It compares the function's output against dates taken from that same output, so missing holidays can go undetected.

### S6. A valid saved timetable can be incompatible with the editor

**`student_reads.sql:233–235`**  
**`20261220000000_main_tables.sql:484–488`**  
**`41_booking_races.test.sql:1737–1745`**  
**`src/components/student/TimetableGrid.jsx:80–92`**

The database accepts a day containing only some period keys. Race 51 explicitly saves days containing only `08:40`.

The editor expects every editable period to exist and destructures `CELL[value]`. A missing value would leave `CELL[value]` undefined.

There is another mismatch. The database accepts `null` for lunch, while the editor treats lunch as permanently free and provides no control to correct it.

**Fix:** Specify normalization in the M2 store. Missing editable periods should become `unsure`, and lunch should always become `free`. Add round-trip tests using both the sparse race fixture and an all-null grid.

## 3. Questions about intent

### Q1. Should a former CPF account retain timetable deletion rights?

**`student_reads.sql:248–261`**  
**`45_student_reads.test.sql:543–548`**  
**`docs/architecture.md:69, 564`**

Section 4.1 requires a profile and school-domain check for every function. Section 8.4 deliberately permits any signed-in account to remove its own timetable.

Unsure whether this exception has been explicitly approved. I would retain the narrowly scoped removal right and document the exception consistently.

### Q2. Should every previous appointment be returned on every refresh?

**`student_reads.sql:99, 152–156`**  
**`docs/architecture.md:324, 562`**

Both reads return every earlier appointment still marked `confirmed`, including previous weeks and months.

The stated justification mentions past days of the week. Section 6 also describes a bounded response.

Unsure whether students need their entire school-year appointment history on every refresh. If previous weeks are meant to remain accessible, consider loading that history when requested.

## 4. What I checked and found fine

| Check | Evidence |
|---|---|
| Returning the complete booking window without date arguments | `student_reads.sql:134–144`. Tomorrow through today + 14 days, using server settings. |
| Reading holidays outside the booking horizon | `student_reads.sql:177–207`. Public calendar information, weekday dates and labels only, maximum 401 days per call. I would accept this design change. |
| Two-calendar-day cutoff, weekends, same-week restriction and horizon | `20261220100000_time_rules.sql:42–93, 139–153`. |
| Server enforcement of booking rules | `20261221000000_book_slot.sql:396–519`. Includes the same-week refusal, level, topic, text limits, availability and longer appointments. |
| Two students competing for one slot, repeated taps and booking retries | `41_booking_races.test.sql:367–447`. Existing tests cover these scenarios. |
| Both halves of a granted 50-minute appointment | `student_reads.sql:151–156`, `45_student_reads.test.sql:228–236, 339–344`. |
| Booking response fields and removal of expired topics | `student_reads.sql:85–99`, `45_student_reads.test.sql:205–249, 278–297`. |
| Timetable data shape and school-year assignment | `student_reads.sql:231–244`, `20261220000000_main_tables.sql:465–503`. |
| Existing account and ownership test coverage | `21_access_rules.test.sql:111–161`, `45_student_reads.test.sql:168–203, 494–519`. |
| Q1/Q2 calendar mapping | Explicitly deferred in `docs/architecture.md:565`. Saving the grid can proceed independently. |

**Local verification**

- `npm test` — 460 tests, 459 passed, one skipped private PDF sample.
- `npm run lint` — exit 0, four warnings in unchanged files.
- `git diff --check` — trailing whitespace at `45_student_reads.test.sql:272`.
- Database tests and race tests were read, not executed, because Docker is unavailable.
- I reviewed the returned data and existing access-control tests. I did not conduct a vulnerability assessment.
- Working tree unchanged. No network or GitHub access.
---

## Claude Code's check of each finding (for Khaled, 2026-12-25)

Codex (GPT-6.3-Astra, maximum reasoning, read-only) was run by Claude Code at Khaled's request, with the prompt of `docs/codex-review.md` plus the pull request's files and its three differences from the design. The text above is as Codex wrote it. Each finding was then checked by reading the code. **Nothing is fixed yet.** The database cases (B2, S1) were not reproduced: no Docker on this PC.

| Finding | Real? | View |
|---|---|---|
| **B1** times of a `same_week` day are sent | Yes, and on purpose (8.4) | **Nadim decides.** `docs/rules.md` rule 2 says students only see the slots they can book. « They see them tomorrow anyway » isn't true if she closes the time meanwhile. No student data leaks and `book_slot` refuses. Either send only « this day has a free time tomorrow », or record an exception. For « Seulement les créneaux compatibles », the note needs to know whether a time fits the student's timetable |
| **B2** a late retry undoes a newer save or deletion | Yes | **Fix before merging.** Architecture 7 says every action must be safe to send again, and her grid got `request_id` for this same reason (Codex #4 B1, 2026-12-22). The harm is smaller here. Also, `delete_my_timetable` doesn't lock the profile, so it can miss a first save that isn't committed yet |
| **S1** a refusal in progress at the cutoff reads as accepted | Yes, very rare | Note it, no lock in a read: nothing wrong is stored and a refresh corrects it. 8.4 already accepts a similar glitch in `counselor_bookings` |
| **S2** the two reads can disagree | Yes | Add both cases to « To do at M2 » in 8.4, which covers only one today |
| **S3** `now` is ambiguous when the clocks go back | Yes: 20:30 and 21:30 UTC on 2026-10-24 both give 23:30 | Small fix now: also return the exact instant |
| **S4** no settings row: bookings look empty | Yes, but the app never deletes that row | Low priority |
| **S5** the tests break with the 2027-2028 calendar | Yes: `school_years.name` is the primary key | **Fix now.** The whole-year test (lines 473-476) also compares the function with itself, so it can't notice a missing holiday |
| **S6** a partial grid breaks the editor | Yes: `is_timetable_grid` accepts missing periods, `CELL[value]` is then undefined | Add to « To do at M2 »: a missing period becomes `unsure`, lunch is always `free` |

**Questions for Nadim**
- **B1:** keep the times (exception to rule 2), or send only the day's note?
- **Q1:** an account no longer on the school's domain can still delete its own timetable. 8.4 says so; we agree. Confirm?
- **Q2:** `my_bookings` returns every past confirmed appointment of the year at each refresh. All of them, or only recent ones?

---

## What was done (Claude Code, cloud thread, 2026-12-25)

B2 was replayed on a local database before the fix: a save sent again brought back a deleted timetable, and a deletion missed a first save still under way. Everything is fixed in this step's migration, which has not been on any hosted project.

| Finding | Done |
|---|---|
| **B1** | Fixed, following rule 2 as written: a `same_week` day sends no time, only `free_tomorrow` (yes or no) for « Réservable demain avant … ». « Seulement les créneaux compatibles » on such a day: to do with Q1/Q2, written in 8.4 |
| **B2** | Fixed with one id per tap, as for her grid, rather than Codex's revision number. The number would also stop a tap lost on its way out and sent again later, but it would refuse a student whose screen is a little old, deletion included, with a new message to word. The id's limit is the one already accepted for her grid: after a network error, the app reloads before sending again. Deleting now takes the same lock as saving |
| **S1** | Left on purpose, written in 8.4 |
| **S2** | Both cases added to « To do at M2 », 8.4 |
| **S3** | Fixed: `now` carries its offset, so the two 23:30 differ |
| **S4** | Fixed: the appointments are listed even without the settings row |
| **S5** | Fixed: the end-of-calendar tests use a year that isn't a real one, and the whole-year test compares with the calendar table. Tried with a pretend 2027-2028 year added: all pass |
| **S6** | Added to « To do at M2 », 8.4 |
| **Q1** | Kept; the exception is now written in 4.1 too |
| **Q2** | Kept as it is until Nadim says otherwise |

**For Nadim, about B2:** the server now keeps, for each tap on « Enregistrer » or « Supprimer » (timetable), a random id, which of the two, and when. Nothing of the timetable, never shown to anyone, 50 at most per student, 7 days (until the student's next tap or the year-end deletion). Rule 2 doesn't name it, so he should know.

Reviewed after the fixes by `code-reviewer` and `security-privacy-auditor`: nothing blocking. The limit of 50 and the year-end line (architecture 9) come from them.
