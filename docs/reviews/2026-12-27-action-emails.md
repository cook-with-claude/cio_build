# Codex on GitHub: each action puts its e-mail in the outbox (PR #79)

_Asked for on the pull request on 2026-12-27, on commit `a84e346`. This is the short review on GitHub, still a trial (`docs/codex-review.md`, « Codex on GitHub »), not the full prompt run by hand._

**Asked:** `@codex review for e-mails queued twice, lost, or left waiting after a cancellation; two people acting on the same appointment; and the order of the database locks`

**Codex's answer, in full:**

> Codex Review: Didn't find any major issues. Can't wait for the next one!
>
> Reviewed commit: `a84e346d2b`

It took about 4 minutes. It doesn't say what it checked or whether it ran any test, and GitHub reviews only report the most serious problems.

## What Claude Code did with it (2026-12-27)
- Nothing to correct: there is no finding.
- **This answer alone doesn't close checkpoints #5 and #4.** While the trial is marked « not tested », checkpoints work as described under « How » in `docs/codex-review.md`: the full prompt, run by hand. It is in the pull request's description. Nadim can decide otherwise.

---

# Codex by hand, on Nadim's PC (2026-12-27, commit `a84e346`, the full prompt)

## Codex review — checkpoints 5 and 4

Branch codex-check-79 · Commit a84e346
Verdict — 1 blocking issue, 7 items to fix, 3 questions.

I reviewed the changes against origin/main, offline. I compared all six replaced functions with their previous definitions.

For readability, action_emails.sql below means supabase/migrations/20261227000000_action_emails.sql. Other SQL filenames are shortened the same way. Test files are under supabase/tests/database/.

### 1. Blocking issues

#### B1. Deleting an account can silently erase a required cancellation e-mail

Files

- action_emails.sql:462,621
- 20261226000000_outbox_and_tick.sql:37
- 20261220000000_main_tables.sql:85,187
- 20261222000000_sign_in.sql:371–380,395–399,607–615
- docs/runbook.md:236

What goes wrong

Deleting an account automatically deletes its profile, bookings and all e-mails attached to those bookings. The account deletion guard checks for active appointments only. A cancelled appointment no longer prevents deletion, even when its notification is still waiting.

Concrete scenario

1. A student cancels late, choosing « Malade ».
2. cancel_my_booking queues late_cancellation.
3. Before that notice leaves, IT deletes the account using the documented procedure.
4. PostgreSQL deletes the booking and its waiting notification automatically.

The counselor never receives the required notice. The same problem applies when she cancels an appointment before deleting its student's account.

This conflicts with docs/v1-scope.md:29–30,91. The runbook explicitly instructs administrators to cancel an upcoming appointment before deleting the account, so this is a supported sequence of actions.

Suggested fix

Extend the account deletion guard to refuse ordinary deletion while a relevant cancellation notification is queued or claimed. Define how undeliverable notifications and year-end deletion are handled separately. Do not copy personal information into the outbox.

Add a database test covering cancellation followed immediately by account deletion, for both directions of notification.

### 2. Should fix

#### S1. A booking retry can still return a false confirmation

Files: action_emails.sql:157–168; 20261221000000_book_slot.sql:181–190,218–240; 20261220100000_time_rules.sql:55–65; 49_action_emails.test.sql:316–334.

The revised retry path reads settings, the clock and the booking in separate statements.

Suppose Wednesday normally closes Monday at 13:35.

1. A retry reads the old 13:35 setting.
2. At 13:34:59, she changes the cutoff to 18:00.
3. The retry reads the clock at 13:35 and finds the request still pending.
4. It calculates the effective status using the old cutoff and returns confirmed.

The request remains pending and she can still refuse it.

The new regression test covers cancellation during the clock read. It does not cover a concurrent cutoff change.

Fix: Read the clock, then calculate the retry answer using one consistent database snapshot containing the booking, settings and recorded closures. Add a race against update_settings immediately before the old cutoff.

#### S2. Rebooking the same time leaves contradictory e-mails waiting

Files: action_emails.sql:49–55,70–77,352–353,613–621; docs/jobs-and-emails.md:104.

The cleanup identifies an appointment exclusively by its booking ID.

She cancels Wednesday at 10:05 and leaves the slot open. The same student immediately books Wednesday at 10:05 again, with the same topic. The replacement booking receives a new ID.

The outbox now holds both the cancellation and the new confirmation. Each remains valid when checked against its own booking. If the cancellation arrives last, the student could reasonably believe the replacement appointment was cancelled.

Fix: Define how a replacement booking at the identical date and time supersedes an earlier unsent cancellation or refusal for that student. Test this sequence with approval mode both on and off. Preserve notifications for genuinely different times.

#### S3. A second closure inherits the first closure's failed attempts

Files: action_emails.sql:94–103; docs/jobs-and-emails.md:147–148; 49_action_emails.test.sql:278–306.

The closure helper leaves an existing queued row completely untouched.

But queued also means an unsuccessful delivery waiting for another attempt.

Suppose the first closure notice has already failed four times. The closure is called off, another meeting is recorded in person, and the school closes the day again.

The new cancellation inherits the old notice's four attempts and delayed next_try_at. One more failure could exhaust the entire allowance for the newly cancelled meeting.

This matters particularly for an in-person meeting, because only the counselor can tell that student.

Fix: When a new closure adds information to a queued notice that has already been attempted, renew its delivery ID and retry allowance, make it immediately eligible, and preserve the original created_at for counting both closures.

Add a test with state = 'queued', attempts = 4 and a future next_try_at. The existing tests cover the other states.

#### S4. Students can retrieve information deliberately hidden from cancelled bookings

Files: action_emails.sql:428–429,468; 20261221000000_book_slot.sql:224–241; 20261224000000_student_reads.sql:65–67,87–102; 45_student_reads.test.sql:288–307.

my_bookings() removes the topic, the student's own words and the late-cancellation reason from cancelled bookings.

However, calling cancel_my_booking again with that cancelled booking's ID returns private.booking_answer, which includes those fields. The booking ID is available from my_bookings().

Someone using a student's still-signed-in phone can retrieve information the normal reading function deliberately hides.

This is inherited behavior in a function replaced here. I found no cross-student disclosure through this path.

Fix: Apply the same privacy filtering to inactive booking responses, including retries. Test the complete JSON returned by a repeated cancellation.

#### S5. An in-flight retry can receive an error for a booking that succeeded

Files: action_emails.sql:163–177,188–193,218–221; 41_booking_races.test.sql:432–445,627–650.

The retry check performed before locking can miss an uncommitted first booking. The second check happens after several possible early refusals.

For example, the first booking is still uncommitted when its retry arrives. Maintenance is switched on while the retry waits. The original booking succeeds and queues its e-mail, but the retry can return maintenance before looking for that booking again.

The student sees an error despite having an appointment.

Fix: Recheck the request ID before returning an early refusal that may have become applicable during the wait. Add a three-connection race involving the original booking, maintenance and its retry.

#### S6. Cancellation retry tests could pass even if the waiting e-mail was replaced

Files: 49_action_emails.test.sql:147–152,169–173,196–197,221–222,243–246; 41_booking_races.test.sql:205–209.

The booking and answer tests save the complete outbox rows and compare them after retries. The cancellation tests mainly compare the number and kinds of e-mails.

A regression that deletes a cancellation notification and creates another identical-looking one could pass those tests. Its delivery ID, creation time and retry history would have changed.

Fix: Save and compare complete outbox rows for repeated individual cancellations, late cancellations and whole-day cancellations. Give an existing queued row a nonzero attempt count before retrying.

#### S7. The proposed e-mail wording misses two booking states

Files: docs/emails.md:79–82,148–151,212–215,229–232,247–250; docs/v1-scope.md:102–103; action_emails.sql:344–353.

- Longer time already lost. A student asks for 50 minutes with approval mode on. Another student takes the following slot before the request e-mail leaves. The request remains pending, but its longer time is permanently dropped. The proposed request text only describes a longer time still awaiting her decision.
- Missing duration. The refusal and cancellation templates omit the duration, although V1 says every student e-mail states it.

Fix: Give e-mail 1 a long_status = 'dropped' variant, and explicitly settle whether refusal and cancellation messages must include the duration. Add the corresponding examples to the wording document.

### 3. Questions about intent

#### Q1. One e-mail per closure, or one for everything waiting?

docs/emails.md:390,407,441 says one e-mail per closure. docs/jobs-and-emails.md:164 says to combine all waiting closure notices. action_emails.sql:94–103 identifies notices by day and kind.

Two separate closures announced before the next run could therefore become one e-mail. The outbox also has no closure number linking the days of a particular closure.

Recommendation: One combined e-mail for everything waiting, with the correct reason beside each date. Record that decision consistently before implementing the sender.

#### Q2. Can a new booking replace an earlier cancellation at the same time?

docs/jobs-and-emails.md:104 defines the latest news per booking. docs/emails.md:204–215 identifies the appointment to the student by its time and topic.

Unsure whether the intended behavior in S2 is to suppress the earlier cancellation or explicitly explain that the new appointment replaces it.

Recommendation: Suppress an unsent cancellation when the same student has already secured the identical time again.

#### Q3. How will the app know whether she actually received her list?

docs/emails.md:406 proposes telling her that the list she received is outdated. 20261226000000_outbox_and_tick.sql:54–59 explicitly records when the list was queued. 49_action_emails.test.sql:265–271 describes this as the list having gone.

Those are different events. A list can be queued and still awaiting delivery.

Recommendation: Use confirmed delivery information for that sentence, or remove the assumption that she received it.

### 4. What I checked and found fine

| Area | Result from code inspection |
|---|---|
| Replaced functions | Compared all six against their latest previous definitions. The executable differences are confined to the e-mail changes, retry read order and shared longer-request helper. |
| Booking and e-mail together | The inserts occur in the same transaction. I found no exception handler that silently commits the booking after its e-mail insertion fails. action_emails.sql:323–355 |
| Duplicate actions | Ordinary retries and second taps return before queueing another message. action_emails.sql:218–234,428–430,499–508,593–595 |
| Counselor answers | Pending acceptance, refusal, granting 50 minutes and declining only the extra time select the intended e-mail kinds. action_emails.sql:519–564 |
| Cancellation at the cutoff | A confirmation queued by settlement is removed when the same appointment is cancelled. action_emails.sql:650–668; 47_tick.test.sql:258–310 |
| Repeated closures | Fresh queued notices cover both closures. Sent notices start again from the new closure. Claimed and failed notices preserve earlier coverage. The retrying queued state is the exception in S3. |
| In-person meetings | No student e-mail is queued. A school closure cancelling one still queues her notice. action_emails.sql:73–76,663–668 |
| Booking rules | The server still enforces the Beirut cutoff, same-week rule, horizon, holidays, Terminale restriction, one upcoming appointment, topic limits and longer-slot eligibility. action_emails.sql:236–318 |
| Locks | No new deadlock cycle found between the booking actions, counselor actions, closures and tick. The main booking and cancellation decisions read the clock after their existing locks. |
| Access and storage | The outbox remains private, row-level security stays enabled, new helpers have execution revoked, and the changed migration adds no student names, addresses or message bodies to the outbox. action_emails.sql:33–42,673–678 |
| Public repository | No new credentials or identifiable student information found in the diff. |

#### Verification

- git diff origin/main...HEAD and git log origin/main..HEAD inspected.
- npm test — 507 passed, 0 failed.
- git diff --check origin/main...HEAD passed.
- Database tests were reviewed but not executed. Docker and psql were unavailable locally. The JavaScript test result does not establish that the SQL race tests pass.
- No files changed, no branches created or switched, and no network or GitHub access used.

I excluded sending, scheduling, the switch, reminders and the requests-waiting job from the implementation verdict, as requested.

## What Claude Code did with it (2026-12-30)
Each finding was first played as a test on the uncorrected code. The corrections are in `20261227000000_action_emails.sql` (not merged yet, so no new migration), the tests in `49_action_emails`, `40_book_slot` and `41_booking_races`.

- **B1: real, corrected.** Deleting an account is refused (`email_waiting`) while an e-mail about one of its cancelled or refused appointments is queued or being sent. An e-mail given up, or a session whose time has passed, no longer holds the account; so the year-end deletion isn't blocked.
- **S1: real, corrected.** `private.retry_answer` reads the clock, then everything else in one look.
- **S2 and Q2: real, corrected as recommended** (Nadim, 2026-12-30), refusals included.
- **S3: real, corrected.** A line that has already been tried starts again with a new id and all its tries, and keeps its date, so it still covers both closures.
- **S4: real, corrected** in a function for the student only (`private.student_answer`): `private.booking_answer` also serves the counselor, who needs the reason of a late cancellation. It also applies once the session has ended.
- **S5: not as described.** Played with three connections, the second tap shares the lock of the first and gets its appointment, even with the switch waiting (test kept, race 13). What remains is the instant between its first look and the next line. Closed too: the request is looked up again before the early refusals.
- **S6: right, tests added.** Whole rows are compared, with failed tries on them.
- **S7: right.** `docs/emails.md`: a variant for the longer time already lost, and the length in the refusal and « annulé » texts. The French still waits for Nadim's approval, like all the texts there.
- **Q1: one e-mail for everything that waits** (Nadim, 2026-12-30).
- **Q3: as recommended.** « La liste que vous avez reçue » only if that list really left. To build with the sender.

**Results:** database tests 2192/2192. 18 protections removed or broken in turn: a test turned red each time.

## Claude's reviewer agents on these corrections (2027-01-01)
`code-reviewer` and `security-privacy-auditor`, before the last Codex review. Nothing wrong in the corrected functions.
- **`npm test` was red** after main came in: its new test lists every error code, and `email_waiting` wasn't in it. Added with the codes the app never receives.
- **For the sender (step 3), written in `docs/jobs-and-emails.md`:** an « annulé » whose sending fails must be dropped if the student has booked that time again; her closure line may count 0 appointments; a former student's address given to someone else.
- **A deletion that can't wait:** the way to do it is in `docs/runbook.md`.
- **Test added:** race 19, an account deleted while she cancels its appointment.
- **Left:** a refused deletion may leave the address in the database's own logs. Already true of `has_appointment`; the runbook keeps real students out until the logs are settled.

**Results:** database tests 2204 run, 0 fail (`00_setup` counted twice: the files ran in two halves). App tests 823 pass, 0 fail, 4 skipped. Lint 0 errors, build OK.

---

# Codex, second and last review: the corrections (2027-01-02)

_Run by Claude Code on Nadim's PC, on commit `6a7d8c3`. **GPT-6.3 Astra, High,** never fast mode (read in the session's own log). Copied in full, then what was done with it._

## Second review — checkpoints 5 and 4

**Verdict — 2 blocking issues, 5 items to fix, 1 question about intent.**

I reviewed commits `c830d2c` and `6a7d8c3` only, using the rest of the branch as context. Both blocking issues concern the new account-deletion procedure.

Below, `action_emails.sql` means `supabase/migrations/20261227000000_action_emails.sql`. Other SQL filenames are shortened similarly. Database tests are under `supabase/tests/database/`.

### 1. Blocking issues

#### B1. Urgent account deletion can silently discard multiple required notifications

**Files:** `docs/runbook.md:237`, `action_emails.sql:144–150,169–171,570,668,729`, `docs/v1-scope.md:29–30,91`.

The new emergency procedure tells the administrator to notify the intended recipient manually, then mark the waiting e-mail as failed.

However, its SQL marks **every queued e-mail about every cancelled or refused booking belonging to that account** as failed. It doesn't identify which notification the administrator handled.

**Concrete scenario**

1. A student's Thursday request is refused. The refusal waits in the outbox.
2. The student books Wednesday instead, then cancels late because they are ill.
3. The counselor's late-cancellation notification also waits.
4. The family requests immediate account deletion.
5. IT tells the student about the refusal and runs the documented SQL.

Both messages become `failed`. The account can now be deleted. The counselor never receives the required notification.

A cancellation committed between the administrator checking the situation and running the command creates the same risk.

**Suggested fix:** Replace the blanket update with a private, administrator-only operation that identifies the exact delivery IDs handled manually. Perform that operation and account deletion in one transaction. Refuse deletion if another required notification remains.

Add a test with two outstanding notifications for different recipients and another where a new cancellation arrives during the procedure.

#### B2. The new deletion guard conflicts with the procedure for reassigned school addresses

**Files:** `docs/runbook.md:237–238`, `docs/jobs-and-emails.md:240`, `docs/architecture.md:669`, `docs/emails.md:153–154,215–218`, `action_emails.sql:163–171`.

The corrections explicitly acknowledge this problem in `jobs-and-emails.md`, but the operational instructions still lead administrators into it.

**Concrete scenario**

1. IT gives a former student's address to another student.
2. The former student has a waiting cancellation or refusal.
3. IT follows the `account_conflict` procedure and tries to delete the former account.
4. `email_waiting` refuses deletion.
5. The preceding runbook instruction says to wait for the notification to leave.

Once sending is enabled, the new address holder could receive the former student's name, appointment and topic, including their own words.

This conflicts with rule 2.

**Suggested fix:** Give reassigned addresses a separate procedure. Prevent delivery to the reassigned address before cancelling or deleting the former account. Handle the student's outstanding notifications through a verified alternative, while preserving notifications intended for the counselor.

Add a regression test covering deletion of a former account with a waiting cancellation.

**Scope qualification:** No e-mail is sent by this branch today. The blocking finding concerns the corrected deletion procedure and its privacy implications when used as documented.

### 2. Should fix

#### S1. A retry can still report a confirmation while the counselor's change is uncommitted

**Files:** `action_emails.sql:197–210,268–270`, `20261223000000_counselor_day_and_settings.sql:443–501`, `20261220100000_time_rules.sql:55–65`, `49_action_emails.test.sql:448–472`.

The new `retry_answer` fixes the inconsistent reads identified in the first review. It still takes no lock against a decision already in progress.

**Scenario**

- Wednesday's cutoff is Monday at 13:35.
- At 13:34:59, the counselor moves the cutoff to 18:00. Her transaction remains uncommitted.
- At 13:35, a student retries an earlier request.
- The retry sees the old committed settings and returns `confirmed`.
- The counselor's transaction commits. The request is still pending.

The same problem occurs with a refusal started immediately before the cutoff.

The new test changes the settings inside the retry's own transaction. PostgreSQL immediately sees its own changes, so this test cannot reproduce the scenario above.

`docs/architecture.md:572` explicitly accepts a similar temporary discrepancy for the student reading screen. Unsure whether that exception also applies to a booking action's success response.

**Fix:** For retries that would convert a pending request into a confirmation, synchronize with the settings and day locks, then reread the clock and booking. Add genuine two-connection tests using the pattern in `48_tick_races.test.sql:257–266`.

#### S2. Obsolete messages can unnecessarily prevent account deletion

**Files:** `action_emails.sql:52–58,138–150,566–574`, `49_action_emails.test.sql:209–211,373–387`.

`has_email_waiting` checks the booking's status and the message's state, but never the message's kind.

Suppose a sender has claimed a booking confirmation. The student cancels freely before the cutoff. The claimed confirmation remains because `take_back_emails` removes only queued rows.

There is now no required notification, but deleting the account returns `email_waiting`. The same happens with an expired claim that hasn't been recovered yet.

The emergency runbook command cannot resolve a claimed row either.

**Fix:** Restrict the deletion guard to notifications that still require delivery. At minimum, distinguish cancellation, refusal and late-cancellation notifications from obsolete requests and confirmations. Test a timely student cancellation with a previously claimed confirmation.

#### S3. The student privacy regression tests can miss additional disclosed fields

**Files:** `49_action_emails.test.sql:392–418`, `40_book_slot.test.sql:537–542,797–802`, `src/state/studentState.test.js:142–157`.

The repeated-cancellation test filters the returned JSON down to four keys before checking it. If a future change exposes `long_reason`, `long_reason_other`, a name or another sensitive field through `student_answer`, this test could still pass.

The existing general field check examines `private.booking_answer`, while the corrected student responses now pass through `private.student_answer`.

The JavaScript test also still treats a cancelled student response containing a topic and late reason as its expected example.

**Fix:** Compare the complete student response for repeated cancellations, refused requests, ended sessions and same-slot retries. Include an appointment with a longer-time reason containing free text. Update the JavaScript fixture to reflect the corrected server response.

#### S4. A closure message can incorrectly say the counselor's list is outdated

**Files:** `docs/emails.md:294,322,411`, `docs/architecture.md:616`, `20261226000000_outbox_and_tick.sql:249–257`.

The corrected condition checks whether the list has left. It doesn't establish whether the list was prepared before the closure.

For example, the school closes Monday at 13:38 on Saturday. The list is prepared at 13:40 with the cancellations already included. The closure notification is delivered later.

The proposed condition still adds « La liste définitive que vous avez reçue pour ce jour n’est plus à jour. » even though that list already reflects the closure.

**Fix:** Remove the sentence, or include it only when the list was prepared before the relevant closure.

#### S5. The corrected documentation still contains contradictory implementation instructions

**Files:**

- `docs/jobs-and-emails.md:107,134` — the earlier instruction still describes reading settings before the booking, whereas the corrected helper reads the clock first and then uses one database snapshot.
- `docs/jobs-and-emails.md:167,266` — the decision is one combined closure message, but Q3 still recommends one per closure.
- `docs/emails.md:153,217,424` — refusal and cancellation now include duration, but the implementation table still says length on e-mail 3 only.

**Fix:** Update the older instructions alongside the corrections. These are precisely the documents a future maintainer will use to implement sending.

### 3. Questions about intent

#### Q1. Does « the same time » mean the same start or the entire appointment?

**Files:** `action_emails.sql:95–103`, `docs/decisions.md:7`, `49_action_emails.test.sql:333–356`.

The replacement helper matches student, date and start time. It deliberately ignores the end time.

Suppose the counselor cancels an approved 50-minute appointment from 10:05 to 10:55. The student immediately requests an ordinary appointment from 10:05 to 10:30.

The old cancellation disappears, although the replacement is shorter and could still be refused.

Unsure whether Nadim's decision includes this case.

**Recommendation:** Keep the same-start rule if intentional, document that it includes replacements of different lengths, and add a 50-to-25-minute regression test.

### 4. What I checked and found fine

| Area | Result |
|---|---|
| Ordinary account deletion | An uncommitted cancellation leaves the active appointment visible. Once committed, the waiting notification protects the account. `action_emails.sql:163–171`, `41_booking_races.test.sql:844–855`. |
| Year-end deletion | Previous-year notifications cannot hold accounts after their session starts. The planned deletion also removes bookings before accounts. `action_emails.sql:150`, `docs/jobs-and-emails.md:204–209`. The job itself doesn't exist yet. |
| Maintenance and retries | The additional lookup precedes the maintenance, class and missing-slot refusals. Race 13 covers the original booking, maintenance and retry together. `action_emails.sql:287–300`, `41_booking_races.test.sql:653–667`. |
| Replacement notifications | The deletion is restricted to the same student, date and start. Another student's notification, another start, a claimed row and the counselor's late-cancellation notice are preserved. `action_emails.sql:93–103`. |
| Repeated closures | A previously attempted row receives a fresh ID, zero attempts and immediate eligibility. Its original creation time survives unless the previous notification was sent. `action_emails.sql:122–131`, `49_action_emails.test.sql:313–326`. |
| Student privacy | I found no remaining student action returning the hidden topic or late reason through the corrected response paths. The counselor retains her separate response. `action_emails.sql:180–191,327,340,462,537,576,702,731`. |
| Cancellation retries | The new tests compare complete outbox rows, including failed attempts and delivery IDs. `49_action_emails.test.sql:196–200,224–227,251–255`. |
| Booking rules and locks | No new bypass of the server's time, school calendar, level, topic, length or one-booking rules found. No new deadlock cycle identified in ordinary booking and cancellation actions. `action_emails.sql:302–425,506–545`. |
| Permissions and storage | The new private helpers have execution revoked. No additional personal data is stored in the outbox. `action_emails.sql:783–790`. |

#### Verification

- Inspected `git diff origin/main...HEAD`, the branch history and both correction commits with `git show`.
- `git diff --check origin/main...HEAD` passed.
- **97 focused JavaScript tests passed**, including error messages and student state.
- Full `npm test` produced **809 passes, one failure and one skipped test**. `scripts/data-mode.test.js` could not load the locally missing Windows ARM64 Rolldown binding. This appears unrelated to the corrections.
- Database tests were inspected but couldn't be executed because Docker and `psql` were unavailable locally. I cannot independently confirm the recorded 2,204 database test results.

No files changed, no branches created or switched, and no network or GitHub access used.

---

## What Claude Code did with it (2027-01-02)
- **B1: real, corrected.** The runbook gave up every waiting e-mail of the account, hers included, when only one person had been told. Now `private.account_emails` lists each e-mail and who must be told, and `private.delete_account(address, ids)` gives up those named, in one go with the deletion. One left out, or arrived meanwhile: refused, and nothing has changed.
- **B2: real, corrected in the runbook.** An address now held by someone else never waits for `email_waiting`. Nothing is sent before step 3, so nobody can be reached by mistake today. **For the sender (step 3):** a way to stop every e-mail to one address, in `docs/jobs-and-emails.md`.
- **S1: left, on purpose.** For a second at most, a tap sent again can answer « confirmé » while her change is still being written. Nothing wrong is stored, and the next refresh corrects it. `my_bookings` has the same moment, accepted on 2026-12-24 (`docs/architecture.md` 8.4): a lock would make students wait on her.
- **S2: real, corrected.** Only the five e-mails that tell of a cancellation or a refusal hold an account.
- **S3: real, corrected.** The tests look at every field of the answer, and at the reason for a longer time. The app's own test used an answer the server no longer gives.
- **S4: real, corrected in the text's rule** (`docs/emails.md`): the sentence depends on when her list was written, not on when it was queued.
- **S5: real, corrected.**
- **Q1: the same-start rule stays,** whatever the lengths, since each e-mail says its own. Test added. To confirm with Nadim.

**Then Claude's `code-reviewer` and `security-privacy-auditor` (High) on these corrections:** nothing blocking.
- **Corrected in the database:** an e-mail that failed five times also holds the account. Otherwise it went with it, the alarm stopped, and nobody was told.
- **Tests added:** her whole day cancelled, and a closure, both hold the account.
- **Corrected in the runbook:** the order of the steps for an address given to someone else (also for a renamed student), a former student nobody can reach, a session under way.
- **For the sender, now precise in `docs/jobs-and-emails.md`:** the stop is on one account, not on the address, and is looked at just before sending; the sender keeps the moment it wrote each list.

**Results:** database tests 2219 run, 0 fail (`00_setup` counted twice: the files ran in two halves). 8 protections removed or broken in turn: a test turned red each time.
