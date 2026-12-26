# Codex checkpoints #5 and #4: the outbox and the timed job (PR #74)

_Run by Nadim on 2026-12-26, on commit `2dd2a22`. The same answer covers PR #73: `2026-12-26-live-data.md`._

I reviewed both local checkouts against origin/main, at the exact commits requested. Everything below comes from the local files, tests and in-memory reproductions. No files or branches were changed.

Recommendation: hold #73 for fixes. #74 has no confirmed blocker within its stated first-step scope.

Commit 2dd2a22 · Checkpoints 5 and 4

## 1. Blocking issues

None confirmed within the requested scope. Database execution remains unverified on this PC.

## 2. Should fix

### S1. The job can use an old clock after waiting for a booking row

supabase/migrations/20261226000000_outbox_and_tick.sql:233–248, 130–143, 100–106

The job acquires the advisory day locks before reading the clock. It acquires the actual booking row locks later, during the updates.

Consider a delayed job at 08:39:59. A database transaction holds a pending 08:40 booking row directly until 08:40:01. The job can wait, resume and queue its confirmation using 08:39:59.

The normal booking and counselor functions take the advisory day lock, which protects those paths. Unsure whether another supported operation can produce this wait today. A direct database transaction can.

The same issue affects the waiting-time limit. A timeout during settlement at lines 259–262 does not reduce subsequent waits to 100 milliseconds, unlike the advisory-lock timeout at line 239.

Suggested fix: Acquire the necessary booking and slot locks before the authoritative clock reading, with bounded waits per day. Add a race test that holds an actual booking row across the session start.

### S2. An individual cancellation leaves its queued confirmation behind

- supabase/migrations/20261226000000_outbox_and_tick.sql:143,177
- supabase/migrations/20261221000000_book_slot.sql:668–685
- supabase/migrations/20261223000000_counselor_day_and_settings.sql:614–632
- supabase/tests/database/48_tick_races.test.sql:301–304

At 13:35, the job accepts a request and queues its confirmation. At 13:36, the student cancels. The booking becomes cancelled, but its confirmation remains queued. The same applies when the counselor cancels one appointment.

Race 6 exercises this ordering but checks only the cancellation's return value. It never checks the resulting outbox.

docs/architecture.md:682 explicitly postpones this cleanup to step 2, so I am treating it as a known dependency for that step.

Suggested fix: In step 2, remove queued confirmations atomically in both individual cancellation functions. Extend race 6 to assert the final booking and outbox contents in both orders. Keep the sender's independent check of claimed messages.

### S3. The race tests never actually cross the cutoff while waiting

supabase/tests/database/48_tick_races.test.sql:55–61, 108–121, 182–191

The connections start at separate simulated times, including 13:30, 13:36 and 13:41. They demonstrate ordering, but a regression moving the job's clock reading before its day locks could still pass these cases.

Suggested fix: Start the job just before 13:35, hold Wednesday's lock until just after 13:35, then release it. Assert that Wednesday closes during that run. Repeat across 13:40 for the list.

### S4. The architecture contradicts the migration

docs/architecture.md:132,274,283–289

Section 5 still says the outbox, job tables and sender address are unbuilt. The same section describes them as built further down. It also mentions storing maintainers' addresses, contrary to the migration at lines 80–86.

Remove the obsolete description.

## 3. Questions about intent

None requiring a decision for this step. The treatment of an overdue list, already-started sessions and claimed messages is explicit in docs/architecture.md:596–614,682.

## 4. What I checked and found fine

- Cutoff and list timing. The job uses Beirut time, calendar-day subtraction, the exact cutoff and the recorded five-minute delay. A later settings change does not move an existing closure.
- Duplicate runs. The pending-to-confirmed transition, unique outbox constraints and permanent lists_sent marker prevent repeated confirmations and lists through the reviewed paths.
- Whole-day cancellations and closures. clear_day removes queued messages for the appointments it cancels, including confirmations created during the same transaction.
- Long appointments. Unanswered requests settle at normal length. Already-confirmed appointments lose their unanswered extension without receiving another confirmation.
- Failure isolation. The per-day exception block and immediate constraint checks address a broken booking. 47_tick.test.sql:310–329 explicitly tests rollback and recovery.
- Privacy. The three new private tables have row-level security enabled, browser privileges revoked, and no message bodies or recipient addresses. Job failures retain error codes instead of raw database messages.

Local tests: 480 passed, 0 failed, 1 skipped. I read all 76 assertions in 47_tick and 38 in 48_tick_races. Neither database suite was executed.

## What Claude Code did with it (2026-12-26)
Each finding checked in the code.
- **S1, an old clock after waiting for a booking row: not changed.** Every function of the app that changes a booking takes its day's lock first (`cancel_my_booking`, `lock_booking`, `lock_days`), so none of them can cause this wait. Only a hand-written transaction can, and the effect is a clock at most 2 seconds old. Locking every row first would make the job hold more, for longer.
- **S2, a cancelled appointment keeps its queued confirmation: true, planned for step 2** (`docs/architecture.md` 10). Nothing is sent before then. Step 2 also adds the check of the outbox to race 6.
- **S3, no race crosses the cutoff while waiting: true, added.** Race 9 of `48_tick_races`: the job starts just before 13:35, then just before 13:40, waits for Wednesday, and must use the time after the wait.
- **S4, `docs/architecture.md` 5 out of date: true, after PR #68,** which edits the same lines (already in this pull request's description).
