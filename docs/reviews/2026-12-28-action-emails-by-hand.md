# Codex by hand: each action puts its e-mail in the outbox (PR #79)

_Run by Khaled's Claude Code on 2026-12-28 (Beirut time), with the Codex CLI 0.166.0: **GPT-6.3 Astra, effort High**, on commit `aff1f60`, the pull request's latest. It took 4 minutes. The prompt is the full one from the pull request's description at that time, before « Judge the code afresh » was added to it: the short GitHub review, « no major issues », was in the folder Codex read. There is no Docker on that computer, so no database test could run. Checkpoints 5 and 4. What Claude Code found when checking it is at the end._

_The short review on GitHub, on commit `a84e346`, had no finding. It is saved on the pull request's branch: `docs/reviews/2026-12-27-action-emails.md`._

## 1. Blocking issues

None identified in the reviewed changes. I found three issues worth correcting before the sender is enabled.

## 2. Should fix

### S1. A booking retry can still return a confirmation that never existed

**`supabase/migrations/20261227000000_action_emails.sql:163–168`**

The retry reads the settings, clock and booking separately, without locking the settings. The change fixes the previously reported cancellation race, but leaves another race involving the cutoff setting.

Concrete scenario, in Beirut time:

1. Monday at 13:34:59, Wednesday's request is pending. The cutoff is 13:35.
2. The student's retry reads the old cutoff.
3. The counselor moves the cutoff to 18:00 before 13:35. Wednesday correctly remains open.
4. The retry reads the clock at 13:35 and retrieves the still-pending booking.
5. `booking_answer` applies the old cutoff and returns `confirmed`, with `auto_accepted = true`.

The counselor can still refuse that request. The student has received a false confirmation from the server.

Relevant code also appears in:

- `supabase/migrations/20261221000000_book_slot.sql:181–190,218–241`
- `supabase/migrations/20261223000000_counselor_day_and_settings.sql:464–500`

**Suggested fix:** Obtain the retry's settings, booking and effective status from one consistent database snapshot, with the clock read immediately beforehand, or acquire the appropriate locks before evaluating the retry. Preserve retries for bookings whose slots have disappeared.

Add a race test involving `update_settings` and a retry across the old cutoff. The new test at `49_action_emails.test.sql:316–334` covers cancellation during the clock reading, but misses this case.

### S2. A second school closure inherits the first notice's delivery delay and failed attempts

**`supabase/migrations/20261227000000_action_emails.sql:94–103`**

`queue_closure_notice` resets the delivery information for a `sent`, `claimed` or `failed` notice. It leaves a `queued` notice completely unchanged.

However, `queued` also means a previous delivery attempt failed and is waiting for another try, according to `docs/jobs-and-emails.md:147–149`.

Concrete scenario:

1. Wednesday is closed. Her notice fails four delivery attempts and is queued for a later retry.
2. The closure is called off. The counselor records a new meeting in person.
3. Wednesday is closed again, cancelling that meeting.
4. The existing notice keeps its old `next_try_at` and four attempts.

The new cancellation inherits the previous delay and has only one remaining attempt under the planned retry policy. This matters particularly for in-person meetings, where the counselor is the only person who can notify the student.

**Suggested fix:** Preserve the earliest unsent `created_at`, so both closures remain covered, but make a notice containing new cancellations immediately eligible and renew its retry allowance. Preserve the delivery identity of an ordinary queued notice where appropriate.

Add a test alongside `supabase/tests/database/49_action_emails.test.sql:278–306` with a queued notice having `attempts = 4` and a future `next_try_at`. The existing tests cover a fresh queued notice and the other three states.

The delivery consequence depends on the future sender. The inherited queue state already exists in this migration.

### S3. Several retry tests would pass if the original e-mail were deleted and recreated

**`supabase/tests/database/41_booking_races.test.sql:205–209,440–445`**  
**`supabase/tests/database/48_tick_races.test.sql:140–146,309–311`**  
**`supabase/tests/database/49_action_emails.test.sql:196–197,220–222,245–246`**

These assertions check the e-mail kind or count. They cannot distinguish an untouched delivery from a replacement with a new ID.

For example, if a future change accidentally calls `queue_booking_email` again during a repeated late cancellation, it would delete the queued notice and insert another one. The test would still see exactly one `late_cancellation`.

That would lose the original delivery identity, attempts and retry time.

**Suggested fix:** Save the original outbox row before repeating each cancellation and compare the complete row afterwards. The booking and answer tests already demonstrate this approach at `49_action_emails.test.sql:147–152,169–173`.

Also make `mails()` check the state, since it currently counts `sent`, `claimed` and `failed` rows as waiting.

## 3. Questions about intent

### Q1. What happens when the same student books the same time again?

`supabase/migrations/20261227000000_action_emails.sql:49–77,352–353,613–621`  
`docs/emails.md:203–215`

The counselor cancels an appointment and leaves its slot open. Before the cancellation e-mail leaves, the same student books that exact time again.

The new booking has a different ID. Both the old cancellation and the new request or confirmation remain queued. With the same topic, the two messages describe the same student, date and time.

Unsure whether « only the latest news waits » applies strictly to a booking ID or also to a replacement appointment at the same time.

I recommend specifying this explicitly and adding a test. Otherwise a delayed cancellation could make a student believe their replacement appointment is cancelled.

### Q2. One counselor e-mail per closure, or one per batch of waiting notices?

- `docs/emails.md:389–392` specifies one e-mail per closure.
- `docs/jobs-and-emails.md:163–165` specifies one e-mail for all waiting closure notices, potentially with different closure names.
- `supabase/migrations/20261227000000_action_emails.sql:80–104` stores a notice per date without a closure identifier.

Two unrelated closures before the next sender run would be grouped under the second definition.

Unsure which behavior is intended. The current schema supports grouping by waiting dates directly. If one e-mail per distinct closure is required, the grouping information needs to survive a closure being called off.

The case where nothing was cancelled is already decided in `docs/decisions.md:182`. The migration follows that decision.

## 4. What I checked and found fine

| Area | Evidence |
|---|---|
| Replaced functions | Compared all six function bodies against their previous live definitions on `origin/main`, ignoring comments and whitespace. No unexplained executable changes found. |
| Booking and double taps | `20261227000000_action_emails.sql:218–234,320–354` returns existing bookings before queueing another e-mail. |
| Student cancellation | Lines 392–403 and 428–466 enforce ownership, preserve the first cancellation, remove queued messages and issue the late notice only when appropriate. |
| Counselor answers | Lines 493–563 distinguish a pending request from an already-confirmed appointment requesting extra time. Declining only the extra time preserves the original confirmation. |
| Whole-day cancellations | Lines 650–669 queue messages only for bookings actually cancelled. Already-started sessions are excluded. In-person meetings count toward her closure notice. |
| Closure called off and repeated | Lines 94–103 preserve the cancellation history for unsent notices and start fresh after a sent notice, subject to S2. |
| Lock order | The normal booking and cancellation paths retain their existing settings, day, booking, slot and hold locking order. `private.drop_long_requests` operates under the day lock. I found no new deadlock between the reviewed application actions. |
| Booking rules | Lines 236–318 retain the server-side calendar, cutoff, same-week, horizon, Terminale, topic, text-length, single-booking and longer-appointment checks. |
| Privacy and permissions | Lines 33–42 and 673–678 introduce no student text or address in the outbox and revoke execution of the new helpers. The existing outbox retains RLS and restricted grants in `20261226000000_outbox_and_tick.sql:74–78`. |
| Cancellation races | `48_tick_races.test.sql:298–320` checks both orders of settlement and cancellation, including late cancellation from two tabs. The new assertions cover the stale-confirmation issue identified in the previous checkpoint. |

### Verification performed

- Reviewed branch `claude/project-thread-gd26qe`, HEAD `aff1f607`, using `git diff origin/main...HEAD` and `git log origin/main..HEAD`.
- `npm test` — **506 passed, 0 failed, 1 skipped**.
- `git diff --check origin/main...HEAD` — clean.
- **Database tests were read but could not be executed.** Docker and a standalone PostgreSQL installation were unavailable locally. The SQL race findings therefore remain based on code inspection.

No files changed, no branches created, and no network or GitHub access used.
## What Claude Code did with it (2026-12-28)
Each finding was checked by reading the code, not with a database test. **Nothing is corrected yet:** PR #79 is Nadim's, so its corrections belong on its own branch.

- **S1, a retry can say « confirmé » wrongly: true, very rare.** The settings, the clock and the booking are read one after the other, without a lock. The change of hour and the cutoff would both have to fall between two of those reads. Only that one answer is wrong, nothing wrong is stored. The version on `main` has the same gap: this pull request didn't add it.
- **S2, a second closure keeps the first notice's delay and failed tries: true, to correct first.** `private.queue_closure_notice` changes nothing when the row is `queued` (`where o.state <> 'queued'`), and a row waiting for another try will be `queued` too. It can't happen today, since nothing is sent. Correct it before the sender (`[C]` step 3).
- **S3, some tests wouldn't see an e-mail deleted and queued again: true.** They compare kinds or counts, not the row itself. A gap in the tests, not a bug in the app.
- **Q1, the same student books the same time again: true, for Nadim.** Each booking has its own id, so the old « annulé » and the new e-mail would both leave. Claude's suggestion [PROPOSAL]: take back the « annulé » that waits, since the new e-mail is the latest news.
- **Q2, one e-mail to her per closure, or one for all that wait: the two pages do disagree, for Nadim.** `docs/emails.md` 12 says one per closure; `docs/jobs-and-emails.md`, step 3, says one for all the lines that wait. Claude's suggestion [PROPOSAL]: one for all that wait, which the table already allows.
- **« Replaced functions » (part 4): checked too.** The six functions were compared with their previous versions, comments aside: only the changes the pull request announces.
- `npm test` run again on the same commit: 506 passed, 0 failed, 1 skipped.

**Still open for Nadim:** does this run close checkpoints 5 and 4 once its findings are handled? It ran at High, and `docs/codex-review.md` asks for the highest level at a checkpoint.
