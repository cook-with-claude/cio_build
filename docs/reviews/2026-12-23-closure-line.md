# Codex checkpoint #4: the closure line and the calendar import (PR #57)

_Run by Nadim, 2026-12-23, on branch `claude/project-thread-4gupqt` at `140adda`. Codex's answer as received; Claude's notes per finding are at the end._

---

Recommendation: hold the merge. I found five blocking issues, including a reproduced cutoff bypass, a way to reopen a day the school is still closed, and a gap in year-end deletion.

Verified claude/project-thread-4gupqt at 140adda, compared with origin/main at 5d291fb. Three commits, twelve changed files.

All 455 JavaScript tests and 1,710 database checks passed on a clean database. Several additional tests reproduced problems outside that coverage.

For readability, I use shortened migration filenames below.

| Short name | File under supabase/migrations/ |
|---|---|
| closure.sql | 20261223100000_closure.sql |
| import.sql | 20261223100001_reference_data.sql |
| day.sql | 20261223000000_counselor_day_and_settings.sql |
| actions.sql | 20261222100000_counselor_actions.sql |
| book.sql | 20261221000000_book_slot.sql |
| time.sql | 20261220100000_time_rules.sql |
| tables.sql | 20261220000000_main_tables.sql |

Database test filenames refer to supabase/tests/database/.

# 1. Blocking issues

## B1. Shortening and restoring a school year can reopen a day past its cutoff

Reproduced against PostgreSQL.

scripts/reference-data.mjs:226–235,264–265
import.sql:21–29,123–124
day.sql:137–149,163–190,492–500
docs/architecture.md:385–386,508,541,891

The import changes the school year's boundaries before preserving the deadlines of days being removed. The calendar guard checks for upcoming appointments, so an open day without appointments can disappear without being settled.

I reproduced this sequence:

| Beirut time, Tuesday 15 June 2027 | Result |
|---|---|
| 13:34 | Thursday 17 June has a free 08:40 slot. |
| 13:38 | Thursday's cutoff has passed. The timed job has not run yet. |
| 13:38 | Import shortens the year to 16 June. Thursday's slot stays in the table. No closure is recorded. |
| 14:00 | The counselor changes the cutoff to 18:00. Thursday is outside the school year, so settlement skips it. |
| 14:05 | A corrected import restores the original school year. |
| 14:05 | An authenticated student books Thursday's old slot. PostgreSQL returns pending. |

Thursday was a school day when its deadline passed. It also lost its 13:40 list.

This differs from the previously settled question about moving a holiday back onto the calendar. Thursday was originally a school day with an expired deadline.

Suggested fix: Under the exclusive settings lock, identify school days that the new year boundaries will remove. Before changing those boundaries, settle any whose deadlines have passed, preserving existing closure times. Keep the guard against outstanding appointments.

Add a regression test with a late timed job, a later cutoff setting and a corrected calendar.

## B2. Calling off a range can remove an independent closure

Reproduced with an authenticated student booking.

closure.sql:175–187,230–243
docs/runbook.md:64–88
docs/rules.md:21

The database remembers only that a date is closed. It cannot distinguish two independent reasons for closing it.

For example:

1. Thursday 21 January is already closed for one reason.
2. Someone closes Wednesday 20 and Thursday 21 for a second incident.
3. Thursday answers already closed.
4. The second incident is called off. The operator follows the runbook and reopens the same two dates.
5. Thursday answers a school day again.

I then opened Thursday at 08:40 through the counselor function and booked it as an authenticated student. The result was pending.

The original closure had disappeared.

The holiday protection solves this problem for a holiday underneath a closure. It does not solve it for two closures.

A stale repeat of a previous reopen command can similarly remove a newer closure.

Suggested fix: Give each closure operation an identifier, retain which dates it covers, and reopen only that operation's dates. A date stays closed while another applicable closure or holiday remains.

At minimum, until that protection exists, change the runbook to reopen only dates newly closed by that particular operation. The current instruction to reuse the entire range is unsafe.

## B3. A late calendar import can schedule lists for days that were never school days

Reproduced.

scripts/reference-data.mjs:226–258
closure.sql:43–45,166–170,193–201
day.sql:137–142
docs/architecture.md:343,508,534,558

Emptying a day before adding its holiday is correct for an existing school day.

However, the generator first adds or extends school years, then inserts their holidays one at a time. During that interval, PostgreSQL temporarily considers the incoming holidays to be school days.

I tested two cases.

- Empty reference tables, with the clock at Monday 8 March 2027, 13:38. Loading the official calendar created days_closed entries for 9 March and 10 March. Both are holidays in that calendar. Neither had previously been a school day.
- An extended school year, beginning Friday 11 September instead of Monday 14 September, with 11 September itself listed as a holiday. Importing it on Thursday 10 September recorded a list due on Wednesday 9 September at 13:40.

The future timed job follows days_closed, including when the calendar says the date is a holiday. It would therefore find lists due for those dates.

Suggested fix: Preserve the calendar's previous state before changing the school years. Settlement for an incoming holiday should depend on whether that date was previously a school day, had an active appointment or was already settled.

B1 and B3 have the same underlying cause. The import needs to distinguish the calendar before the change from the calendar being built.

## B4. Shortening a school year leaves personal data outside the planned year-end deletion

Reproduced the stored-data problem. The deletion job itself is still planned.

closure.sql:47–54
scripts/reference-data.mjs:226–235,264–265
docs/runbook.md:97–99
docs/architecture.md:572–581,829
docs/rules.md:10

The runbook tells the operator to cancel appointments on dates removed from a school year, then run the import again.

That permits the import to succeed, but the cancelled bookings retain their original dates and personal data.

I tested this:

1. The counselor records a named in-person appointment on 17 June.
2. The school year is shortened to 16 June.
3. The first attempt is refused with day_off_has_bookings.
4. The operator closes 17 June and retries.
5. The database now contains a cancelled, named in-person booking dated after the last day of the school year.

The planned deletion removes bookings dated on or before last_day. This booking falls outside that condition. It has no student account whose deletion would remove it automatically.

I also tested replacing the entire year with the next one. After cancellation, the old year could be deleted while the named appointment remained.

The 13-month safety cap does not meet the promise to delete these records at the end of their school year.

Suggested fix: Retain a stable school-year association for bookings, including in-person appointments, or explicitly account for bookings displaced by calendar corrections. Prevent removal of a school year whose required deletion has not yet happened.

Add both scenarios to the M4 deletion tests now, before the implementation assumes that booking date alone is enough.

## B5. The preview cannot protect an in-person appointment added immediately afterwards

Reproduced.

docs/runbook.md:53–70,94–96
closure.sql:47–55,160–164,197–204
actions.sql:286–308
docs/rules.md:4

The runbook's protection for walk-ins depends on the operator looking at the appointments before cancelling them.

The preview and cancellation are separate database requests. The preview reserves nothing.

I ran the following sequence using the runbook queries:

| Step | Actual result |
|---|---|
| Preview 20 January | 0 appointments, 0 in person |
| Counselor records a walk-in | confirmed |
| Operator runs the closure | 1 appointment cancelled |
| Counselor reloads her bookings | [] |

The operator received no warning that the newly cancelled appointment was an in-person one. There is no student address, and the counselor no longer sees it in her ordinary booking list.

The same problem applies to a calendar import between its preview and deployment.

This remains a problem after ordinary student cancellation e-mails exist.

Suggested fix: Make the preview and confirmation agree on the appointments being cancelled. Check the expected state under the exclusive settings lock and refuse with a fixed preview_changed error if a new in-person appointment appeared. A count alone is insufficient because one appointment can replace another.

The durable solution should also let the counselor retrieve school-cancelled in-person appointments through an appropriately restricted read, without requiring a separate handwritten record.

# 2. Should fix

## S1. Race 49 can permanently delete unrelated local test data

Reproduced.

41_booking_races.test.sql:53–64,223,252,1650–1656,1704–1719

The new race setup executes:

delete from public.bookings
where date between '2027-05-10' and '2027-05-28';

The initial safety checks look for slots, recorded closures and particular request IDs. They do not reject an unrelated cancelled booking with no remaining slot.

The cleanup also deletes every closure in the period bearing the label Fermeture test.

I placed two unrelated fake records in the disposable database before running the suite:

- A cancelled in-person booking on 11 May, with an unrelated request ID and no slot.
- A closure called Fermeture test covering the official holiday on 25 May.

After the run, both records were gone. PostgreSQL considered 25 May a school day. Three other race assertions also failed because that holiday had disappeared.

This is a new occurrence of the cleanup problem from the previous review.

Fix: Delete only bookings and closures created by the test. Refuse pre-existing closure collisions before the first committed cleanup. Never remove an existing closure by label alone.

## S2. The known two-calendar-file problem needs a code protection

scripts/reference-data.mjs:245–265,511–545
docs/runbook.md:94–96
.github/workflows/send-to-cio-dev.yml:99–114

I reproduced the stated problem with a pending booking on 11 March:

- The first import moves Fitr from 10 to 11 March. The appointment is cancelled.
- An identical import changes nothing further.
- The corrected import moves Fitr back to 10 March. The 11th becomes a school day again, with the appointment still cancelled and its slot gone.

I would not accept the runbook as the only protection before real bookings.

An individual SQL migration cannot know which migration follows it. The deployment process can see the complete pending list.

The existing workflow already obtains that list and has a dry-run facility.

Fix: Add a deployment check that stops automatic application of multiple pending reference-data migrations capable of cancelling appointments. Require a reviewed final calendar comparison before proceeding.

For a more durable solution, separate loading proposed calendar data from applying its booking consequences, and reconcile against the final calendar once.

This also covers the case where an incorrect file has already reached development and cannot simply be removed from migration history.

## S3. The runbook can cancel a different range from the one previewed

docs/runbook.md:51–70,82–88
closure.sql:144–165,175–191

The operator types the date and number of days separately in the preview and the destructive command.

A likely example is previewing one day and accidentally entering generate_series(1, 11) in the second query. Every valid school day in that range is cancelled before the operator sees the result.

The weekday in the answer identifies the mistake afterwards. It cannot prevent it.

Also:

- The preview counts sessions already started. At 08:55, I obtained one appointment and one in-person meeting in the preview, then appointments cancelled: 0 for that same ongoing meeting.
- The preview does not distinguish dates already closed from dates this operation will close.
- label_invalid and bad_request are missing from the answers table.
- A Saturday inside a listed break takes the holiday branch. I received a holiday (Vacances d’hiver), now a closure too for 13 February, despite the architecture saying weekends receive no write.

Fix: Have the preview produce the exact confirmation command for the reviewed dates, with a short-lived confirmation identifier. Display the final date, existing closures, appointments still to come and in-person appointments separately.

## S4. A custom closure label can be mistaken for an inherited holiday label

Reproduced.

scripts/reference-data.mjs:252–262
import.sql:111–121
closure.sql:179–181

The import decides whether the closure inherited its label from the holiday by comparing their text.

That loses information.

1. A closure on Saint Maron is given the explicit label Fête école.
2. A later calendar calls the holiday Fête école too.
3. The holiday subsequently moves away.

The import replaces the explicitly chosen closure label with Fermeture exceptionnelle.

I obtained exactly that result in PostgreSQL.

Fix: Store whether the closure uses its own label, or keep a nullable custom label separately and calculate the displayed label from it. Do not infer the operator's choice from equality between two strings.

## S5. Correcting a school year's name and adding a holiday can fail

Reproduced with error 23503.

scripts/reference-data.mjs:227–235,240–265
closure.sql:166–170,200–201
20261219000000_private_reference_tables.sql:25–33,39–46

The generator creates the incoming year before deleting obsolete years.

If a year name is corrected while retaining its dates, both old and new rows temporarily cover those dates. The generator knows the intended off.school_year, but private.cancel_day independently searches for a matching year without identifying which one.

In my test, a new holiday was assigned to the obsolete year. Deleting that year then failed with days_off_school_year_fkey.

The transaction rolled back, so no appointments were lost. The correction could not be applied.

Fix: Pass the intended school year from the generator to the calendar-only operation and validate that the date belongs to that named year.

## S6. The promised reopening protection is not actually tested

44_closure.test.sql:214–222,250–270
10_reference_data_sync.test.sql:633–639
docs/architecture.md:526

I tested a deliberately broken version of reopen_day in rolled-back transactions. It deleted the saved days_closed record whenever it removed a closure.

Both test files still passed:

| Test | Result with the broken protection |
|---|---:|
| 44_closure | 72/72 |
| 10_reference_data_sync | 22/22 |

The existing reopening test starts with an unsettled date. It then asks is_locked about two explicit timestamps using an unchanged cutoff hour. The already-settled test never reopens its day.

Fix: Test these separately:

- Close at the original cutoff, change the hour later, reopen, then attempt a real student booking. Expect day_closed and the original list time.
- Close before the cutoff, change the hour while the date is off, then reopen. Verify the agreed current-hour behavior when no settlement exists.
- Remove a closure outside the school year and verify that opening and booking are still refused.

The actual implementation preserved the settled deadline in my independent test.

## S7. A legitimate holiday move breaks tests unrelated to the import

docs/runbook.md:94
src/data/schoolCalendar.test.js:35–37
test/rule-cases.json:192–195
41_booking_races.test.sql:1172–1173,1443–1446,1654–1655

The runbook describes changing the calendar and regenerating the reference data.

Moving Fitr to 11 March also invalidates existing assertions that 10 March is the holiday and 11 March is bookable. Race fixtures create slots on 11 March. A one-day shift of Adha can likewise collide with 18 May, used extensively in the tests.

I verified the changed JavaScript results in memory.

Fix: Separate tests of the published calendar from booking mechanics. Run the latter against a controlled test calendar inside their test environment. Document which shared examples must be updated when an official date changes.

## S8. A bell change can break the next week copy

Reproduced.

scripts/reference-data.mjs:281–296
day.sql:361–371
tables.sql:155–161

The bell guard checks slots dated today or later.

I left an 08:40 slot on Friday, advanced the clock to Saturday, and changed the following bell from 08:40 to 08:45. The import succeeded because the old slot was in the past.

Copying Friday's week into the new week failed with bad_slot_time. The copy still reads the old start times, and the slot trigger rejects them.

There is no invalid booking, but the entire copy fails.

Fix: Validate copied starts against the currently applicable bell grid. Define how incompatible times are handled, and test this transition.

## S9. The existing JavaScript list selection skips a recorded closure on a holiday

src/lib/rules.js:266–273
src/state/useDemoStore.js:337–350
docs/architecture.md:539,558,729–731

This matters when the live counselor screens reuse the existing helpers.

nextSummary chooses the next school day first, then checks whether that date has a recorded list.

I supplied a recorded 10 March closure due at 13:40 on 8 March, with 10 March now listed as a holiday. At 13:38, the function returned 11 March, due the following day.

SQL requires the 10 March list to survive the holiday.

Fix: When connecting the real data, select recorded lists independently of the current calendar. Include an integration test covering a holiday announced between cutoff and list delivery.

The architecture already covers using the booking's own time after its slot disappears. Choosing the correct list date needs a separate change.

# 3. Questions about intent

### Q1. Should a closure on a weekend inside a break be recorded?

closure.sql:175–191
docs/architecture.md:533
docs/runbook.md:78–88

An ordinary Saturday is ignored. A Saturday already listed inside a break becomes a closure and is written to the database.

Unsure whether the intention is to preserve exceptional closures even on dates that can never become school days, or to ignore all weekends.

I recommend ignoring weekends consistently for the manual closure operation.

### Q2. What happens to an open time when a shortened school year is extended again?

docs/architecture.md:541
scripts/reference-data.mjs:226–235
day.sql:363–371

The architecture explicitly accepts leaving free slots after the new end of a shortened year. Those slots automatically become available again if the year is extended and the deadline permits.

Unsure whether the counselor expects her previous availability to return automatically.

I recommend removing free open slots on dates explicitly removed from the school year, preserving protected time, and requiring her to reopen the available times if the dates return. B1's expired-deadline protection is required either way.

### Q3. Are arbitrary closure labels intended to remain available?

closure.sql:122–145,157–159
docs/runbook.md:72
docs/rules.md:7,12–14

The database accepts any clean label up to 80 characters from the operator. Only the runbook prohibits entering a person's name or private reason. The label is intended for both screens and has no defined deletion date.

Unsure whether the school needs custom labels beyond official holidays and a neutral exceptional-closure message.

I recommend the neutral message by default, with a small approved list if the school needs distinctions.

# 4. What I checked and found fine

### Settlement and cancellation

- closure.sql:43–69,193–201 empties an existing school day before making it a day off. This preserves settlement at an expired cutoff.
- Before the cutoff, a closure creates no list. At the cutoff second, it records the original closing time and list due five minutes later.
- An already settled day keeps its original times, including after moving the cutoff later.
- Pending requests, confirmed bookings, granted 50-minute appointments and in-person meetings are cancelled when they have not started.
- An ongoing 50-minute appointment retains both holds, including during its second half. A session starting at exactly the current moment is preserved.
- tables.sql:289–307,336–447 releases holds immediately on cancellation and checks consistency at commit.
- Previously protected times are restored. Already-cancelled bookings retain their original cancellation source.

### The rewritten counselor function

I compared day.sql:515–571 with closure.sql:33–108.

I found no lost caller check, date validation, lock, retry protection, cancellation condition or protected-time behavior.

The extracted helper uses the same supplied clock instant and cutoff. The counselor path still records cancelled_by = 'counselor'. It does not create a school holiday.

### Concurrency

day.sql:38–67
closure.sql:93–106,160–164,230–243
import.sql:16–29

I found no deadlock among the normal application paths reviewed. The exclusive settings lock serializes the closure and import against the relevant booking and grid writers.

In addition to the repository's races, I ran nine extra races using separate PostgreSQL connections:

| First action | Competing action | Result |
|---|---|---|
| In-person booking | Calendar import | Waited, then cancelled |
| Student cancellation | Calendar import | Student remained the cancellation source |
| Grant 50 minutes | School closure | Whole appointment cancelled, zero holds |
| Multi-day closure | Settings change | Settings waited |
| Calendar import | Week copy | Copy respected the new holiday |
| Calendar import | In-person booking | not_school_day |
| Student booking | Calendar import | Booking cancelled |
| School closure | Student cancellation | Returned the cancelled booking |
| Calendar import | Student booking | not_school_day |

Each second action was observed waiting on the first connection's lock.

I also verified that an error during a multi-day statement rolled back the earlier cancellation, including its removed slot and hold.

### Calendar, time and access

- An ordinary one-day holiday move cancelled the correct appointment and restored the previous date as a school day. Repeating the same import caused no further cancellation.
- A closure survived holiday removal and renaming in the ordinary cases. Reopening a holiday restored its calendar source and school year.
- A day outside every school year remained unbookable after reopening.
- I checked Saturday at 13:34:59 and 13:35 for a Monday appointment, and the 28 March Beirut daylight-saving transition. The resulting UTC moments and local list times matched.
- The generated SQL doubled apostrophes correctly. Dollar delimiters, backslashes and the tested invisible characters were rejected.
- The three new private functions had execution rights for postgres only in the test database. The replaced public function retained its authenticated grant, fixed search path and counselor checks.
- I found no browser path to supply the school cancellation source, execute the private closure functions or read another student's booking through this change.
- I found no new secret, real-person fixture, session note or student identifier in the import notices.

### Commands and results

| Check | Result |
|---|---|
| git log -1 | Correct commit 140adda |
| git log origin/main..HEAD | 3 commits |
| git diff origin/main...HEAD | 12 files reviewed |
| git diff --check origin/main...HEAD | Passed |
| npm test | 455 passed, 0 failed, 0 skipped |
| npm run gen:reference -- --check | Up to date |
| npm run lint | 0 errors, 4 warnings in unchanged UI files |
| Full PostgreSQL test suite | 1,710/1,710 passed across 16 files |
| Additional concurrency tests | 9 executed, no deadlock |
| Additional calendar and regression tests | Findings above reproduced |
| Final Git status | Correct branch, clean working tree |

Database verification detail: Docker Desktop was running, but the existing local database ended at migration 20261223000000. I created a disposable database inside the same local Docker container, loaded the project's migrations, and ran the pgTAP files directly through PostgreSQL instead of running npm run test:db against the outdated database.

I removed the disposable database afterwards and verified that the original database retained its previous migration version and zero bookings.

No repository files changed, no branches created, no external network, GitHub or hosted database access

---

## Claude Code's notes per finding (2026-12-23)

5 blocking + 9 should-fix, all real. B1 to B5, S2 to S5 and S8 were replayed on the local database before fixing (of B3's two cases, the longer school year; the empty tables are now a test); S1, S6, S7 and S9 were read in the code. Everything was corrected in this step's own migrations, on no hosted database. The functions Codex names `private.cancel_day` and `private.reopen_day` are now `private.preview_closure`, `private.close_days`, `private.reopen_closure` and `private.add_holiday` (architecture 8.3).

| Finding | What was done |
|---|---|
| B1, B3 | Same cause. The import first settles the days already closed, under the old calendar (`private.settle_before_import`), then changes the years. A new holiday never records a closed day |
| B2 | Closures are numbered (`private.closures`) and called off by number. A day stays closed while another covers it |
| B4 | The import refuses to drop a year whose bookings are still there (`school_year_has_bookings`), those left after its end included. The year-end deletion (M4) goes up to the next year's first day, or takes everything if none is listed. **Not done: a school-year column on bookings;** the date range does the same with nothing more to store |
| B5 | Looking gives the exact line to run, with a code checked under the lock: refused if a meeting in person was added since. The counselor still reads those the school cancelled. **On purpose, an online appointment booked meanwhile doesn't refuse the line:** its student gets an e-mail (M4). The calendar import has no such code: a migration can't be confirmed by hand, and she still reads those meetings |
| S1 | The race file refuses to start if an appointment or a closure is already on its days in May. Checked with a planted record: refused, record kept |
| S2 | « Send to cio-dev » refuses two calendar files at once unless a box is ticked, or if it can't read the list. Tested on made-up lists only, not on GitHub. Production's procedure (M5) needs the same |
| S3 | Same line as B5; started sessions are no longer counted; the answers table is complete |
| S4 | The chosen name is stored apart; the name shown is worked out in one place |
| S5 | `add_holiday` takes the school year by name |
| S6 | Two tests added; Codex's broken version now turns red |
| S7 | **Written down, not rebuilt:** `supabase/README.md` lists the tests that name a real date. Those tests also prove the published calendar is right |
| S8 | A week copy leaves out times that no longer exist |
| S9 | For M3, when her screens read the real data (architecture 8.3) |
| Q1 | Weekends are never closed, as Codex recommends |
| Q2 | Nadim: her free times on days taken out of a school year are removed, and don't come back by themselves. Protected time stays |
| Q3 | Nadim: a fixed list, « Fermeture exceptionnelle », « Grève », « Intempéries » |

**Reviewers after the fixes.** `code-reviewer` and `security-privacy-auditor`: nothing blocking. Fixed from them: bookings left outside a shortened year (B4 above), the closure's name kept in two places (deletion design), the public log note for M5.

**Results:** `npm run test:db` 1758/1758, Advisors exit 0, `npm test` 455/455, lint 0 errors, build OK. 31 protections removed one at a time: a test turned red each time.
