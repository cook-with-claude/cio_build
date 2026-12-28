# Codex checkpoint #4, second review: the corrections of PR #73

_Run by Khaled's Claude Code on 2026-12-28, by hand, with the Codex CLI 0.166.0: **GPT-6.3 Astra, effort extra high**, on commit `64c5e2d`. The first review is `2026-12-26-live-data.md`; this is the second one saved here. Khaled's notes say Astra also looked at the corrections on 2026-12-27, before they were pushed; that answer wasn't saved in the repo, so this was probably the third look. `docs/codex-review.md` says never a third without asking: Khaled asked for this one. No Docker on that computer, so no database test could run there; they pass on GitHub. Three Claude reviewers read the same commit at the same time (retries, security, clock and cutoff). What was done with it all is at the end._

**Verdict: keep the checkpoint open.** I found eight blocking issues, including cases where a retry removes a newer change, a cancelled meeting is recreated, and a student receives a false confirmation.

Reviewed `feat/live-data` at `64c5e2d`, including the corrections in `ed644b2`. The two subsequent merges did not change the reviewed store and API implementations.

I reproduced the failures below locally with controlled fake-server responses. The database functions were inspected separately. The live stores are still disconnected from the screens, so these are findings about what the stores deliver to their future callers.

## 1. Blocking issues

### B1. A successful action can return student information after access has been revoked

`src/state/liveData.js:104–115,180–183,208–210,231–232`  
`src/state/useCounselorStore.js:115–118`  
`src/state/useStudentStore.js:165–178`

**Reproduced.**

1. The counselor accepts a request. The database answers successfully, but the answer is delayed.
2. Her account loses counselor access.
3. Another reload receives `not_counselor`. The store correctly clears its snapshot.
4. The previous successful answer arrives.

The original action still resolves with the booking, including the student's topic and free text.

My reproduction returned `noAccess` from the store and `confirmed` with the student's test topic from the action.

The equivalent student action also returned its booking after `stop()`.

The current tests check that late **loads** cannot restore data. They miss successful **actions** returning data after the account has ended.

**Suggested fix:** Check the engine generation and terminal state after every awaited attempt, including successful attempts and their reloads, before releasing any answer to the caller. Test both the original call and its retry.

### B2. A request awaiting its token can still leave after the store stops

`src/lib/api.js:76–83,86–102`  
`src/state/liveData.js:192–207,268–273`  
`src/state/useStudentStore.js:65–68`

**Reproduced.**

A student starts deleting their timetable. The API is waiting for `accessToken()`. The store stops because the account changes. The token promise subsequently resolves.

The API sends the deletion anyway. Its only check after obtaining the token is whether the 15-second timer expired.

I also reproduced the dependent `daysOff` request starting after the student's store had already entered `noAccess`.

The token in my first reproduction belonged to the previous account. I did **not** establish that the next account's token is used when the documented per-account token provider is implemented correctly. That integration belongs to step 4.

However, `createApi` also permits omitting the provider altogether. With an API whose identity changes during a load, I could combine one student's profile with another student's booking. Checking the profile identity alone cannot detect that combination.

**Suggested fix:** Give each account's API a cancellation signal that is invalidated on sign-out, role loss or store disposal. Check it after asynchronous token retrieval and before dependent reads. Require the account-bound provider for live use.

### B3. A lost timetable action can still undo a newer action in another tab

`src/state/liveData.js:73–75,126–164,213–231`  
`src/state/useStudentStore.js:57–70,149–155`  
`supabase/migrations/20261224000000_student_reads.sql:253–279,310–321,346–348`

**Reproduced in both directions.**

The correction protects actions belonging to one engine. Each tab has its own engine and its own `touched` map.

Concrete sequence:

1. Tab A sends a deletion that never reaches the database.
2. Its verification reads the original timetable. Another part of that load is delayed.
3. Tab B saves a new timetable successfully.
4. Tab A finishes its verification using the previously read timetable.
5. Tab A retries the deletion and erases Tab B's save.

| Older lost action | Newer successful action | Final result |
|---|---|---|
| Delete | Save | Timetable deleted |
| Save | Delete | Timetable restored |

Both actions reported success.

This requires neither a 15-second timeout nor an original request arriving late. The first request never reached the database.

I also reproduced a lost `cancelDay` in one store undoing a successful `openDay` in another.

**Suggested fix:** Use a server-side revision check under the existing locks for operations capable of overwriting newer changes. A client-side comparison cannot close the interval between the verification read and the retry. Until that protection exists, avoid automatically repeating destructive writes whose freshness cannot be established.

Add two-store tests in both directions.

### B4. The conflict tracking misses actions that change the same slots

`src/state/useCounselorStore.js:103–110,169–183,204–218`  
`src/state/liveData.js:224–231,312–316`

The paths describing conflicting actions are incomplete.

**Reproduced with a single store.**

| Older lost action | Newer action | Result of the older retry |
|---|---|---|
| Refuse a pending request | Close the day | Releases the previously occupied slot back to students |
| Close the day | Refuse a pending request | Removes the newly released slot |
| Undo a previous copy | Open the day | Removes a copied slot from the reopened day |
| Copy a week | Undo an earlier copy | Restores a time the undo just removed |

The first example is particularly serious. The counselor closes Wednesday while the refusal is unresolved. `close_day` preserves the occupied slot. The older refusal is then repeated, freeing that slot. Wednesday now has a bookable time again.

The relevant SQL behavior is in:

- `20261222100000_counselor_actions.sql:451–455,551–557`
- `20261223000000_counselor_day_and_settings.sql:404–424`
- `20261223100000_closure.sql:573–589`

`refuseRequest` records only a booking path, although it can release a slot. `undoCopy` records only its action name, although it can remove slots across a week.

**Suggested fix:** Describe all the resources each action can change, including released slots and the destination week of an undo. Serialize conflicting operations and suppress superseded retries in both directions. Add tests that verify the resulting grid, not only the number of calls.

### B5. A third click can be swallowed and reported as successful

`src/state/liveData.js:307–324`

**Reproduced.**

The duplicate-click protection returns the original promise whenever the same action name and content are still pending. It does not check whether an intervening, opposite action occurred.

I tested the following sequences:

| Clicks | Calls actually sent | Final state |
|---|---|---|
| Delete → Save → Delete | Delete, Save | Timetable still present |
| Open → Cancel day → Open | Open, Cancel day | Day remains closed |

All three promises resolved successfully in each example.

For the timetable case, the original deletion was waiting for its reload. The newer save had already succeeded and appeared in the store when the second deletion was requested.

**Suggested fix:** Only combine duplicate clicks while no intervening conflicting action has occurred. Otherwise queue the new operation or reject it as `busy`. Ensure an older promise's cleanup cannot remove a newer pending entry.

### B6. « Réessayer » can recreate a meeting cancelled since the original click

`src/state/useCounselorStore.js:225–244`  
`src/state/useCounselorStore.test.js:504–511`  
`docs/counselor-screens.md:158–162`

**Reproduced. The current test explicitly requires this behavior.**

1. An in-person meeting is saved. Both answers are lost.
2. Another counselor account cancels the meeting, possibly as part of cancelling the whole day.
3. The first counselor presses « Réessayer ».
4. The database correctly returns the original meeting with status `cancelled`.
5. The store generates a fresh request ID and creates another meeting.

My reproduction sent IDs `13, 13, 13, 14`.

The documented retry contract requires the same ID and details. The store converts a retry into a new booking without an explicit new decision.

For an in-person meeting, there is no automatic student notification to correct the misunderstanding.

**Suggested fix:** Return the cancelled status or `changed_meanwhile`. A new meeting should require a distinct creation action. Replace the test that currently expects recreation.

### B7. A refused request can be shown as automatically accepted at the cutoff

`src/state/useStudentStore.js:71–95,108–115`  
`src/state/studentState.js:105–119,218`  
`src/state/useStudentStore.test.js:327–351,695–719`

**Reproduced in two separate situations.**

**Between loads:** The last snapshot contains a pending Wednesday request. The counselor refuses it just before Monday's 13:35 cutoff. The student's clock reaches 13:35 and the verification request fails.

The stored result becomes:

- `status: confirmed`
- `autoAccepted: true`
- cancellation permitted as a late cancellation

The actual booking is refused.

**During the second load:** The first set of reads disagrees, so the store requests another set. The second booking response was obtained before 13:35 and arrives after 13:35. The counselor refused the request in between.

The second set is converted without checking again whether it crossed the cutoff. My reproduction showed `confirmed`, `autoAccepted: true` and **`stale: false`**, although the server's current status was `refused`.

The existing cutoff-crossing test covers the first set of reads only.

**Suggested fix:** Distinguish a locally predicted acceptance from a server-confirmed result. Keep cancellation available while checking, but do not assert a definitive outcome when the relevant read predates the cutoff. Apply the crossing check to the final set of reads too, with a bounded fallback when verification fails.

### B8. A cutoff change can produce the wrong cancellation rule for an already confirmed appointment

`src/state/studentState.js:49–74`  
`src/state/useStudentStore.js:71–82`  
`src/lib/rules.js:206–209`

**Reproduced.**

Monday at 13:34:55, a student has an ordinary confirmed Wednesday appointment.

- The settings read obtains the old cutoff of 13:35.
- The counselor moves the cutoff to 15:00 before 13:35.
- The slots read returns after 13:35 and correctly reports Wednesday as open.
- The store keeps the earlier settings.

The resulting `cancellationKind` is `late`. The database still permits free cancellation.

`isCutoffOutdated()` checks only pending appointments and requested extensions. `crossed()` likewise depends on a booking changing status. Neither catches an ordinary confirmed appointment.

This also unnecessarily asks a minor for a cancellation reason.

**Suggested fix:** Check the disagreement between the server's day status and the settings independently of the booking's approval status. Cover confirmed appointments, pending requests and outstanding extensions.

## 2. Should fix

### S1. A lost refusal of extra time can be counted as successful after the booking was cancelled

`src/state/useCounselorStore.js:43–52`  
`docs/counselor-screens.md:110`

Reproduced with an already confirmed appointment requesting 50 minutes. The refusal was lost, then the student cancelled late. The reloaded row had `status: cancelled` and `longStatus: dropped`.

`refusalCheck` returned `done` because it checked only `longStatus`.

Require the appointment to remain confirmed before interpreting `dropped` as successful refusal of the extension.

### S2. The counselor's screens can disagree about acceptance after the cutoff

`src/state/useCounselorStore.js:271–272`  
`src/state/selectors.js:77–86,109–120`

After advancing the clock past 13:35 without a new load, I obtained:

- One pending request in the counselor's state.
- Zero confirmed upcoming appointments.
- One automatically accepted appointment in « Liste définitive ».

The summary applies the clock rule independently. The other consumers receive the original pending status.

Use one shared calculation of effective booking status, including the outcome of unanswered extensions. This inconsistency exists even with an accurate counselor clock.

### S3. A newly announced school closure can leave a student with an active appointment

`src/state/studentState.js:49–74,169–175`  
`src/state/useStudentStore.js:78–82`  
`docs/architecture.md:523`

A booking read taken just before a school closure can return a pending or confirmed appointment. The slots response taken afterwards says `holiday`, with no corresponding held time.

I reproduced a single load that retained the pending appointment, displayed the closure and allowed free cancellation. No additional read was requested.

The database cancels those appointments during the closure. Treat this combination as a disagreement and reload before presenting it as current.

### S4. An action can return an older booking than its own reload

`src/state/liveData.js:180–183,208–210,231–232`  
`src/state/useStudentStore.js:162–169`  
`docs/student-screens.md:61`

I reproduced a booking action returning `pending` after its own reload had already obtained `confirmed`. The equivalent case with a subsequent refusal returned `pending` while the store contained `refused`.

The screen plan explicitly tells builders to use the action's returned status.

Reconcile the returned booking with the latest reliable reload before giving the result to the screen. Keep the action-specific fields the reload intentionally omits.

Also derive the returned `studentId` from the bound profile. Currently the caller can supply a different ID at line 169. The database still uses the authenticated identity.

### S5. A dropped reload can leave a false « Le planning est à jour »

`src/state/liveData.js:126–131,147–152,180–183,209–210`  
`src/lib/errorMessages.js:69–73`  
`docs/foundation.md:114`

Reproduced while an unrelated settings change was still running.

The counselor's attempted acceptance received `already_answered`. Its reload was discarded because another write remained in flight. The state still showed the request as pending, `stale` was false, and the error sentence said the planning was up to date.

Wait for a usable reload before promising freshness, or expose that verification is still outstanding.

### S6. Several counselor actions can run before the first load

`src/state/liveData.js:287–310`  
`src/state/useCounselorStore.js:169–183,200–203,225–250`  
`src/state/useCounselorStore.test.js:539–568`

While the store was still `loading`, I could send whole-day cancellation, request acceptance, copying, undoing and meeting creation.

The equivalent student actions reject with `not_ready`.

Apply the readiness guard consistently. Extend the counselor test to cover the period after `start()` and before the first successful load.

### S7. A clock correction during use can leave an appointment permanently promoted in the cached view

`src/state/useStudentStore.js:108–115`  
`src/lib/serverClock.js:31–45`

The daylight-saving correction itself passed.

A separate problem appears when the device's clock changes after the offset has been measured. I advanced it past the cutoff and corrected it back while the verification request was unresolved.

The result was an automatically confirmed appointment at 13:34 with free cancellation.

`stateNow()` settles the previously settled view, so it cannot restore the original pending status when the clock moves backwards.

Derive time-dependent status from the original loaded state. Consider measuring elapsed time from a monotonic clock between server measurements.

### S8. The same-week message disappears when the cutoff passes between loads

`src/components/student/availability.js:74–88`  
`src/state/studentState.js:214`  
`docs/v1-scope.md:124`

Before 13:35 on Monday, Thursday has a free slot. After the clock crosses 13:35, before another successful load, I obtained `none-available` instead of `same-week`.

`freeTomorrow` exists but is empty because the earlier server response listed Thursday's actual free time. Its presence prevents the fallback calculation.

Use the already known free times when the day has just entered the same-week restriction, or refresh that information at the transition.

### S9. The expired-request sentence is misleading for a 50-minute request

`src/lib/errorMessages.js:72`  
`src/lib/errorMessages.test.js:60`  
`supabase/migrations/20261222100000_counselor_actions.sql:504–518`  
`docs/v1-scope.md:101–105`

When a 25-minute booking was already confirmed and only the additional 25 minutes were waiting, an attempted grant after the cutoff can receive `request_expired`.

The sentence says the request was automatically accepted. The extra time was actually dropped.

Use wording that distinguishes confirmation of the appointment from granting the requested extension, or use a neutral sentence and show the refreshed duration.

### S10. The live summary still cannot represent a closure after the cutoff

`src/state/selectors.js:99–126`  
`src/lib/messages.js:201–232`  
`docs/emails.md:286–289,327–338`

The duration correction works for ordinary appointments.

However, even when I supplied the recorded closing moment manually, a day subsequently closed by the school produced « Aucun rendez-vous … vous n’avez rien à faire » despite a cancelled in-person meeting in the state.

The mail specification includes a separate closure section. The current selector and formatter cannot produce it.

The missing counselor database read is already documented in `docs/counselor-screens.md:15`. The formatter and selector also need support, including the in-person cancellations the current database already returns.

### S11. The meeting retry cache can give two answers to the same double click

`src/state/useCounselorStore.js:228–259`

I sent two identical meeting clicks while the first call was pending and made that single call return a generic refusal.

The first caller received `refused:unknown`. The second received `noAnswer:no_answer`.

The second invocation considers itself a retry because the first invocation has already inserted the meeting into `unanswered`, even though both share the same pending promise.

Record unanswered meetings after an uncertain outcome, or keep that distinction inside the shared operation. Clear abandoned entries containing student names when the operation or account is discarded.

### S12. Conflict detection is also too broad in some places

`src/state/useCounselorStore.js:27–35,144–148,213–219`

A lost cancellation of an 08:40 appointment was prevented from retrying because the counselor protected an unrelated 14:30 slot on the same day.

I obtained `changed_meanwhile`, with the original appointment still active.

Use the actual affected times, including both halves of a 50-minute booking. The current separate `grid`, `freed` and `changed` paths make the omissions in B4 and this excessive suppression difficult to reason about together.

### S13. A retry can open a slot of a different length

`src/state/useCounselorStore.js:132–148,186–197`  
`supabase/migrations/20261222100000_counselor_actions.sql:356–368`

I clicked an empty 08:40 cell in an unprepared 25-minute week, lost the request, then changed the default duration to 45 minutes.

The retry created an 08:40–09:25 slot. The original cell had represented 08:40–09:05.

The empty-cell comparison ignores the effective week duration. Include it when checking whether a grid action can safely be repeated.

### S14. Explicit permission denial other than the named business errors retains student details

`src/lib/api.js:61–67`  
`src/state/liveData.js:18–19,143–151`

A simulated HTTP 403 with PostgreSQL permission error `42501` became `refused:unknown`. The counselor's previous students remained available under `ready`, `stale: true`.

The ordinary role-removal response `not_counselor` is correctly handled. I am **unsure** whether the hosted configuration can produce this alternative response during ordinary account removal.

Handle explicit database permission denial separately from connectivity failures when reading protected data.

### S15. Retry safety depends on the wording of a French sentence

`src/lib/errorMessages.js:118–119`  
`src/state/liveData.js:233–236`  
`src/state/useCounselorStore.js:254–258`

`saysNothingChanged` decides how to handle an uncertain write by rendering an error sentence and comparing it with `GENERAL`.

A future wording change or new action-specific sentence can silently change retry behavior.

Represent the certainty of an error explicitly in the error metadata. Keep French translation separate from the retry decision.

### S16. The build guard still has gaps for other token prefixes

`scripts/data-mode.mjs:19–31`  
`docs/foundation.md:197`

The requested `Bearer eyJ…` case is fixed.

I also tested synthetic token-shaped values following a URL path separator and `Bearer%20`. Both passed the guard.

Consider detecting a complete legacy token shape anywhere in a `VITE_` value, while retaining the existing tests that prevent false positives inside publishable keys. I found no actual secret in the reviewed changes or the demo build.

## 3. Questions about intent

### Q1. Should a later individual cancellation that deliberately leaves a slot open override a lost whole-day cancellation?

`src/state/useCounselorStore.js:27–31,169–171,213–219`  
`src/state/useCounselorStore.test.js:637–657`  
`docs/decisions.md:28`

I reproduced a lost whole-day cancellation followed by an individual cancellation with `closeSlot = false`. The automatic whole-day retry removed the newly freed time.

The current test explicitly expects that retry.

Nadim decided that an appointment made in the meantime is included in a repeated whole-day cancellation. **Unsure** whether that decision also covers a later deliberate choice to leave a cancelled appointment's time open.

I recommend treating an explicit reopening as superseding the older cancellation, consistently with `openDay`.

### Q2. What should a student see while automatic acceptance is being verified?

`docs/foundation.md:164–167`  
`src/state/useStudentStore.test.js:327–351`  
`docs/student-screens.md:101`

The foundation document still describes a pending request on a closed day as displayed unchanged. The corrected test requires immediate confirmation before any answer.

The distinction matters when the counselor refused the request moments earlier.

I recommend keeping cancellation available and displaying a temporary verification state until the result is known.

The two previously identified questions about the pre-cutoff summary wording and a request reaching the server after its timeout remain separate. I have not counted either as a new finding.

## 4. What I checked and found fine

### The 16 corrections

Numbers correspond to `docs/reviews/2026-12-26-live-data.md:261–280`.

| # | Verdict | Verification |
|---|---|---|
| 1 | **Partial** | `liveData.js:213–228` protects the original single-store timetable race. B3 and B5 remain. |
| 2 | **Partial** | `liveData.js:18–33,105–115` clears the active snapshot for all four named access failures, including competing network errors. See B1 and S14. |
| 3 | **Partial** | `liveData.js:307–309` rejects new calls after stopping. Both hooks recreate their stores on account changes. Outstanding operations remain problematic under B1–B2. |
| 4 | **Fixed** | `liveData.js:233–236` preserves uncertainty after a lost answer followed by a generic refusal, including the original HTTP 429 case. |
| 5 | **Partial** | `liveData.js:217–228` separates done, changed and unknown. The original settings, timetable and whole-request refusal cases are corrected. B4–B5 and S1 remain. |
| 6 | **Fixed** | `serverClock.js:31–45` calculates drift from absolute instants. Both Beirut daylight-saving transitions passed with fast and slow phones. |
| 7 | **Fixed** | `studentState.js:30–47,66–74` detects disagreement in both directions when 50 minutes are granted. |
| 8 | **Partial** | `studentState.js:105–119` restores the cancellation path at cutoff. B7–B8 show remaining incorrect outcomes. |
| 9 | **Fixed** | `useCounselorStore.js:67–82` reloads days off on ordinary refreshes and week changes. Addition and removal of a closure are covered. |
| 10 | **Fixed for duration** | `messages.js:201–211` includes 25- and 50-minute lengths, automatic acceptance and in-person markers. Closure formatting remains under S10. |
| 11 | **Fixed for students** | `useStudentStore.js:49–53` uses the server date for the holiday window. The January 1970 test passes. The counselor clock remains a documented later addition. |
| 12 | **Fixed for the reported case** | `data-mode.mjs:22–31` rejects the original prefixed legacy token and tested header variants. See S16 for other prefixes. |
| 13 | **Fixed** | `errorMessages.js:108–110` returns the final acting sentence for a lost write and the reading sentence for a lost read. |
| 14 | **Fixed** | `api.js:55–59`, `studentState.js:190–198` and `studentState.test.js:93–104` exclude e-mail from the student representation. |
| 15 | **Fixed** | `rules.js:4–15` has no unused `isSchoolDay` import. `architecture.md:793` documents the `ApiError` contract. |
| 16 | **Partial** | `useCounselorStore.js:225–251` preserves the ID and details during ordinary retries. B6 and S11 remain. |

### Database and booking rules

I found no newly introduced browser-only booking rule.

- **Booking eligibility** — `20261221000000_book_slot.sql:396–519` checks identity, school year, cutoff, horizon, holidays, level, availability, one upcoming booking, topics, text limits and longer appointments under the relevant locks.
- **Cancellation ownership** — the same migration at lines 610–657 checks the caller's booking, the session start and the required late-cancellation reason.
- **Time rules** — `20261220100000_time_rules.sql:42–92,139–154` agrees with the reviewed JavaScript rules for calendar-day cutoffs, same-week restrictions and the horizon.
- **Privacy** — `20261220000000_main_tables.sql:620–666` restricts table access. `20261224000000_student_reads.sql:74–102,154–182` limits student reads to their own bookings and permitted availability.
- **Counselor authorization** — `20261222100000_counselor_actions.sql:36–85` checks the role and rechecks it after locking.
- **Concurrency** — the existing database tests cover two students competing for one slot, duplicate requests, locks crossing the cutoff and competing longer appointments in `supabase/tests/database/41_booking_races.test.sql:365,419,434,575,587`.
- **Whole-day cancellation** — the same-store cancellation/reopening tests in both orders did not reproduce an older automatic retry overwriting a newer explicit reopening. The cross-store exception is B3.
- No new student logging, persistent browser storage of booking data, real credentials or service key was found in the reviewed changes.

### Local verification

| Check | Result |
|---|---|
| JavaScript tests run with repository writes disabled | **766 passed, 0 failed, 1 skipped** |
| Vite configuration assertions using its native loader | **Passed** |
| Demo production build, output in system temp | **Passed** |
| Lint | Passed with four warnings in unchanged files |
| `git diff --check origin/main...HEAD` | Passed |
| Additional action-order probes | 656 combinations using fake responses |
| Cancellation/reopening simulations | 16 combinations covering both orders and lost requests or replies |
| Database tests | Inspected, not executed |
| Real sign-in and Supabase client | Outside this step, not executed |

I did not run the complete unmodified `npm test` command because the default Vite loader writes into the shared checkout and unrelated Git fixture tests create and switch temporary branches. The Vite assertions were rerun separately without that write.

The action-order probes test client scheduling, not real PostgreSQL transactions.

No repository files were edited. No branches were created or switched. No network or GitHub access was used.

**My recommendation is to resolve B1–B8 before merging this foundation step.** The most consequential remaining risks are the release of personal data after access ends, retries that reverse newer decisions, and definitive booking outcomes inferred from stale information.

## What Claude Code did with it (2026-12-28)
Each finding was checked in the code. Every correction has a test, and undoing the correction turns that test red (26 tried). A fourth Claude reviewer then read the corrections: nothing blocking, and nothing stuck in 60,000 random sequences of actions. No screen uses these stores yet, so no student or counselor met any of this.

**Corrected**

| Finding | Now |
|---|---|
| B1 | An action's answer isn't given back once the account is out or the screen gone |
| B4 | An undo, a copy and « Refuser » say which times they change, so crossing actions wait for each other and an older one isn't sent again. A copy also waits for changes of the week it reads (found by Claude's reviewer). A slow « Annuler la journée » is the exception: it is always sent again, so a copy made meanwhile can still take that day's open times |
| B5 | A third tap after an opposite one is answered « une action est déjà en cours », never « done » |
| B6 | A meeting cancelled since is never recorded anew by itself: she is told, and clicks again if she wants it |
| B7, during a load | The cutoff passing during the second read is caught too |
| B8 | A moved hour is noticed for confirmed appointments as well |
| S1, S3, S6, S7, S8, S11, S13, S14, S16 | Corrected as suggested |
| S4, half | A booking always carries the signed-in student's id. The other half is a rule for the screen (`docs/student-screens.md`) |
| B2, half | `createApi` refuses to work without `accessToken`, and both hooks without `account` |

One more test: the guard of the first review's point 1 (a lost « Supprimer » must not erase a newer timetable) had a test that couldn't fail. It can now.

**Left, and why**
- **B3, two tabs or two devices: true.** A lost action sent again can undo one made in another tab in the short time between the check and the second try. Only the server can close this. It joins the small database change already proposed in `docs/foundation.md`, « Sending again ». **For Nadim.**
- **B2, the other half:** a request already waiting for its token when the screen closes still leaves, as the account that tapped it. Step 4 must make the token `null` once the session is over (`docs/foundation.md`, section 2).
- **B7, between two loads:** showing a waiting request as accepted when the hour passes was the first review's point 8, and is what the server does. If she refused it seconds before and the phone is offline, the card is wrong until the next load. Since the review on GitHub (`2026-12-28-live-data-github.md`), `stale` is true from that very moment, until the server confirms. The screen must show that. **For Nadim (Q2).**
- **S2, S10 and her clock:** they need `counselor_days` (`docs/counselor-screens.md`, section 0): settling her requests by a phone's wrong clock could hide « Refuser » too early.
- **S5:** the planning can be out of date for the time another action takes; that action reloads it.
- **S9:** a new French sentence. **For Nadim.**
- **S12:** on the safe side: she is told instead of the action being sent again.
- **S15:** left as it is; the tests cover it.
- **Q1:** « Annuler la journée » is still sent again, as Nadim decided on 2026-12-26.
- **From Claude's security reviewer:** one « session expired » answer ends the store for good, though the session might be renewed. A requirement for step 4 (`docs/foundation.md`, section 2).

## Questions for Nadim
1. **B3:** agree to the small database change (the server refuses an action based on an old version), before the live app opens? Recommended: yes, with its own Codex checkpoint.
2. **S9:** when only the 50 minutes were waiting, « la demande a été acceptée automatiquement » is misleading. [PROPOSAL] « L’heure limite est passée : le rendez-vous est maintenu à sa durée normale. »
3. **Q2:** when the hour passes and the phone is offline, show « Confirmé » with the line « Informations peut-être plus à jour »? Recommended: yes, nothing new to draw.
