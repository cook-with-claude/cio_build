# Codex review — checkpoints #2 and #4

Branch: docs/counselor-answers-2026-12-18 (a47b2f7), compared with main (c08f712).

Verdict: hold the database and booking implementation. I found 6 blocking design issues and 9 things that should be fixed. The largest risk is representing one appointment with two independently actionable booking rows.

This is a design-only review. No code or documents were changed, and no implementation tests were run.

## 1. Blocking issues

### B1. The second booking row conflicts with the existing schema

docs/architecture.md:159–179, 193–206, 313

The proposed part_of row is an online booking. It therefore requires a student, a topic and a request_id. However, the unique index on (student_id, request_id) prevents it from sharing its main booking's request ID.

The design doesn't specify where its own request ID comes from, whether its topic is duplicated, or how the database guarantees that it belongs to the correct main booking.

Scenario: She grants 50 minutes. The server copies the original booking's fields into the second row. The unique index rejects the insertion. Generating a fresh ID avoids that failure but leaves a second independently identifiable booking.

Suggested fix: Keep one booking representing the appointment and a separate table recording which slots it occupies. Give each occupied slot a unique constraint, and restrict each appointment to one or two consecutive slots.

If retaining part_of, explicitly define the child row's required fields, retry identity and database constraints. Prevent multiple children, chains, mismatched students, mismatched dates and independently changing statuses.

### B2. A student can potentially book again halfway through a 50-minute appointment

docs/architecture.md:155–158, 169–173, 301, 770

The one-booking rule allows another booking when the session ends. The main booking stores its original slot's end time, and the second row is explicitly excluded from counting.

Scenario: A student has a granted appointment from 08:40 to 09:30. The main row ends at 09:05. At 09:06, a check using that row's end time permits another booking, although the student is still in session.

The same ambiguity affects the booking card, reminders, summary and duration shown in e-mails.

Suggested fix: Define one authoritative appointment start and end. Granting the extension must change the appointment's effective end to 09:30. Every consumer must use that full interval.

Test booking again at 09:04, 09:05, 09:29 and 09:30.

### B3. A whole-day cancellation can cancel half an appointment

docs/architecture.md:169–173, 274, 375, 384–390, 419

cancel_day cancels each active booking whose session hasn't started. The second row has a different start time.

Scenario: A 50-minute appointment runs from 08:40 to 09:30. At 08:55 she cancels the day. The main row has started, but the second row starts at 09:05. Applying the documented selection to individual rows cancels the second half of a session already underway.

There are related gaps:

- cancel_my_booking checks ownership but doesn't explicitly reject a child booking ID.
- cancel_booking cancels both rows but only mentions optionally closing the slot, singular.
- A sudden school closure inherits the whole-day cancellation problem.

Suggested fix: Make every action operate on the complete appointment. Determine whether it has started using its original start time. Cancel or preserve both occupied slots together, with one notification. Reject child IDs as direct action targets or resolve them to the main booking before checking anything.

### B4. accept_long can grant extra time without a valid longer-time request

docs/architecture.md:313, 345, 353, 373

The documented eligibility for answer_request is a pending booking or a requested extension. All three answers appear to be available under that condition.

It doesn't explicitly require long_status = requested for accept_long.

Scenario: A student requests an ordinary appointment without a longer-time reason. The counselor submits accept_long directly. The appointment is pending and the next slot is free. The documented checks permit the action.

Another case is a dropped extension whose next slot becomes free again because the other student cancels.

Suggested fix: Require all of the following on the server before granting an extension:

- The main booking is active and has not reached its cutoff.
- Its extension is still requested and has a valid reason.
- The next slot is on the same date, immediately adjacent, within the same bell period, open and available.
- The appointment doesn't already occupy a second slot.

Recheck these conditions under the transaction's locks, including Calendar availability when M4b is enabled.

### B5. The new race introduces a gap in the documented lock order

docs/architecture.md:272, 313, 350–353

The existing lock order is settings → student profile → bookings → slots.

Booking the next slot now also modifies another student's earlier booking to drop their extension. The design says both competing actions lock the next slot, but doesn't explain when the earlier booking is locked.

Scenario:

1. The counselor's accept_long locks A's booking.
2. Student B's book_slot locks the next slot.
3. The counselor waits for that slot.
4. B tries to lock A's booking to mark the extension dropped.

Each transaction is waiting for the other. The database must abort one.

There is also a case where A's extension request is still being created when B checks for earlier requests.

Suggested fix: Specify one locking protocol for creating a longer request, granting it and booking its next slot. A simple option for this school's volume is a shared, per-day transaction lock for all actions affecting that day's availability. Keep the existing unique slot index as the final protection.

Test both commit orders and simultaneous creation of the original request.

### B6. The cutoff job doesn't cover every waiting extension or clearly guarantee settlement after a settings change

docs/architecture.md:232, 264, 312–313, 340, 372, 386, 405–413

There are two gaps.

First scenario: Approval mode is off. A booking is already confirmed with long_status = requested. The cutoff passes. Tick step 1 explicitly processes pending requests. This booking is already confirmed, so its extension can remain stored as requested indefinitely.

The effective status rule says the extension reads as dropped, creating a difference between stored and displayed state.

Second scenario: Saturday's 13:35 tick is late. At 13:36 the counselor changes the cutoff hour. update_settings records Monday in days_closed. The tick subsequently processes requests only when the day isn't already in days_closed.

I'm unsure whether update_settings is intended to perform the complete acceptance and confirmation procedure. The document says it records closed days and calls it the same step, but cancel_day explicitly anticipates already-recorded days with unresolved requests.

Suggested fix: Define one shared, repeatable settlement procedure used by the tick, update_settings and whole-day cancellation.

It must:

- Confirm pending bookings and set auto_accepted.
- Drop every unanswered extension, including extensions on already-confirmed bookings.
- Queue exactly one appropriate confirmation for each newly accepted booking.
- Work even when days_closed already exists.
- Preserve the original list deadline.

The list must use the same effective results while settlement is delayed.

## 2. Should fix

### S1. part_of is too easy to count, display or contact independently

docs/architecture.md:169–177, 256–264, 302, 413, 443, 464–465, 493–494, 580–582

The comment says child rows are never counted, listed or e-mailed independently. Several actual procedures still refer to all confirmed online bookings or booking IDs.

A granted appointment could therefore produce two reminders, two Calendar events, duplicate entries in the counselor's list, or consume two units of the daily booking limit.

Fix: Use one common appointment-level query for every read, count and notification. Keep slot occupancy separate from appointment identity.

My recommendation on structure: Use one booking plus one or two occupied-slot records. It is simpler to maintain because reasons, statuses, reminders, cancellations and Calendar identifiers exist only once. Keeping part_of is possible, but requires substantially more protections throughout the app.

### S2. Calendar updates are incomplete when approval mode is off

docs/architecture.md:315, 373, 491–496
docs/v1-scope.md:100

A confirmed 25-minute booking already has a Calendar event. Granting 50 minutes changes its duration without changing its confirmed status.

The Calendar section describes creation, moving and cancellation, but doesn't specify duration changes. The server's busy-time check also lists book_slot and list_bookable_slots, omitting accept_long.

Fix: Update the existing event using the main booking's event ID when the extension is granted. Check the prospective second slot against current busy times. Test retries and cancellation after extension.

### S3. The reason constraints allow unexpected free text

docs/architecture.md:187–191, 268, 313, 658
docs/rules.md:7

The constraint comparing long_reason = 'autre' with the presence of long_reason_other has a nullable left side. With a null reason, that comparison can evaluate to SQL NULL, which doesn't reject the row.

A normal booking could therefore carry unauthorized free text unless book_slot separately rejects it.

The test plan also refers to a reason without a longer request, although the API defines the reason itself as the request.

Fix: Explicitly enforce these combinations:

| Request | Reason | Additional text |
|---|---|---|
| Ordinary | None | None |
| Longer, fixed reason | Allowed list value | None |
| Longer, « Autre » | autre | 1–30 valid characters |

Test all invalid combinations directly against the server and database, including whitespace-only text and invisible characters.

### S4. The counselor's individual cancellation needs an explicit time limit

docs/architecture.md:373–375, 387, 811
docs/decisions.md:8, 72

The counselor can refuse an automatically accepted appointment using cancel_booking. That function doesn't explicitly reject a session that has already started or finished.

A delayed action from an old tab could cancel yesterday's appointment and send an incorrect e-mail.

Fix: Require an active appointment whose original start time is still in the future, consistent with whole-day cancellation. Return the existing session_started error otherwise.

### S5. The server's bell-period check needs a concrete definition

docs/architecture.md:230, 299, 313, 621, 659
docs/rules.md:18

The reference table contains valid slot starts. It doesn't explicitly identify the bell period to which each slot belongs.

Two individually valid adjacent slots can cross a bell. For example, 12:25–12:50 followed by 12:50–13:15.

Fix: Generate a bell-period identifier or window boundaries alongside each valid slot. Require matching dates and periods both when requesting and granting an extension. Include tests for every bell and all supported slot lengths.

### S6. Taking the next slot in person has no defined effect on a waiting extension

docs/architecture.md:313, 352–353, 369–383

Only another student booking the next slot explicitly drops the request.

If the counselor records a walk-in on that slot, protects it or closes it, the waiting request may remain in her queue even though it cannot be granted.

Fix: Define one rule for when an extension becomes impossible, and apply it to every action changing the second slot's availability. Cover the behavior when that slot later becomes free.

### S7. Retry behavior needs to distinguish a completed extension from a failed one

docs/architecture.md:345, 355–361, 373

A successful accept_long changes the request from requested to granted. A repeated call no longer meets the documented eligibility condition.

The general retry rule promises success when the requested state already exists, but the order of these checks needs spelling out.

Fix: Recognize an already-granted appointment before rejecting an ineligible request. Test a lost reply, two counselor accounts granting simultaneously, cancellation between retries and a retry after the cutoff. No second occupancy or extra e-mail should appear.

### S8. Some current review instructions still use the old rules

- docs/definition-of-done.md:25 — tests only 14:59 / 15:00 / 15:01.
- .claude/agents/code-reviewer.md:16 — still calls 15:00 the default.
- .claude/agents/qa-tester.md:20 — still directs testing around 15:00.
- .claude/agents/security-privacy-auditor.md:19 — omits the new reason and its 30-character limit.
- docs/roadmap.md:57 — double sessions remain parked, while docs/v1-scope.md:96–102, 133 includes them in V1 and excludes parked work.
- docs/architecture.md:677 — the privacy inventory omits the longer-appointment reason.
- docs/v1-scope.md:41 — the retention summary also omits it.

Update these together so the next builder and reviewer receive consistent instructions.

### S9. The new tests need more coverage of the complete appointment lifecycle

docs/architecture.md:656–661

The new test list covers the main booking and grant race. Add these cases before implementing the schema:

| Test | Expected result |
|---|---|
| Grant an ordinary request or a previously dropped extension | Refused |
| Grant while the next slot becomes a walk-in or Calendar busy period | No overlap |
| Cancel using the second row's ID directly | Cannot independently change it |
| Cancel the day halfway through a long session | Both halves preserved |
| Late cancellation of a long session | Both slots closed, one notice |
| Confirmed booking with unanswered extension at cutoff | Extension dropped, no duplicate confirmation |
| Tick delayed while the cutoff setting changes | One confirmation and one list at the original deadline |
| Granted appointment, all downstream operations | One list entry, reminder, Calendar event and booking-limit count |
| Year-end deletion of a granted appointment | Both occupied slots, reason and associated event removed |
| Retry granting after the first reply is lost | One appointment, unchanged duration, no duplicate mail |
| open_day repeated after she manually opens 07:45 | Explicitly agreed behavior preserved |

## 3. Questions about intent

1. Is approval mode supposed to start enabled?
   docs/decisions.md:8 says “Approval mode: on”. docs/architecture.md:128 defaults it to false, and docs/v1-scope.md:65 explicitly says off by default. I'm unsure whether the counselor requested a new default or was describing behavior when enabled.
2. What happens when the slot length isn't 25 minutes?
   docs/v1-scope.md:67–69, 96–101 allows 15, 20, 25, 30 and 45 minutes. Two 15-minute slots produce 30 minutes, and two 20-minute slots produce 40. The student wording and e-mails promise 25 or 50 minutes. I recommend offering extensions only in weeks prepared with 25-minute slots until another behavior is agreed.
3. What does « Refuser » mean when the ordinary appointment is already confirmed?
   docs/v1-scope.md:100 and docs/architecture.md:373 leave this unclear. Does she refuse only the extra time or cancel the entire appointment? I recommend keeping the confirmed appointment and requiring « Annuler » to cancel it.
4. Does the student receive an update when a confirmed 25-minute appointment becomes 50 minutes?
   docs/architecture.md:373, 451–455 and docs/v1-scope.md:102. The prohibition on additional counselor e-mails is clear. The student's message when only the duration changes needs an explicit rule.
5. Should a manually opened 07:45 slot stay open when she clicks « Ouvrir la journée » again?
   docs/architecture.md:369 specifies an empty 07:45 cell. I recommend preserving her explicit choice and testing it.

## 4. What I checked and found fine

- Automatic acceptance: docs/architecture.md:264, 301, 312, 373, 386, 407, 412, 625, 631–641 consistently describes expired pending requests as confirmed. The one-booking check counts them, late cancellation requires a reason, and the counselor uses cancellation after cutoff. The settlement gaps in B6 remain.
- Old automatic-decline references: I found no current operative instruction requiring automatic decline. Remaining references in docs/architecture.md:164, 407, 802, 819, docs/decisions.md:55 and earlier review reports describe superseded behavior or historical findings.
- Beirut time: docs/architecture.md:285–288, 321–337 uses the database clock after locking, local calendar dates and Monday–Sunday weeks. The two-day deadline includes weekends and holidays. At exactly 13:35 the cutoff applies.
- Same-week rule and horizon: docs/v1-scope.md:107–120 agrees with the server design. Monday closes Saturday, Tuesday closes Sunday, and later weeks remain subject to the 14-day horizon.
- Default cutoff and list: docs/architecture.md:126–127, 340–342, 458 includes 13:35 as an allowed default and calculates 13:40 correctly.
- 07:45 protection: docs/architecture.md:369–371 puts the default protection in the server action, allows manual opening and preserves the copied week's choices.
- Slot exclusivity: docs/architecture.md:202–206, 348–353 retains the unique active-booking constraint. It protects the second slot once occupied. B5 concerns transaction coordination around that constraint.
- Access and privacy: docs/architecture.md:65–73, 93–100, 248–276, 520–532 specifies exact CPF-domain checks, counselor authorization, ownership checks, restricted database access and server-only secrets. I found no new documented route granting another student access to a longer-appointment reason. Actual enforcement remains unverified until implementation.
- Year-end deletion: docs/architecture.md:169, 426–435 provides cascading deletion and calendar cleanup. The proposed reason fields live on the booking, so they are covered by booking deletion.

Recommendation before M1: Resolve B1–B6 before creating the tables. In particular, settle the distinction between an appointment and the slots it occupies now. That choice affects almost every later booking function, scheduled job and e-mail.

---

## Claude Code's notes (2026-12-18)

Every finding was checked against the documents at a47b2f7. **All 6 blocking issues and all 9 "should fix" are real; none is disputed.** S3 in particular: `(null = 'autre') = (text is not null)` is SQL NULL, which a check constraint accepts. All are fixed in `docs/architecture.md` (summary paragraph at its end):

- **B1, S1:** Codex's recommended structure is taken: one booking per appointment, plus `public.slot_holds (slot_id primary key, booking_id, position 1|2)`. Its primary key replaces the partial unique index on `bookings.slot_id` as the "one appointment per slot" guarantee, for ordinary, 50-min and in-person bookings alike. Holds are deleted by a trigger when a booking leaves pending/confirmed; a deferred trigger checks the shape at commit; `on delete restrict` stops a held slot being removed. `part_of` is gone.
- **B2:** the booking's `end_time` is the whole session; granting moves it. The one-booking check, reminder, lists, e-mails and calendar all read it.
- **B3, S4:** every cancel acts on the whole booking and judges "started" on its `start_time`; `cancel_booking` returns `session_started` once started; `close_slot` closes every held slot. There are no child ids left to target.
- **B4, S7:** `answer_request` checks "already in the asked-for state" first, then the cutoff, then `long_status = 'requested'` (new `not_requested`), the single hold, the next slot open/free/not busy. `dropped` is final.
- **B5:** a per-day transaction lock (`pg_advisory_xact_lock`) after the settings lock, before the profile; several days in date order.
- **B6:** one shared, idempotent `private.settle_day(D)` used by the tick, `update_settings` and both day cancellations; runs whether or not D is in `days_closed`; drops waiting times on confirmed bookings too; never moves a recorded list time.
- **S2:** a grant updates the existing calendar event (same id); `accept_long` checks busy times.
- **S3:** the shapes are enforced with `is not distinct from`; a longer time is online-only; direct-to-table tests added.
- **S5:** `private.slot_starts` carries each start's bell period.
- **S6:** one "no longer possible" rule, applied by every action that changes the next slot.
- **S8:** `docs/definition-of-done.md`, `.claude/agents/code-reviewer.md`, `qa-tester.md`, `security-privacy-auditor.md`, the privacy table (section 15) and the retention line in `docs/v1-scope.md` updated. `docs/roadmap.md`'s "Double sessions" was already marked decided on the branch after a47b2f7.
- **S9:** all listed cases added to section 14.

**Questions, answered by Nadim (2026-12-18):** (1) approval mode **on** by default; (2) longer appointments **only in 25-min weeks**; (3) with approval off, « Refuser » on a confirmed booking declines **only the extra time**; (4) the student gets a short « Votre rendez-vous passe à 50 minutes » e-mail, and the **7:00 reminder states the length**; (5) answered from the design: `open_day` only fills empty cells, so a 7:45 she opened stays open (test added).
