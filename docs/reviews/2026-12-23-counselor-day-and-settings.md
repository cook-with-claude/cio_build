# Codex checkpoint #4: the rest of the counselor's actions (2026-12-23)

_Run by Nadim on branch `claude/project-thread-qq88lm` (commit `54138b5`), compared with `main` (`393de6d`), in Codex's Local mode (offline, Docker stopped). Pasted as Codex wrote it. Claude Code's notes per finding are at the end._

---

Recommendation: hold the merge. I found three blocking issues, including a way to record an appointment after its start and an undo that can affect future availability.

Verified branch claude/project-thread-qq88lm, commit 54138b5, against origin/main. Six commits and nine changed files.

Verification limit: Docker was stopped. The SQL findings below come from tracing the migrations, triggers and tests. I could not reproduce them against a running database.

For readability, I use shortened filenames below.

| Filename | File under supabase/migrations/ |
|---|---|
| day.sql | 20261223000000_counselor_day_and_settings.sql |
| actions.sql | 20261222100000_counselor_actions.sql |
| book.sql | 20261221000000_book_slot.sql |
| tables.sql | 20261220000000_main_tables.sql |
| time.sql | 20261220100000_time_rules.sql |
| sign_in.sql | 20261222000000_sign_in.sql |

Test filenames refer to supabase/tests/database/.

———

## 1. Blocking issues

### B1. A walk-in can still be recorded after its session has started

day.sql:62–65,176–194
41_booking_races.test.sql:1200–1207
docs/architecture.md:331,414–416

The function reads the clock after locking the day, slots, week and counselor account. It then calls is_new_grid_request, whose insert can itself wait for another transaction.

Race 33 actually demonstrates this additional wait with a reused request ID. It tests only what happens when the first transaction commits.

Concrete scenario:

1. One device records a meeting in a different week using request ID X. Its transaction remains open.
2. At 10:04:59, another device accidentally reuses X for today's 10:05 meeting.
3. The second call takes its own locks, reads 10:04:59, then waits on the request ID.
4. The first transaction rolls back at 10:05:02.
5. The second insert succeeds. The session-start check still uses 10:04:59, so the meeting is recorded.

This also affects the midnight check in copy_previous_week at lines 265–269 and the older grid actions using the same helper.

Suggested fix: Serialize competing uses of a request ID before the final caller check and clock read. Alternatively, reserve the ID first and obtain the authoritative timestamp after that reservation succeeds.

Extend race 33 with the first transaction rolling back across the session start. Expect session_started and no appointment.

### B2. Undoing a copy can leave an invisible change that opens a future week

day.sql:273–291,319–326
actions.sql:275–280
docs/architecture.md:437,511–512
docs/v1-scope.md:59,80

Section 8.2 acknowledges that undo does not restore some before_meeting changes. The consequence is worse than described.

Concrete scenario:

1. In week A, the counselor exceptionally opened Thursday at 07:45.
2. In week B, that time was closed. She records a walk-in there. Its before_meeting becomes closed.
3. She copies A into B. Lines 284–289 change before_meeting to null, meaning open.
4. She undoes the copy. The meeting survives, correctly, but its previous state is never restored.
5. She copies B into week C. Thursday 07:45 becomes available online.

The copy in step 3 can even return zero copied slots while making this change.

The claim that these gaps are visible on her grid is incorrect. counselor_slots() returns the current kind, without before_meeting or the copy batch. Her grid looks identical before and after the hidden change.

Suggested fix: Keep the original state of an existing slot immutable when copying into its week. If inheriting last week's availability under an existing meeting is required, record that change as part of the undoable batch, including its previous value.

Add a three-week regression test covering copy, undo, then copy again, especially at 07:45.

### B3. Settlement can confirm a request on a day the school has closed

day.sql:95–106,393–400
actions.sql:520–522
43_counselor_day_and_settings.test.sql:570–579
docs/rules.md:21
docs/architecture.md:500,508,532–539

The earlier review established that a request left on a newly declared holiday cannot be approved. answer_request now enforces that restriction.

The new settlement path bypasses it.

Concrete scenario:

- Wednesday has a pending booking.
- Wednesday is added to days_off while that booking remains.
- On Monday afternoon, the counselor changes the cutoff hour.
- update_settings calls settle_day.
- The booking becomes confirmed, with auto_accepted = true, and retains its hold.

The school-day check at line 97 controls the closure record. It does not control the booking update at line 100.

The new holiday test creates an already confirmed booking. It never exercises this transition.

This is a disagreement between rule 4 and the general settlement instructions in architecture section 9. The current reference-data generator prevents ordinary calendar changes until the closure procedure exists, which limits immediate exposure.

Suggested fix: Preserve the required list record for a day off with appointments, but route its outstanding appointments through closure handling. Do not independently confirm pending requests on that day. Keep the effective-status calculation consistent with that decision.

Test a pending booking, a pending longer request and a confirmed booking on a newly closed day.

———

## 2. Should fix

### S1. A copy can combine two different versions of the previous week

day.sql:261–289
tables.sql:26–29

The function locks the destination week. It reads the source week in two separate statements.

At PostgreSQL's configured transaction isolation level, those statements can see different committed data.

For example, the previous Thursday has two open times. The destination Thursday has a walk-in on the second time. The copy inserts the first time, another device closes the source Thursday, then the copy looks up the second time and finds nothing.

The destination now contains a combination that neither complete version of the source week would have produced.

Fix: Read the source once for both operations, or lock both weeks in chronological order before copying. Add a race against close_day on the source week. Race 34 covers only changes to the destination.

### S2. The separate cancellation IDs allow one ID to authorize two different actions

day.sql:55–73,439–444,474
docs/architecture.md:423–425

An ID already used by add_in_person_booking, set_cell, a copy or a settings change is accepted by cancel_day. The reverse works too.

For example, an ID already used to record a walk-in can subsequently cancel every appointment that day.

Section 7.5 acknowledges the separate tables, but its general guarantee that an ID reused for another action receives bad_request does not hold.

Fix: Use one counselor request registry, including cancel_day, or check both registries under the existing exclusive settings lock and ensure the other actions check cancellation IDs too.

The tests at 43_counselor_day_and_settings.test.sql:289–290,460–462,618–622 miss this cross-table case.

### S3. Year-end deletion creates a more serious retry problem than section 8.2 describes

day.sql:267,310–314,374–380,439–444
docs/architecture.md:521,555

Section 8.2 identifies a possible duplicate error for a September walk-in whose click was deleted in June.

The same deletion rule can also make an old action execute again.

For example:

1. In June, the counselor cancels a September day.
2. The year-end job deletes the cancellation ID because its created_at is in June.
3. She reopens September and students book.
4. An old retry of the June cancellation arrives.
5. The server treats it as a new cancellation and cancels September's new bookings.

Old settings requests can similarly overwrite newer settings. A copied batch can lose its undo record while its slots still exist.

Fix: Define retention for request IDs according to the period during which a retry can still affect live data. Cover future-dated cancellations, copies and settings in the year-end tests.

This is a design issue for the planned deletion job. That job is not implemented yet.

### S4. A copied slot explicitly left open after cancelling a walk-in can disappear

day.sql:210–215,319–323
actions.sql:603–621

Recording a walk-in on a copied protected slot clears copy_batch. Recording one on a copied open slot leaves the batch attached.

Consequently:

- She copies a week.
- She records a walk-in on a copied open time.
- She cancels the meeting with p_close_slot = false, deliberately leaving the time open.
- An older tab undoes the copy.
- The time disappears.

Reversing the cancellation and undo produces a different result, because undo clears the batch on a held slot.

Fix: Decide when recording a walk-in or explicitly leaving its slot open makes the slot her own choice. Clear its batch consistently at that point. Test both orders.

This is another consequence of the before_meeting design that section 8.2 does not fully explain.

### S5. A student retry can return a confirmation that never existed

book.sql:365–369,224–237
day.sql:450–461

The early book_slot retry reads the booking without locks, then reads the settings and clock separately.

A pending Wednesday request can be read just before Monday's 13:35 cutoff, cancelled by cancel_day before 13:35, and then evaluated by the retry just after 13:35.

The retry uses the old pending row and the new time. It can report an automatically confirmed appointment even though the appointment was cancelled before the deadline.

This is a new interaction with the whole-day cancellation path. It does not create a duplicate booking.

Fix: Obtain the retry's booking, applicable settings and effective answer from one consistent read, or re-read the booking under the appropriate locks. Preserve the ability to retrieve a booking whose original slot was deleted.

### S6. Race-test cleanup can delete unrelated local data again

41_booking_races.test.sql:52–58,184–197,1259–1272,1396–1410
supabase/README.md:40

The previous review's cleanup problem has returned in a different form.

The new cleanup deletes every in-person booking and day-cancellation record whose request ID starts with c9000000-0000-4000-8000-, regardless of its date or whether the test created it.

An unrelated fake meeting in January with that prefix survives the initial date checks but gets deleted by the committed cleanup.

Additionally, the suite changes approval mode and leaves it enabled. It saves and restores the original cutoff and timestamp, but does not save the original approval mode.

Fix: Keep an exact list of generated fixture IDs, refuse collisions before setup, and restore every setting changed by the suite. Verify that an unrelated prefixed record survives.

### S7. Some tests do not prove what their descriptions claim

| Location | Problem |
|---|---|
| 43_counselor_day_and_settings.test.sql:659–669 | The test claims to run between cutoff and list. It records a list due at 13:25 and runs at 13:37, twelve minutes afterwards. |
| 41_booking_races.test.sql:1291–1298 | The first is_waiting result is discarded. Both saves request approval_mode = true, which is already true. The test cannot establish which save takes effect. |
| 41_booking_races.test.sql:339–366 | The twenty-student and five-tap tests can pass even if calls execute sequentially. They send asynchronously but have no barrier proving overlap. |
| 41_booking_races.test.sql:149–166,1215–1227 | The result helper discards integer return values. Race 34 checks resulting rows but cannot establish that each copy returned the correct count. |
| 43_counselor_day_and_settings.test.sql:649–657 | The test creates an already-started walk-in on previously protected time, but never asserts that this meeting and its hold survived. |

For the multi-session tests, hold a common lock, verify that every intended participant is waiting, then release it. For the settings race, use different values and assert the final stored value.

### S8. Several risky combinations remain untested

41_booking_races.test.sql:1158–1392
43_counselor_day_and_settings.test.sql:263–287,390–434,491–579,593–675
docs/architecture.md:752–759,768,779,792

I found no direct test for these combinations:

- A walk-in on the second slot of an already granted 50-minute appointment.
- A walk-in competing with accept_long, both orders.
- Copying into an empty cell while a walk-in is recorded there, both orders.
- An actual slot-length change competing with book_slot in a prepared week.
- update_settings competing with cancel_my_booking across the old or new cutoff.
- cancel_day competing with answer_request, set_cell or a week copy.
- Calling settle_day twice directly, checking that the second run changes neither timestamps nor acceptance flags.
- Settlement competing with an hour change, using a simulated timed worker that follows the documented settings-lock convention.
- A copy or undo waiting across midnight.
- Undoing a copy after changing the inherited state of an existing meeting.

The scheduled job itself can wait for M4. The shared settlement procedure can already be tested independently.

### S9. The invisible-character guarantee is incomplete

day.sql:157–170
tables.sql:46–51
src/lib/text.js:24–33
docs/architecture.md:454

I checked the JavaScript validator against Unicode formatting characters. It accepts 19 formatting code points outside its exclusion list, including U+13430, the Egyptian hieroglyph vertical joiner.

The SQL exclusion list also omits these characters.

The documented blanket guarantee against invisible characters is stronger than the implementation. The 40-character limit itself is enforced.

Fix: Decide which formatting characters are permitted, generate the matching JavaScript and SQL lists from one definition, and add corresponding shared examples.

### S10. The architecture contains several stale or overstated claims

| Documentation | Actual implementation |
|---|---|
| architecture.md:274,385,438 | Says settlement occurs before updating settings. day.sql:383–400 updates settings first and passes the saved old hour to settlement. The transaction remains atomic. |
| architecture.md:390 | Says SQL does not compute list times yet. day.sql:95–99 now does. |
| architecture.md:331,317 | Promises one clock read after locking. day.sql:369–373 takes a preliminary date reading and a final authoritative reading. The extra day locked makes the ordinary midnight crossing safe. |
| architecture.md:414 | Describes a universal row-lock order. actions.sql:201–216 and book.sql:545–557 deliberately update other bookings after locking slots. The day lock explains why these exceptions are safe between normal application calls. |
| architecture.md:425 | Describes returning the copy batch. day.sql:245–246,291 returns the number of remaining tagged slots. |
| architecture.md:511 | Says all three accepted gaps are visible on the grid. The counselor read at actions.sql:275–280 exposes neither the remembered state nor the batch. |
| architecture.md:532 | Describes settle_day(D). The implemented helper requires three arguments, and its caller must already have checked the deadline and locked settings. This contract matters when the timed job is built. |

———

## 3. Questions about intent

### Q1. Which length should an empty week receive when she copies?

day.sql:235–239,271–280
43_counselor_day_and_settings.test.sql:404–415
docs/architecture.md:345,437–438
docs/v1-scope.md:69

She changes her setting from 30 to 25 minutes. Copying a 30-minute week into an empty week creates another 30-minute week.

The test explicitly requires this. The demo's copiableSlots agrees at src/state/useDemoStore.js:62–71.

However, architecture section 7.2 says an empty week uses the setting, and V1 says the new length applies to unprepared weeks.

Unsure which promise takes priority. I recommend keeping the existing copy behavior if she expects an exact copy, and documenting that exception beside the slot-length setting.

### Q2. What should individual cancellation restore on a previously protected time?

day.sql:212–215,465–469
actions.sql:616–618
docs/architecture.md:511,515

Whole-day cancellation restores protected time. Individual cancellation with close_slot = true deletes the slot entirely, including its remembered protection.

A later open_day can therefore open it online.

Unsure whether cancelling and closing a walk-in is intended to erase her previous protection. I recommend restoring protection by default when it existed before the meeting.

### Q3. Does a moved holiday retain its original deadline?

day.sql:95–99,393–400
src/lib/rules.js:161–178
docs/architecture.md:508–509

The JavaScript records closures even on holidays. SQL skips holidays with no active booking.

Suppose Wednesday is a movable holiday. On Monday at 14:00 she moves the cutoff from 13:35 to 18:00. Wednesday is then restored as a school day before 18:00.

The JavaScript retains Wednesday's original closure. SQL has no recorded closure and can allow bookings until 18:00.

Unsure whether the newly restored school day should become bookable. The upcoming calendar migration needs an explicit decision and test.

———

## 4. What I checked and found fine

### Booking and time rules

- time.sql:42–81,139–154 enforces the two-calendar-day deadline, exact cutoff, Monday–Sunday same-week rule, horizon, school calendar and Terminale restriction.
- day.sql:393–400 handles moving the cutoff earlier past the current time and later after the original deadline. Looking at today through today + 2 is sufficient for current and future deadlines under an unchanged calendar. Older missed settlements remain the timed job's responsibility.
- day.sql:95–106 preserves previously recorded closing and list times and drops unanswered extensions on both pending and already confirmed appointments.
- day.sql:454–473 uses the appointment's own start time, preserves an ongoing 50-minute appointment whole and removes free open slots.

### Concurrency and retries

- day.sql:37–45,261–264,366–372,432–435 takes multi-day locks in ascending date order. Settings changes and day cancellation take the exclusive settings lock first.
- I found no deadlock cycle among the normal application calls reviewed. The delayed request-ID wait in B1 remains a separate problem.
- tables.sql:280–285,360–398 provides the final guard against overlapping appointment holds.
- day.sql:182–188,374–380,439–445 recognizes successful retries and checks changed parameters within the corresponding request registry.
- day.sql:319–325 preserves held slots during undo and removes their batch tags, preventing a second undo from subsequently deleting them.

### Access and privacy

- day.sql:481–498 restricts the five public functions to authenticated users and revokes access to the private helpers.
- All five public functions use security definer with an empty search_path and check counselor membership.
- actions.sql:56–65 and sign_in.sql:488–497 enforce the linked counselor identity and school domain.
- tables.sql:620–666 denies browser access to the underlying slots, holds and bookings tables. I found no new route for a student to read a walk-in's name or another student's booking.
- day.sql:182–187,219–223 stores the typed name in the booking and omits it from the click registry. Expected refusals use fixed error codes.
- I found no new secrets, real student records, session notes or unrestricted free-text fields in the diff.

I could not verify actual database or platform log contents offline. The existing pre-pilot log check remains necessary.

### Commands and results

| Check | Result |
|---|---|
| git log -1 | Correct commit 54138b5 |
| git log origin/main..HEAD | Six commits |
| git diff origin/main...HEAD | Nine changed files reviewed |
| git diff --check origin/main...HEAD | Passed |
| npm test | 450 passed, 0 failed, 0 skipped |
| Additional offline JavaScript checks | 35,100 cutoff changes and 313,200 school-day cases passed |
| Bell-grid comparison | All 66 SQL reference starts matched JavaScript and their permitted windows |
| Beirut daylight-saving checks | Both occurrences of 23:30 in October and the skipped midnight hour in March confirmed |
| npm run lint | Could not run. Windows Application Control blocked the installed ARM64 oxlint binding, including on retry |
| Docker Desktop and Ubuntu Docker checks | No running Docker engine |
| npm run db:start, npm run db:reset, npm run test:db, Advisors | Not run because Docker was stopped |
| Final git status --short --branch | Correct branch, clean working tree |

I could not independently confirm the 1,495 database test passes reported in the session log.

No files changed, no branches created, no network or hosted Supabase access.

---

## Claude Code's notes per finding (2026-12-23)

Each finding was checked in the code, and the main scenarios were run on the unchanged migration first (Docker was on this time): B1's wait, B2, B3, S2, S4, S9 and Q2 all happened as described. This step's migration is on no hosted database, so it was corrected in place. The earlier ones are on `cio-dev` (PR #53's too, sent on 2026-12-22 at 20:18 Beirut; `docs/STATUS.md` wrongly said it wasn't), so what had to change in them is redefined in this one.

**Blocking**
- **B1: real, but only with an app bug** (one id for two different clicks; a real retry is on the same days, so it waits before the clock). Fixed where every action passes, `private.is_new_grid_request`: a click that had to wait for its own id is refused (`bad_request`). The first three grid actions get it too, unchanged. Test: race 46, the exact scenario with a rollback; the answer is `bad_request`, not `session_started`, since the id is the bug.
- **B2: real.** « Annuler » now takes back what the copy made a meeting's time count as: `slots.before_meeting_batch` marks which copy did it. Codex's first suggestion (never touch it) would bring back a bug the night shift had fixed: a meeting recorded before the week is copied would lose that time in the next copies. Test: the three-week scenario at 7:45. The architecture's « visible on her grid » was wrong; corrected.
- **B3: real, fixed at the source rather than in `settle_day`.** Not confirming the request there would have left the student's screen saying « confirmé » anyway (the effective status), with the database saying otherwise. Instead, a day can't become a day off while an appointment or a request is still to come on it (`calendar_guard`, checked at commit): whoever closes the day cancels its bookings in the same transaction. Until now this was only a written rule. Tests: a confirmed booking, a pending one with a longer request, added first and cancelled after, and race 47.

**Should fix**
- **S1: real.** The copy locks the week it reads too. Test: race 40.
- **S2: real.** One list of clicks for all her actions; `private.day_cancellations`, never used, is dropped. (Our own tests were reusing two ids that way without noticing.)
- **S3: real, design only.** The rule is rewritten in architecture 9, with the tests to write with the job (M4): a click is deleted once its day is over too, and it is more than 30 days old.
- **S4: real.** Fixed in `cancel_booking`: a time left open is her own choice, and no old « Annuler » removes it. Tested in both orders, for a meeting and for a student's appointment.
- **S5: real, tiny, for M4.** Nothing wrong is stored; one answer can be out of date by a moment. The fix is two lines, but means replacing all of `book_slot`, which M4 does anyway for the e-mails (as for S7 of 2026-12-22). Written in architecture 8.1, before the pilot.
- **S6: real.** Exact ids, a collision is refused before anything is written, and every setting is put back. Checked by hand: an unrelated record with the same prefix survives, and unusual settings come back.
- **S7: real, all five fixed.** The twenty students and the five taps are now all seen waiting before they are released.
- **S8: real.** All ten added (races 39 to 47, `43_counselor_day_and_settings`). They found no other bug.
- **S9: real.** The 19 characters are refused on both sides, and a unit test compares the two lists character by character, over all of Unicode.
- **S10: real.** All seven corrected.

**Questions**
- **Q1 (Nadim decides):** kept as built, an exact copy, as in the demo. But a counselor who copies every week would never see her new length, so her settings must say it (M3).
- **Q2 (Nadim decides):** done as Codex recommends: closing the time after cancelling a meeting protects it again if she had protected it, as the whole-day action already did. Easy to undo.
- **Q3 (Nadim decides):** proposed: a holiday moved back to a school day simply follows the hour in force. No closure was recorded for it and no list was sent. To test with the closure line.

Each new protection was removed in turn: every time, a test turned red. One turned nothing red (clearing the copy's mark when a meeting is recorded): it was already covered by `cancel_booking`, so it was taken out.

**After the fixes, `security-privacy-auditor`:** nothing blocking. One real point, measured: her « Annuler la journée » and her settings waited for the settings **row**, which students' calls share, so a script sending bookings in a loop could have kept her waiting until a timeout. They now take a lock where later calls queue behind her (race 48). Also: names from Google are cleaned of the 19 new characters instead of being replaced by the address; the 13-month cap wins over the new rule on clicks; the clicks are in the privacy table.

**`code-reviewer`:** nothing blocking; four points, all fixed. The guard of B3 also covers a school year made shorter (so it is now `calendar_guard`). « Annuler » of a copy also removes a time that only the copy had made protected, once its meeting is cancelled. One half of race 45 proved nothing (its times held appointments). Two docs were out of date.

**Nadim's answers (2026-12-23):** Q1, Q2 and Q3 as recommended above. Recorded in `docs/decisions.md`.
