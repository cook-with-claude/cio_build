# Jobs and e-mails: the build plan of section `[C]`

_Written 2026-12-25, for steps 1 to 5 of `[C]` (`docs/sections.md`). **A plan, not code:** PR #60 is merged, so step 1 can take the single database place (`docs/sections.md`, rule 2). The design is `docs/architecture.md` 9 and 10; this page says in which order to build it, where, and what is missing. The French texts are in `docs/emails.md`, not here._

- **[PROPOSAL]** = not in the design yet. The rest is already decided or designed.
- File names are shortened: `book_slot` = `supabase/migrations/20261221000000_book_slot.sql`, `sign_in` = `20261222000000_sign_in.sql`, `counselor_actions` = `20261222100000_…`, `day_settings` = `20261223000000_counselor_day_and_settings.sql`, `closure` = `20261223100000_closure.sql`. Line numbers are those of `main` at `062732b`.

## In plain words

- **The outbox** is a tray of notes such as « confirmation, booking 12 ». No name, address or text in it. An action drops its note **in the same transaction** as the change: both are saved, or neither.
- **The tick** is a clerk who wakes up every minute and asks « what is due and not done yet? »: close the days past their cutoff, accept the waiting requests, put her list and the reminders in the tray.
- **The sender** is a postman: takes notes from the tray, checks each is still true, writes the text, sends it, ticks it off.

If the clerk sleeps for three days, nothing is lost: the next round catches up, but never writes to anyone about something already over.

## Before step 1

1. ~~PR #60 merged, and its Codex findings handled~~: done. The new migration's date is later than `20261224000000`.
2. Nadim has answered Q1 to Q4 at the end. The others can wait for the step that names them.
3. **Which copy to replace.** Two « M4 » comments sit in **old copies**. Rebuilding from one of them would silently undo later fixes:

| « M4 » comment | Function | Start from this copy |
|---|---|---|
| `book_slot:559` | `book_slot` | `book_slot:317` |
| `book_slot:682` | `cancel_my_booking` | `book_slot:582` |
| `counselor_actions:560` | `answer_request` | `counselor_actions:480` |
| `counselor_actions:619` | `cancel_booking` | **old copy.** Use `day_settings:580`, comment at `day_settings:630` |
| `day_settings:150` | `private.settle_day` | `day_settings:130` |
| `day_settings:557` | `cancel_day` | **old copy.** The live one (`closure:108`) has no e-mail of its own: it calls `private.clear_day` |
| `closure:93` | `private.clear_day` (her day, a closure, a holiday) | `closure:73` |
| `closure:360` | `private.close_days` | `closure:318` |
| **none: comment missing** | `private.add_holiday` | `closure:477` (gap 1) |

Always `create or replace` with the same arguments: the generated calendar files call `private.add_holiday` and `private.settle_before_import`.

## Rules for every step

**Order of the locks** (`architecture.md` 7.5): settings → days, by date → profile → booking → slots → holds → **the outbox, last**.
- The tick shares the settings lock, so her « change the hour », « cancel the day » and a closure never run in the middle of it.
- The tick takes **all its days at the start, by date**, then reads the clock once (`private.now_moment()`, never `now()`). Taking an earlier day after a later one could block forever against « Copier la semaine précédente », which locks 14 days.
- **The reminder step needs the day lock too,** though it only writes a date on a booking: at commit, the hold check also locks that booking's slots (`20261220000000_main_tables.sql`, `check_booking_holds`).
- **The year-end deletion runs in a job of its own.** It needs the settings alone. Asking for that while already sharing them can deadlock with `update_settings`.
- The sender never holds a lock on the outbox while it waits for the e-mail service.

**One failure must not stop the rest.** The design wants one transaction per day (`architecture.md:596`). In Postgres, a procedure with a `set search_path` line, our rule for every function, **can't commit in the middle** ([docs](https://www.postgresql.org/docs/17/sql-createprocedure.html)). [PROPOSAL] `private.tick()` stays a function, with one protected block (`begin … exception`) per day and per step: if Tuesday fails, only Tuesday is undone, and the next minute tries again.

**Privacy.** A Postgres error can contain the whole refused row, a student's words included, and the scheduler stores the error text in its run log. So the tick catches every error and keeps **only the 5-character error code**, never the message. The e-mail service's answer isn't stored either, and `send-emails` answers the database with counts only (`pg_net` keeps answers for 6 hours).

**Every new table:** in `private`, row-level security on, all rights removed, in the same migration. Every new function: execution revoked, `21_access_rules` updated.

**The off switch (decided by Nadim, 2026-12-26).** `private.config.tick_enabled`, **false by default**; the tick leaves at once when it is off or when there is no config row. Why: the schedule comes with a migration, so it would also run on the local and CI databases, where a live tick would act on the race tests' fake days (`41_booking_races` commits its rows and a test clock). It is also the emergency stop. The catch: forgotten, it means no list at all, in silence. So the runbook gets a line to switch it on and one to check it, and the alarm of M5 must treat « off » as unhealthy in production. The tests call the steps directly.

## Step 1: the outbox, the timed job, her list

**What it does.** Every minute: closes the days past their cutoff, accepts what still waits, and puts her « Liste définitive » in the tray 5 minutes after the cutoff. Nothing is sent yet.

**Tables**

| Table | Columns |
|---|---|
| `private.outbox` | delivery id (key), `kind`, `booking_id` **or** `day`, `state` (`queued`, `claimed`, `sent`, `failed`), `claimed_until`, `attempts`, `next_try_at`, `created_at`. [PROPOSAL] `error_code` and `sent_at`; `booking_id` deleted with its booking; one row at most per (kind, booking) and per (kind, day) |
| `private.lists_sent` | `day` (key), when it was queued. Means « queued once », not « received » |
| `private.job_state` | job name, last run, last success. [PROPOSAL] last error code |
| `private.config`, new columns | sender address, maintainers' addresses. [PROPOSAL] `tick_enabled` |

**Functions**
- `private.tick()`, called by `pg_cron` every minute.
- [PROPOSAL] `private.queue_booking_email(kind, booking, moment)`: the only way in for a student's e-mail. Does nothing for a meeting in person or a session already started.
- [PROPOSAL] `private.queue_day_email(kind, day, moment)`: the same for her e-mails about a day.
- [PROPOSAL] `private.final_list(day)`: what the list contains, in one place.
- **Replaced:** `private.settle_day` (queues one confirmation per request accepted) and `private.clear_day` (removes what is still queued for a cancelled booking). **Together:** `cancel_day` and `close_days` call one then the other, so a student would otherwise get « confirmé » for an appointment cancelled in the same second.

**The tick, in order**
1. Switch off → leave. A quick look without locks: nothing due → leave.
2. Settings (shared), the days, the clock.
3. Past days with something still waiting: settled, **no e-mail**.
4. Today, tomorrow, the day after: `private.settle_if_closed` (`closure:27`). No later day can have reached its cutoff.
5. Lists: each day in `days_closed`, **from today on**, whose `list_due_at` has passed and that isn't in `lists_sent`. The calendar isn't asked: a day closed by a strike since still has its list.
6. `job_state`.

**A second run is harmless because** an accepted request is no longer waiting, a recorded day keeps its times (`day_settings:142`), and a listed day is in `lists_sent`.

**After a pause or a crash.** A crash undoes that block, and the next minute redoes it. After a pause, the days to come are settled and listed at once (up to 3 lists together); past days are settled in silence.

**To test**
- Run twice; one day failing while the others go through.
- Paused 3 days; restarted at 10:00 with a request waiting for 8:40 **the same day** → no e-mail (gap 2).
- A day long gone in `days_closed` → no list.
- Monday's list on Saturday; the last school day; summer with and without a next year.
- Hour moved later, earlier, and back. Closure before the cutoff, in the 5 minutes, after the list. Closure called off after the cutoff.
- Both summer-time nights: 27–28 March and 30–31 October 2027.
- Races: tick against `update_settings` (race 43 already plays the job: call the real one), against « Refuser » at the cutoff second, against `cancel_day`, a closure, a booking and a 14-day copy.

**Irreversible:** a request accepted by the clock stays accepted (she can cancel it). **Codex:** #5, and #4 because `settle_day` and `clear_day` change.

**Pull requests:** C1a, tables, helpers, `settle_day` + `clear_day`, tested without a clock. C1b, `tick()`, the list, the schedule and the switch.

## Step 2: each action puts its e-mail in the outbox

**What it does.** Fills the places of the table above. No new table.

**Built** (`supabase/migrations/20261227000000_action_emails.sql`; tests: `49_action_emails`, and races in `41_booking_races` and `48_tick_races`). Nothing is sent yet. Choices to know before changing it:
- **One kind of outbox row per text** of `docs/emails.md`. The migration lists them.
- **Only the latest news waits.** `private.queue_booking_email`, the one way in, first takes back what is still `queued` about that booking: no « demande envoyée » after the answer, no « confirmé » after « annulé ». So every text must say all the student needs. A `claimed` row is left alone: the sender reads the booking again.
- **The same time booked again** by the same student: the new e-mail also takes back the « annulé » or the refusal of the old booking, if still `queued` (`private.take_back_replaced_emails`; Nadim, 2026-12-30). Same start, whatever the lengths: each e-mail says its own.
- **An account can't be deleted while its « annulé », its refusal or her late-cancellation notice must still leave** (`email_waiting`, in `private.users_delete_guard`): the e-mails go with the account. Until the sender exists, that means until the session's time has passed. A deletion that can't wait names the e-mails whose person was told by hand (`private.account_emails`, then `private.delete_account` with their ids; `docs/runbook.md`).
- **A student's answer never repeats what an ended appointment was about** (`private.student_answer`), and a retry is answered from one look at the database (`private.retry_answer`).
- **Queue only after a real change,** never before the early returns (« already cancelled », « already so »): a second tap would otherwise take back the « annulé » that waits.
- **`private.clear_day` queues everything for an emptied day,** her line included, so `close_days` and `add_holiday` were not replaced and gap 1 is closed. The « M4 » comment still inside `close_days` is out of date.
- **Her line about a closure:** one row per day that lost something, a meeting in person included (only she can tell that student). If the day is closed again, a new line covers whatever the first one hasn't told her yet, with all its tries even if the first had already failed some.
- **The live copies** of `book_slot`, `cancel_my_booking`, `answer_request`, `cancel_booking`, `private.clear_day` and `private.queue_booking_email` are now in that file: start from them, not from the table at the top. (`private.queue_day_email`, proposed in step 1, wasn't needed: her list is queued by the tick, her closure line by `private.queue_closure_notice`.)

| Event | E-mail | To | Queued by | Never twice because |
|---|---|---|---|---|
| Student books, approval on | request sent | student | `book_slot`, after the insert | a retry or second tap returns earlier (`book_slot:365`, `:419`, `:426`) |
| Student books, approval off | confirmed | student | `book_slot` | same |
| She accepts (25 or 50 min) | confirmed, with the length | student | `answer_request` | already so → returns before (`counselor_actions:506`) |
| The cutoff accepts | the normal confirmation | student | `settle_day` | only a waiting request changes |
| She refuses a request | refused | student | `answer_request` | same as accepting |
| Confirmed at 25, she gives 50 | « passe à 50 minutes » | student | `answer_request` | already given → returns before |
| Confirmed at 25, longer time declined, taken or expired | **none** (Q1) | – | – | – |
| She cancels one booking | « annulé » | student | `cancel_booking` | already cancelled → returns before (`day_settings:602`) |
| She cancels the day | « annulé », each | students | `clear_day` | only active bookings change; the click's id |
| Closure or new holiday | « annulé », by the school | students | `clear_day` | same |
| Closure or new holiday | one line | her | `clear_day` | one row per day; sent together (gap 3) |
| Student cancels in time | **none**: they did it themselves | – | – | – |
| Student cancels late | who, when, why | her | `cancel_my_booking` | already cancelled → returns before (`book_slot:648`) |
| Cutoff + 5 minutes | « Liste définitive » | her | tick | `lists_sent` |
| Requests are waiting | how many | her | tick, step 4 | a mark per day, **missing today** (gap 4) |
| 7:00 on the day | reminder | student | tick, step 4 | `reminder_sent_at` |
| Meeting in person: recorded, cancelled, its day closed | **none** (no address) | – | – | refused by the helper |
| Closure called off, or cutoff hour changed | **none** (gaps 5 and 6) | – | – | – |

**Replaced:** `book_slot`, `cancel_my_booking`, `answer_request`, `cancel_booking`, `clear_day`, `queue_booking_email`. With `book_slot`, **two fixes already promised** (`architecture.md` 8.1): on a retry, read the clock, then the settings and the booking in one look (`private.retry_answer`), and call `private.drop_long_requests` instead of its own copy (`book_slot:551-557`).

**Crash:** the action and its row are one transaction, so never one without the other.

**To test:** each line of the table, « none » included; every action sent twice; 5 bookings at once → 1 row; two accounts cancelling or accepting at once → 1 row; a day cancelled at the cutoff second with the tick stopped → one « annulé », no confirmation; a closure run twice; an action refused → no row.

**Irreversible:** nothing (no sender yet). **Codex:** #5 and #4.

**Pull requests:** C2a, the student's two functions. C2b, hers and the closures.

## Step 3: sending, with a fake sender

**What it does.** When something is due, the tick calls the Edge Function `send-emails` through `pg_net`, with a secret kept in the Vault. The function takes a few rows, writes each text with `src/lib/messages.js`, and hands it to a sender. The fake one keeps them in the test's memory; the Gmail one comes when the mailbox exists.

**Functions [PROPOSAL for the names]:** `private.claim_emails`, `private.email_to_send` (reads the booking again; answers « drop » if it no longer applies), `private.email_sent`, `private.email_failed`.

**One e-mail's life:** `queued` → `claimed` for 5 minutes (longer than the function can live: 150 seconds on the free plan) → `sent`, or back to `queued` for a later try, or `failed` after 5 tries. Her e-mails go first.
- [PROPOSAL] **`attempts` goes up when the row is taken, not when it fails.** Otherwise a row that crashes the sender just after sending never reaches 5, and the student gets the same e-mail every 5 minutes, for ever.
- All these times are instants (`timestamptz`), never Beirut wall-clock times.

**Still true?** Checked just before sending [PROPOSAL for the time limits: gap 2]:

| E-mail | Sent only if |
|---|---|
| request sent | still waiting, and the day not closed |
| confirmed, « 50 minutes » | still confirmed, session not started |
| refused, « annulé » | still so, session time not passed, and the same student has no newer booking at the same date and time (Nadim, 2026-12-30) |
| reminder | still confirmed, today, session not started |
| late cancellation | session time not passed |
| « Liste définitive », closure line | day not over (15:00) |
| requests waiting | something still waits, same day |

**To build with step 2's rows:**
- **One e-mail to her for all the `closure_notice` rows that wait,** not one per day (gap 3). They can have different closure names: the right one beside each date (Nadim, 2026-12-30). « La liste que vous avez reçue » only if that list really left **and was written before the closure**: compare with `updated_at` of the appointments the school cancelled that day. **So the sender keeps the moment it wrote each list** (`lists_sent` only says when it was queued). A row counts the bookings of its day with `cancelled_by = 'school'` and `updated_at >= created_at`. That count can be 0 (the account was deleted since, its bookings with it): send nothing for that day.
- **A closure called off before its e-mails left:** the appointments stay cancelled, so never drop `closure_cancelled` or `closure_notice` for that reason. If the day is no longer off, the student gets text 7b (« Le CPF est fermé » would be false). Her line needs its own sentence: to add to `docs/emails.md`.
- **To test:** a sender that crashed leaves its row `claimed`, so later news doesn't take it back. « Confirmé » and « passe à 50 minutes » could then leave in the wrong order. Same for an « annulé » being sent when the student books that time again: if the sending fails, its next try must be dropped.
- **To build before the first e-mail is sent: a stop on one account,** for when IT gives its address to someone else. Otherwise the former holder's e-mails reach the new one, with the topic: the « annulé » that must come before their account can be deleted, or everything about a student who was renamed, until `follow_rename`. Each point with a test, and the line in `docs/runbook.md` (« account_conflict »):
  - on the **account**, not the address, or the new holder would get nothing either; it goes with the account, and `follow_rename` lifts it;
  - the sender looks at it just before sending, for an e-mail it has already claimed too;
  - the counselor's e-mails aren't stopped;
  - it only helps once someone knows: `account_conflict` shows when the new holder signs in, so ask IT to tell us before (Q5). See also 11 below.
- **The first day it is switched on,** rows can be weeks old (every action has filled the outbox since step 2): Q9.

**A crash halfway:** taken but not sent → free again after 5 minutes. Sent but not ticked off → sent **twice**, a choice already made (choice 20).

**Privacy.** The outbox holds a kind and an id or a date. Logs: counts, fixed codes, a run id. On cio-dev, only addresses of `private.testers` are written to (`architecture.md` 4.1).

**To test:** two senders at once; a crash before and after the service accepts; 5 failures; a slow sender whose 5 minutes ran out; each line above with a change at the last moment; a mailbox down for 3 days then back → nothing about the past leaves; a call without the secret → refused; no name, address or id in the logs; accents in subject lines.

**Irreversible:** every real e-mail. So the real sender is a separate pull request, on Nadim's word. **Codex:** #5.

**Pull requests:** C3a, database functions. C3b, the Edge Function, fake sender, the tick's call. C3c, the Gmail sender (waits for IT).

## Step 4: the 7:00 reminder, waiting requests, housekeeping

**What it does**
- **Reminder:** from 7:00 Beirut, today's confirmed online bookings, session not started, `reminder_sent_at` empty → one row, and the date is written. After the settling, in the same tick. `reminder_sent_at` means « queued », not « received ».
- [PROPOSAL] A request settled this very morning (after a pause) gets its confirmation only, not a reminder too.
- **« Des demandes attendent »:** once a day at the hour of Q2, only if something waits that she can still answer.
- **Housekeeping:** old sent rows, and the scheduler's run log (about 525,000 rows a year; [never cleaned by itself](https://github.com/citusdata/pg_cron)).

**Table [PROPOSAL]:** `private.requests_mail_sent` (`day`), the mark of gap 4.

**After a pause:** restarted at 10:00, only the sessions still to come get a reminder.

**To test:** 6:59, 7:00, run twice; restarted at 10:00; cancelled at 6:59 and 7:01; 50 minutes → one reminder with the length; in person → none; a closure at 7:00 with the reminder queued, taken, sent; the first school day after each summer-time change; requests waiting: none, one, only a longer time, one past its cutoff.

**Irreversible:** nothing beyond the e-mails. **Codex:** #5. **Pull requests:** C4a, reminder (may wait: « if ready »). C4b, waiting requests (**in the pilot**, so it may go first). Housekeeping with either.

## Step 5: the year-end deletion

**What it does.** From the 8th day after the last day of school (30 June 2027 → **8 July 2027**), erases the year. Its own job, once an hour [PROPOSAL].

**Table:** `private.year_end_runs`: the year **and its last day** together (a year shortened by mistake, erased, then put back, is erased again at its real end), and when.

**Order, in one transaction, settings held alone**
1. Bookings dated before the next listed year's first day (all, if none is listed). Their holds, retries and outbox rows go with them.
2. Slots (refused while a booking holds one, hence after), `days_closed`, `lists_sent`, closures in both places, and her clicks by the rule of `architecture.md` 9.
3. Student accounts not used for the new year, each checked with its profile locked. **After the bookings:** `users_delete_guard` (`sign_in:388`) refuses an account with an appointment to come, and one refusal would undo everything. Counselor accounts are left out (`private.is_counselor_account`).
4. Kept accounts: last year's class and timetable cleared.
5. `auth.flow_state` emptied. The run written down.

**Also changes:** `scripts/reference-data.mjs`, so that the calendar import refuses to drop a year with no run.

**Second run:** the row in `year_end_runs`. **Crash:** all or nothing.

**To test:** every case of `architecture.md` 9 and 14; day 7 nothing, day 8 everything; a booking and a class chosen during the run; run late in September; an account created in July (gap 8); every private table counted before and after.

**Irreversible: everything.** On the free plan there is no backup. [PROPOSAL] The first real run only counts what it would erase; Nadim reads the counts, then switches it on.

**Codex:** #5, on its own. **Pull requests:** C5a, data. C5b, accounts, with `security-privacy-auditor`.

## Missing or contradictory (checked in the SQL)

**To settle or fix before step 1 or 2**

1. _(Closed by step 2.)_ **A new holiday tells her nothing.** `private.add_holiday` cancels appointments (`closure:503`) but has no « M4 » comment; only `close_days` has (`closure:360`). `architecture.md:613` wants one line for both.
2. **E-mails about something already over.** Two holes.
   - `settle_day` (`day_settings:143-149`) accepts whatever waits on the day, sessions of this morning included, and `update_settings` calls it for today (`day_settings:493-496`). The design excludes past **days** (`architecture.md:604`), not past **sessions**. The helper of step 1 checks the start time.
   - The sender drops an e-mail when the booking **changed** (`architecture.md:671`), not when its time has **passed**. A mailbox blocked for 3 days would then send old reminders. Hence the table of step 3.
3. **When does a closure send her a line? Two answers.** `closure:360` and `architecture.md:613`: if something was cancelled **or** her list has gone. `docs/decisions.md:155`: nothing cancelled, no e-mail. And the comment is inside the loop over days: a 5-day closure would send 5 e-mails, where the design says « one line ». A holiday import calls `add_holiday` once per day: same problem. Recommended: only if something was cancelled, and the sender groups the waiting lines into one e-mail.
4. **« At most one a day » has no memory.** No table of `architecture.md` 5 records that the « requests waiting » e-mail left today, and sent rows are deleted. Hence the small table of step 4.
5. **Her list and her screen would disagree after a closure.** The list must show the appointments a closure cancelled (`architecture.md:558`, `:574`). But `counselor_bookings` returns only those **in person** (`closure:541-542`), not the students' online ones. The e-mail would show them, the card in the app wouldn't. To fix with `private.final_list`, before `[B]` step 3. **And if the closure is called off** (`closure:388`), nobody is told, neither her nor the students.
6. **A deadline written in an e-mail can become wrong.** The confirmation says until when cancelling is free (`src/lib/messages.js`, `confirmationMessage`). If she changes the hour (`day_settings:443`), nobody is told. And for a request accepted **at** the cutoff, that deadline is already past when the e-mail leaves. For `docs/emails.md`: another sentence in that case.
7. **« Every closed day gets its list » against « never a day long gone »** (`architecture.md:604` and `:534`). The plan follows the second: from today on. So on the first run, or after a pause, she can get up to 3 lists at once, « aucun rendez-vous » included. The same happens when a holiday becomes a school day again after its cutoff.

**To settle before step 3 or 5**

8. **An account created in July would be erased every time the job runs.** The job starts again if « anything it should have deleted is there again » (`architecture.md:618`), and an account counts as used only with a new class, booking or timetable (`:591`). A new student who signs in on 10 July can have none: a class can't be chosen before 14 days from the start (`sign_in:634`). Recommended: an account created after the last day counts as used, and « there again » looks at dated data only.
9. **The 13-month limit against accounts in use.** « Nothing is kept more than 13 months » (`architecture.md:629`), yet an account kept by a late run can pass 13 months while in use. If it holds an appointment, the database refuses, and the whole run fails. Recommended: the limit is for bookings, times, clicks and timetables, and for accounts unused since.
10. **Daily caps with nothing to count.** The design wants caps per person and an alert on unusual volume (`architecture.md:607`), but deletes a row once sent (`:827`). Recommended: keep sent rows 48 hours (kind and id only).
11. **Which address?** The app writes to the address of the first sign-in, which IT may have given to someone else since (`architecture.md:657`). The database already knows the address Google gave at the last sign-in (`sign_in:154`). Q5. Also settle: a former student's account deleted because their address went to someone else. Their « annulé » must not leave for the new person: nobody waits for it (`docs/runbook.md`, « account_conflict »), and the sender needs a way to stop it (step 3).
12. **The demo's texts still speak of automatic refusals,** replaced on 2026-12-18: `autoDeclinedMessage` and « Demandes refusées automatiquement » in `src/lib/messages.js`, and `cutoffSummary` in `src/state/selectors.js:105`. The list must not be sent with them.

**Times computed in two places**

13. The list's time exists in SQL (`day_settings:139`) and in JS (`src/lib/rules.js:273`); the reminder's hour only in JS (`rules.js:253`). They agree, except that SQL keeps the seconds: a day closed by her at 14:00:40 is listed at 14:05:40, so by the 14:06 tick; the screen says 14:05. Harmless. Add both to `test/rule-cases.json`.
14. **Summer time: nothing found broken.** Lebanon changes at midnight on a Sunday; cutoffs (12:00 to 20:00), 7:00 and school hours are never in the hour that is skipped or repeated. Three traps to avoid:
   - `pg_cron` runs on GMT by default, so never schedule « 7:00 »: every minute, and ask Beirut's time;
   - never store a retry or a claim in Beirut time (23:00–24:00 happens twice in October);
   - if Lebanon changes its dates at short notice, as in 2023, the server follows only once its time zones are updated.

**The free plan** (Supabase's docs, read 2026-12-25)

15. **A paused project runs nothing:** no list, no reminder, no deletion. A free project pauses after about 7 days of low « user activity ». [The page](https://supabase.com/docs/guides/platform/free-project-pausing) doesn't say whether the scheduler's own work counts: **assume it doesn't.** July, when the deletion is due, is the quietest month. Supabase Pro, needed before the pilot (Nadim, 2026-12-30), never pauses.
16. No limit found in the way: [500,000 Edge Function calls a month](https://supabase.com/docs/guides/functions/pricing) against at most 44,640 ticks. One scheduled job never runs twice at the same time (a late run waits), which answers `architecture.md:947`.
17. Two facts in `architecture.md` are out of date: a paused project can now be restored for 1 year, not 90 days (`:712`); mail ports 25 and 587 are now documented as [blocked](https://supabase.com/docs/guides/functions/limits) (`:646`), which confirms « not SMTP ».

**To check while building:** `pg_cron`, `pg_net` and the Vault on the local and CI databases; the owner's right to clean `cron.job_run_details` and `auth.flow_state`; sharing `messages.js` with the Edge Function (it also loads `dates.js`, `rules.js`, `topics.js`, `text.js` and the school calendar); whether Gmail recognises a repeated delivery id, and its daily limit.

## Questions for Nadim

Q1, Q2 and Q3 are also in `docs/emails.md` (questions 4 and 3, and its last contradiction), with the same recommendations: one answer is enough. **Answered on 2026-12-26, as recommended:** Q1, Q2, and the switch of Q4. The rest is open.

**Before step 1 or 2**
- **Q1. She declines only the extra 25 minutes, or another student takes them: does the student get an e-mail?** Decided for the cutoff: no (`architecture.md` 9). Not clear when she declines herself (`architecture.md:460`). Recommended: no e-mail in all three cases; the app shows 25 minutes.
- **Q2. « Des demandes attendent votre réponse »: at what time, and on weekends and holidays too?** Recommended: 8:00 every day. Monday's requests are accepted on Saturday at 13:35, so a weekday-only e-mail would miss them. A request made later that morning for a day closing at 13:35 is accepted without an e-mail to her. Needed for step 4 only, but it is better asked with Q3.
- **Q3. A closure that cancels nothing, after her list has gone: one line to her or none?** Recommended: none (your decision of 2026-12-08). _(Answered as recommended. Several closures that did cancel something: one e-mail for all those that wait, Nadim, 2026-12-30.)_
- **Q4. The switch, off by default, and up to 3 lists at once on the first day it is on: fine?** Recommended: yes, switched on by a runbook line, on a day you choose.

**Before step 3**
- **Q5. If Google now gives another address than the one stored: write to the new one?** Recommended: yes, if it is on the school's domain. IT still has to tell us before giving an old address to someone else.
- **Q6. Sent rows kept 48 hours (a kind and an id, no name), to count and to spot a flood?** Recommended: yes.
- **Q9. What becomes of the e-mails that waited before the sender was first switched on?** Recommended: emptied just before, as a runbook line. No real student books before the sender works (`cancel_day` and closures already require it), so nobody loses anything.

**Before step 5**
- **Q7. The two rules of gaps 8 and 9:** an account created after the last day of school is kept; the 13-month limit spares an account in use. Recommended: yes to both.
- **Q8. A first run that only counts, then your word?** It is one manual step, the first year only. Recommended: yes, since nothing can be restored on the free plan.
