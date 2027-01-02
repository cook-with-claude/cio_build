# Codex #3: sign-in, sign-out, loading and error screens (PR #99)

_Run by Claude Code on Nadim's PC on 2027-01-02, on commit `7d8696a`. **GPT-6.3 Astra, High,** never fast mode (read in the session's own log). Codex's answer is copied in full, then what was done with it._

**A first try gave no review:** OpenAI's safety filter stopped it (« flagged for possible cybersecurity risk ») while Codex was writing scripts to test the session code. The prompt was then reworded once, with the same scope: it says that this is our own code, and asks to read and describe rather than write such scripts.

## Checkpoint 3 — Google sign-in

**Verdict: Do not merge yet.** I found four blocking issues involving shared devices, including a way for an earlier sign-in to replace a later student's session.

Reviewed `fix/sign-in-99` at `7d8696a` against `origin/main`, including the installed Supabase 2.121.0 source. I did not consult earlier reviews, change files, create branches or use the network.

### 1. Blocking issues

#### B1. A late Google return can replace the next student's session

`src/state/session.js:119–146`, `src/lib/supabaseClient.js:31–41`  
Library: `node_modules/@supabase/auth-js/src/GoTrueClient.ts:2058–2085,723`

The protection against late renewals does not cover the initial exchange of Google's code.

**Scenario**

1. A returns from Google. The exchange starts, but the answer is slow.
2. B starts and completes a separate sign-in in another tab.
3. B's session is stored and the app opens for B.
4. A's earlier exchange finishes successfully.
5. Supabase saves A's session over B's. The other tabs follow the storage change.

The same problem exists if B has already signed out before A's answer arrives. The earlier exchange can put A's session back on the device.

The library's exchange saves the session without the storage-change check used during renewals. The returning tab's `closed` flag starts as `false`, and `check()` ignores events until `ready` becomes true.

**Suggested fix:** Give each sign-in attempt an identity. Allow the exchange to commit its session only while that attempt is still current, with coordination between tabs. Signing out must invalidate pending exchanges too.

**Regression test:** Delay A's exchange, complete B's sign-in, then release A's answer. Assert that B remains signed in. Repeat after B signs out and assert that storage stays empty.

#### B2. A's old sign-out can erase and revoke B's session

`src/state/session.js:72–76,176–179`  
`src/LiveApp.jsx:73–76,88–89`  
`src/state/session.test.js:290–297`

The visit check uses this tab's state. The actual sign-out uses whoever is in shared storage at that moment.

**Scenario**

1. Tab 1 still shows A.
2. Tab 2 signs in as B, updating `localStorage`.
3. Before Tab 1 receives the storage notification, A's sign-out runs there. A late account-refusal response could trigger it too.
4. The visit check passes because Tab 1 still thinks it belongs to A.
5. `end()` reads B's token, erases B's storage and asks the server to revoke B's session.

The existing test calls `tab.wake()` **before** the old sign-out. That skips the failing order.

**Suggested fix:** Bind sign-out to the expected session identity. Reconcile storage before erasing anything and revoke only the captured session belonging to that visit. Coordinate the check and removal across tabs.

**Regression test:** Repeat the existing test without calling `wake()` until after `end()`. Assert that B's storage remains and no logout request carries B's token.

#### B3. Another tab's renewal can still restore a session after sign-out

`src/lib/supabaseClient.js:31–41,55–60`  
`src/state/session.js:56–65,72–76`  
Library: `GoTrueClient.ts:5108–5118,5146–5156,5322–5324`

The storage adapter's `closed` flag exists separately in each tab. Supabase's own protection also has a gap between its final storage read and its write.

**Scenario**

1. Tab 1 finishes renewing A's key and reads the old session for its final check.
2. Tab 2 signs A out and erases storage.
3. Tab 1 has not received the storage event yet. It completes the write using the result of its earlier check.
4. The session is back in storage.

Supabase's second check uses `_sessionRemovalEpoch`, which belongs to one client and is incremented by the library's `_removeSession()`. The application's `storage.erase()` does not increment it.

The existing sleeping-tab test explicitly wakes the tab before releasing the answer (`session.test.js:299–314`). It covers a different order.

**Suggested fix:** Coordinate session writes and erasure between tabs. Require the session being renewed to remain the current session when the write actually happens.

**Regression test:** Pause a renewal at its final storage write, sign out in another tab, then complete the write before delivering the storage event. Check storage and a newly opened tab.

#### B4. A failed sign-in can silently open another student's account

`src/state/session.js:56–66,125–146`  
Library: `GoTrueClient.ts:693–710`  
`src/LiveApp.jsx:48–50`

A callback's failure reason is ignored whenever another session exists in storage.

**Scenario**

1. Two students start signing in from separate tabs while the device is signed out.
2. A completes sign-in.
3. B returns with a database refusal, an expired code or a failed exchange.
4. `check(back.reason)` finds A's session and enters A's account. B sees the successful signed-in screen for A instead of the refusal.

This also makes the application's refusal screen unreliable when two returns overlap. On a phone, the account name is hidden until the menu is opened (`AccountMenu.jsx:16`).

**Suggested fix:** Distinguish a failed sign-in actually started in this tab from an unsolicited link. A failed attempt must not silently enter an unrelated existing account. Preserve the other session without exposing its contents on the failed-return screen.

**Regression test:** Start two attempts, complete one, refuse the other. Assert that the refused tab never requests or draws the successful account's profile or bookings.

### 2. Should fix

#### S1. A refused renewal can leave the session active

`src/state/session.js:86–108`  
Library: `GoTrueClient.ts:3081–3109,5184–5207`  
`docs/architecture.md:104`

Supabase preserves the existing session when a renewal fails permanently but the access token still has time left. `getSession()` then returns that session with `error: null`.

Consequently, line 98 returns the old token before the application's refusal handling runs.

The existing refusal test (`session.test.js:406–419`) covers an expired token and a database-forced renewal. It misses an automatic renewal shortly before expiry, while the database still accepts the old key.

**Fix:** Handle a confirmed permanent renewal refusal even when Supabase preserves the existing access token. Test with 30 seconds remaining and an otherwise successful database request.

#### S2. An old refused renewal can delete B's pending Google sign-in

`src/lib/supabaseClient.js:38–41`  
`src/state/session.test.js:328–355`  
Library: `GoTrueClient.ts:5195–5207,5341–5343`

A signs out during a renewal. B starts signing in. A's renewal then returns a permanent refusal.

Because there is no current access token, Supabase runs `_removeSession()`, which also removes all pending PKCE verifiers. B's return can no longer complete.

The current late-renewal test returns a **successful** renewal. The failure path performs different cleanup.

**Fix:** Prevent an old session's cleanup from removing a newer sign-in attempt's keys. Repeat this test with `refresh_token_not_found` and `refresh_token_already_used`.

#### S3. A filter's JSON response can sign out a whole class

`src/lib/supabaseClient.js:81–84,115–117`  
`src/lib/supabaseClient.test.js:73–83`

The refusal test accepts any string in `code` or `error_code` on HTTP 400, 401 or 403.

For example, a school filter answering HTTP 403 with a JSON body containing `code: "blocked"` passes that test. Supabase treats the response as a permanent authentication failure and removes an expired session.

The existing tests cover HTML and JSON without a string code. They miss this case.

**Fix:** Recognize confirmed permanent authentication error codes explicitly. Treat unknown intermediary responses as temporary failures. Include JSON filter responses and unknown codes in the tests.

#### S4. An incomplete successful renewal can also destroy the session

`src/lib/supabaseClient.js:72–79,115–122`  
Library: `node_modules/@supabase/auth-js/src/lib/fetch.ts:253–266,327–329`  
`GoTrueClient.ts:5110–5112,5181–5207`

The adapter accepts a successful response whenever `access_token` exists. Supabase additionally requires `refresh_token` and `expires_in`.

A truncated or malformed JSON response containing an access token but missing those fields becomes an `AuthSessionMissingError`. An expired session can consequently be erased. A missing user ID can also leave stored credentials that `storage.read()` cannot recognize.

**Fix:** Validate the complete expected session shape before returning a successful response to Supabase. Treat malformed answers as temporary failures.

#### S5. A renewal that never answers can block the next account

`src/lib/supabaseClient.js:98–109`  
`src/lib/api.js:99–116`  
Library: `GoTrueClient.ts:2874–2875,5055–5058`

Only the Google exchange has a network timeout. A renewal can remain pending indefinitely.

The API's 15-second timeout stops the individual database call from waiting. It does not cancel the underlying authentication request.

If A's renewal hangs during initialization, A signs out, and B signs in elsewhere, B's requests in the original tab can still wait on A's unfinished initialization. Supabase also shares an unfinished renewal promise between callers.

**Fix:** Bound renewal requests, including reading their response bodies. Treat the timeout as transient. Test a never-answering renewal followed by B signing in and successfully loading their profile in the original tab.

#### S6. Two tabs leaving for Google interfere with each other

`src/state/session.js:125–145,149–166`  
`src/lib/supabaseClient.js:52–54`  
Library: `node_modules/@supabase/auth-js/src/lib/helpers.ts:391–414,427–430`

The library stores individual verifiers, but without the optional flow ID in the redirect it retrieves the most recently written shared verifier.

The first tab to return can therefore use the second tab's verifier. The application's `forgetLeaving()` then deletes every pending verifier, including the other tab's.

The browser's Back arrow can cause the same interference.

**Fix:** Keep the pending Google attempt and its verifier specific to the originating tab, or explicitly serialize departures. Preserve the exact redirect address required by the runbook.

Test both return orders, one refusal alongside one success, and Back in one tab while the other is still at Google. The fake exchange server must check that the expected verifier accompanies the code.

#### S7. Abandoned sign-ins leave stale markers

`src/state/session.js:129–135,152–166`  
`src/lib/supabaseClient.js:52–54`

The 15-second give-up timer resets the button but leaves the stored verifier. Back navigation only clears it when `pageshow.persisted` is true and the screen is still busy.

After an abandoned departure, an unrelated link containing a recognized refusal can pass `storage.hasLeft()` and display the corresponding refusal. An unrelated code can trigger an unnecessary exchange and wait.

**Fix:** Expire abandoned attempts and clear the originating attempt on failed departure, timeout and ordinary Back navigation. Test a fresh page after an abandoned departure, including Back without the browser's page cache.

#### S8. Signing back into the same account can reuse an old visit

`src/state/session.js:59–62,82–98`  
`src/LiveApp.jsx:47–50,66`  
`docs/architecture.md:807`

`check()` compares account IDs only.

If a sleeping tab misses a sign-out and the same account signs in again before it wakes, the old visit number remains. The old API, store and pending operations survive the new sign-in.

That disagrees with the documented requirement for a fresh visit even for the same account.

**Fix:** Track a stable session identity that changes on sign-in and survives ordinary token renewal. Test a missed sign-out followed by a new sign-in with the same account ID.

#### S9. Storage failures during sign-out can leave the account visible

`src/lib/supabaseClient.js:31–41,44–60`  
`src/state/session.js:72–76`

`read()` catches storage errors, but key enumeration and removal do not. `end()` calls `signedOut()` only after erasure succeeds.

If the browser starts refusing storage operations, signing out can reject before the screen clears. Concurrent key removal can also make `base.key(i)` return `null`, which `isOurs()` cannot handle.

**Fix:** Immediately hide personal information, handle failed removal explicitly and avoid claiming successful sign-out while stored credentials may remain. Test throwing storage methods and a missing key during enumeration.

#### S10. The random delay after HTTP 429 may not spread actual retries

`src/lib/supabaseClient.js:97,111–113`  
Library: `GoTrueClient.ts:4841–4865,5215–5219,5382`  
`node_modules/@supabase/auth-js/src/lib/constants.ts:4–22`

The adapter chooses a random delay of 30–90 seconds. Supabase retries internally for about 25 seconds, then caches the failure for another 60 seconds. Its automatic timer runs every 30 seconds.

Phones starting together can therefore all make their next real request at approximately 90 seconds, after virtually every random delay has elapsed.

The existing test calls the adapter directly. It does not measure requests actually sent by Supabase over time.

**Fix:** Test several real clients with simulated clocks and different random delays. Apply the spreading delay where it affects actual outgoing requests.

#### S11. Reloading during Google's exchange can reuse a one-time code

`src/LiveApp.jsx:19,37`  
`src/components/session/LoadScreens.jsx:87–117`  
`src/state/session.js:142–145`

« Réessayer » appears after eight seconds, while the exchange allows fifteen. During that interval the code is still in the address bar.

Reloading can submit the same code again after the server has already consumed it. The original answer may be lost, and the new attempt fails. The starting screen also has no sign-out or cancellation action.

**Fix:** Give the exchange its own retry or cancellation behavior. Avoid reloading a pending one-time code. Add a regression test for a delayed, already-consumed exchange followed by Retry.

#### S12. The live-build check does not inspect every published file

`scripts/data-mode.mjs:60–68`  
`vite.config.js:14–18`  
`scripts/data-mode.test.js:185–212`  
Library: `node_modules/vite/dist/node/chunks/node.js:35728–35750`

`generateBundle` examines the generated bundle. Vite copies `public/` separately into the output directory. The in-memory build test uses `write: false`, so it misses those copied files too.

A future accidentally committed public file containing demo data or a secret could escape this check. Currently `public/` contains only the favicon. I found no such exposed file in this branch.

**Fix:** Inspect the final live output, including copied public files. Add a test using a harmless fake marker in a public fixture.

#### S13. The browser's session key is shared between Supabase projects

`src/lib/supabaseClient.js:7,134`  
`src/state/liveSession.js:8–13`  
Library: `node_modules/@supabase/supabase-js/src/SupabaseClient.ts:334–335`

The fixed `cio-session` key overrides Supabase's project-specific default.

A site rebuilt for a different Supabase project on the same origin can load the previous project's credentials and attempt renewal against the new server. The old project's session can also be lost.

**Fix:** Include the project identity in the storage namespace. Test two project configurations sharing the same browser storage.

#### S14. The approved loading screen differs from the implementation

`src/components/session/LoadScreens.jsx:99–119`  
`docs/mockups/connexion.html:242–243`  
`docs/foundation.md:282–290`

The approved loading mockup uses the application header. The implementation immediately displays the courtyard panel and logo, delaying only the spinner text.

Consequently, even a quick signed-in load can flash the signed-out design.

**Fix:** Match the approved loading layout and verify the complete screen before and after the 300 ms threshold.

#### S15. A legitimate first tap on Google can be ignored

`src/components/session/GoogleButton.jsx:4–16`

Every newly mounted Google button ignores its first 500 milliseconds of clicks. This includes an ordinary first visit and a retry following a refusal.

**Fix:** Apply the protection specifically after sign-out. Test an immediate first tap on a normal sign-in screen and a double tap during sign-out.

#### S16. Important browser behavior is absent from the test environment

`src/state/session.test.js:15–33,69–91`

The test environment removes `BroadcastChannel`, keeps the document hidden, suppresses console warnings and manually invokes wake notifications.

That leaves automatic renewals, real cross-tab notification order, broadcast contents and console privacy insufficiently covered.

**Fix:** Add tests with a visible document, controlled automatic refresh timers, two independent tab environments and a recording broadcast channel. Assert explicitly that warnings, errors and broadcast payloads contain no extra personal data or Google credentials.

### 3. Questions about intent

1. **What is the approved application title?**  
   `docs/v1-scope.md:107` says « RDV au CIO ». `docs/brand.md:27` says « Rendez-vous d’orientation » for now. `src/components/AppHeader.jsx:29–30,41` follows the latter. Unsure which decision takes precedence.

2. **Should every open tab automatically enter a newly signed-in account?**  
   `src/state/session.js:56–65` does so, including previously signed-out tabs. `docs/architecture.md:101` describes storage as authoritative. On a shared computer, this means an unattended tab can display the next student's information. I recommend explicitly deciding whether an account change should instead require confirmation in the other tabs.

3. **Is broadcasting the complete session intended?**  
   `GoTrueClient.ts:5257–5259` broadcasts the session, including both credentials. `docs/architecture.md:102` acknowledges the name and address inside the access token. The adapter removes the separate personal fields, but those encoded details still travel with the token. Unsure whether the school accepts this additional copy between tabs, given that the application only needs a signal to reread storage.

### 4. What I checked and found fine

Within the limitations below:

- **Google sign-in:** PKCE is explicitly configured, the account chooser is requested, and the redirect has the final `/` (`supabaseClient.js:126–138`, `session.js:156–164`).
- **Ordinary sign-out:** Storage is erased before waiting for the server. The request uses local scope and the captured token. The installed library confirms the behavior of `admin.signOut()` (`GoTrueAdminApi.ts:140–155`). The known server-side limitation with an expired key is documented.
- **Request identity:** The explicit `Authorization` header is preserved by Supabase 2.121.0 (`supabase-js/src/lib/fetch.ts:92–104`). The application rejects a different account's returned session and limits the database token retry to one.
- **Ordinary network failures:** HTTP 429, HTML filter pages and temporary server failures are treated as retryable during renewal in the covered cases.
- **Returned error text:** The application uses fixed French messages and an allowlist. It does not display arbitrary `error_description` text.
- **Stored personal information:** Successful normal exchanges and renewals remove the separate Google credentials, name, email and photo before Supabase processes the response. The unavoidable access-token contents remain as documented.
- **Roles and CPF access:** `20261222000000_sign_in.sql:83–116,486–525` enforces school-account and role checks on the server. Profile and timetable reads are ownership-filtered (`20261220000000_main_tables.sql:643–649`).
- **Booking rules:** No booking or migration logic changed in this branch. I checked the existing server-side cutoff, same-week, calendar, horizon, level, locking, retry, topic and longer-appointment checks in `20261220100000_time_rules.sql:42–93,139–154` and `20261221000000_book_slot.sql:365–518`. I found no newly introduced browser-only booking rule.
- **Demo separation:** The build configuration selects separate entry points, excludes the preview HTML from live builds and continues refusing both demo and live builds on Netlify.

#### Test evidence

| Check | Result |
|---|---:|
| Focused sign-in, API and boundary tests | 62 passed |
| Full `npm test` | 852 passed, 1 failed, 1 skipped |
| `git diff --check origin/main...HEAD` | Passed |
| Working tree after review | Clean |

The failed test file was `scripts/data-mode.test.js`. The installed Rolldown native dependency is for Linux ARM64. This computer requires Windows ARM64. The test file failed during import, before its assertions ran.

I therefore could not verify the actual production bundles. I also did not perform a real Google sign-in, contact Supabase or run database integration tests. The concurrency findings above are based on the application and library source, with proposed regression tests for the owners to confirm.

**Recommendation:** Resolve B1–B4 before closing checkpoint 3. The central issue is that a tab's current visit, the account in shared storage and an unfinished authentication request can belong to three different moments. All three must agree before credentials are saved, erased or used to open a student's screen.

---

# What Claude Code did with it (2027-01-02)
Each finding was checked in our code and in the library's source (2.121.0).

**Blocking: all four are real, and corrected.** They needed two tabs and an unlucky moment, which is what a shared computer gives. One cause: whose session to write or erase was decided from what the tab remembered. Now from what the storage holds at that moment (`src/lib/supabaseClient.js`, `sessionStorageOn`).
- **B1, a late return from Google:** kept only if its page is the last one back, and nobody has signed in or out since. Otherwise « La connexion n'a pas abouti ».
- **B2, an old « Se déconnecter »:** compares the visit in the storage with its own before erasing.
- **B3, a renewal after a sign-out:** only replaces the session it renewed.
- **B4, a failed sign-in opening another account:** that tab says it failed, and stays out, whether the other student signed in before or after.

**Should fix**
- **S2, S4, S6, S7, S8, S9, S11: corrected.** Codes of a departure in the tab's own storage; whole sessions only; a new visit at each sign-in, the same account included; the screen is cleared even if the browser refuses to erase; the address cleaned before the exchange.
- **S3: corrected.** Only the codes that end a renewal key for good count. Any other is a lost network.
- **S5: corrected.** A renewal is given up after 15 seconds, like the exchange. The library tries again within 30 seconds, so up to about 45 in all.
- **S12: corrected.** `public/` is checked too, old-style keys included.
- **S15: corrected.** The button ignores a tap only when its screen has just replaced another one.
- **S16: partly.** The tests now play the tabs in the order that failed, without the other tab's signal. Not added: the library's own timers, and the channel between tabs.
- **S1: left, now written in `docs/architecture.md` 4.1.** The old key is used until it ends, two minutes at most. The database accepts it until then whatever the app does.
- **S10: left.** True that the random wait rarely changes the moment of the next try. But each phone counts from the moment it opened the app, so they aren't together in the first place, and « Réessayer » tries at once. To look at again with M5's « whole class at once » test.
- **S13: left.** Each project has its own address; only a developer's `localhost` could see two, and would just have to sign in again.
- **S14: not so.** In the approved mockup, this screen is in the large panel: its script puts it there and hides the header (`show()`, `.gate .head`).

**Questions**
1. The name is provisional until the CPF validates it (`docs/STATUS.md`).
2. Signed-out tabs follow a sign-in made in another tab, as built. Changed only for a tab whose own sign-in failed (B4).
3. The library sends the session to the other tabs of the same site, in memory only, and has no setting against it. They can already read it in the storage.

## Claude's reviewer agents on these corrections (2027-01-02)
`code-reviewer` and `security-privacy-auditor`, both High. Nothing blocking. Corrected, each with a test:
- **A refused renewal could still erase the next student's session,** if that one's key had ended too: the library erases whatever is there. It now only erases the session that was refused.
- **The Back arrow could show a page that had failed,** signed out, while the student had signed in from it since.
- **A refusal in one tab cancelled the sign-in of another** still on its way.
- **Two files of the same name in `public/`:** only one was checked.
- **Storage blocked during the return:** the app stayed on the loading screen.
- **A test that passed without its correction** (the renewal that never answers).

Left: the browser refuses to erase and there is no network, so the session stays on the device without a message (very rare); a written link opened in a tab that has just left for Google can show « pas encore ouverte », and signs nobody in or out.

**Results:** app tests 890 pass, 0 fail, 4 skipped. Lint 0 errors, demo and live builds OK. 13 protections removed in turn: a test turned red each time.

---

# Codex, second and last review: the corrections (2027-01-02)

_Run by Claude Code on Nadim's PC, on commit `92de115`. **GPT-6.3 Astra, High,** never fast mode (read in the session's own log). Copied in full, then what was done with it._

## Checkpoint 3 — Second review of the corrections

**Verdict: Do not merge yet.** I found five blocking issues. The corrections cover several of the original scenarios, but the claim that all four original blockers are resolved is premature.

I reviewed `22cc7fc` and `0ae77e6` on `fix/sign-in-99`, including the installed Supabase 2.121.0 source. The subsequent merge at `92de115` changes no relevant application code.

The concurrency findings below come from reading the application and library source. I have included regression tests for the owners to confirm them.

### 1. Blocking issues

#### B1. Storage comparisons and writes are still separate operations

`src/lib/supabaseClient.js:47–50,59–68,81–85,127–134`  
`src/state/session.js:73–80`  
`docs/architecture.md:104`

This leaves part of the original B1, B2 and B3 unresolved.

The adapter checks storage immediately before writing or removing a session. Another tab can still change storage between those operations. There is no common lock covering them.

**Scenario**

1. Tab 1 finishes renewing A's session.
2. `keepSession()` reads A's current renewal key at line 60 and accepts it at line 62.
3. Tab 2 signs A out and removes the session.
4. Tab 1 writes A's renewed session at line 63.
5. A newly opened page finds A signed in again.

The same problem exists between checking `ARRIVING` and saving a Google return, and between checking a visit in `end()` and erasing storage.

The architecture acknowledges this as a limitation of a few milliseconds. Its consequences still include restoring a signed-out student's session.

**Suggested fix:** Coordinate the final comparison and modification across tabs, using a shared browser lock or transactional storage. Include sign-out, renewal, refusal and Google exchange in the same coordination mechanism.

**Regression test:** Move the interruption in `session.test.js:435–461` one storage read later, so sign-out occurs after the adapter reads the session it intends to replace. Repeat for a sign-in and an erasure.

#### B2. The Back arrow can still open another student's account after a failed sign-in

`src/state/session.js:142–150,157–164`  
`src/state/session.test.js:463–480,563–570`  
`docs/architecture.md:104`

The correction resets `staysOut` on **every** restored page, without establishing that the failed tab subsequently completed a successful sign-in.

**Scenario**

1. A signs in in one tab.
2. B's sign-in in another tab is refused. That tab correctly shows the refusal.
3. B chooses to try again, reaches Google, then presses Back without signing in.
4. The browser restores the failed page from its page cache.
5. Line 147 clears `staysOut`. Line 150 calls `check()`, which opens A's account.

This requires no simultaneous writes.

The new Back test covers a successful subsequent sign-in only. The failed-sign-in test exercises storage and visibility notifications, leaving out restored pages.

**Suggested fix:** Retain the failed tab's restriction until there is evidence that a subsequent sign-in belonging to that tab succeeded. Record the successful visit associated with its attempt.

**Regression test:** Repeat the new Back test with A already in shared storage and B cancelling the second attempt. Assert that B's tab never requests A's profile or displays A's account.

#### B3. Retry during a slow Google exchange can open the existing account

`src/state/session.js:125–140,152–164`  
`src/LiveApp.jsx:19,37`  
`src/components/session/LoadScreens.jsx:8–9,113–117`  
`src/state/session.test.js:509–516`

Cleaning the address immediately prevents sending the same code twice. It also removes the information the next page uses to recognize an unfinished return.

**Scenario**

1. B leaves for Google while the device is signed out.
2. A completes a separate sign-in in another tab.
3. B returns. B's exchange is slow, and the address is cleaned.
4. After eight seconds, B sees « Réessayer » and taps it.
5. The replacement page finds no return in its address, forgets the departure and opens A's stored session.

The exchange allows 15 seconds. The Retry button appears before that deadline.

The regression test uses empty shared storage, so it cannot detect this outcome.

**Suggested fix:** Keep a tab-specific indication of an unfinished exchange until success, failure or explicit cancellation. A reload during that exchange must lead to a safe retry screen.

**Regression test:** Repeat lines 509–516 with another student's valid session already in shared storage. Assert that the replacement page never enters that account.

#### B4. A refused renewal can still sign out the next student through the application's own cleanup

`src/state/session.js:86–113`  
`src/lib/supabaseClient.js:81–87`  
`node_modules/@supabase/auth-js/src/GoTrueClient.ts:5050–5058,5181–5223`  
`src/state/session.test.js:549–561`

The new protection checks the renewal key when **Supabase** removes a session. The application's separate `end('expired')` path has no equivalent check.

Supabase shares a renewal already in progress between callers. At lines 5055–5058, it returns the existing promise without comparing the caller's renewal key with the one being renewed.

**Scenario**

1. An already initialized client starts renewing A's session.
2. Another tab replaces A with B. The original tab learns of B's visit.
3. B needs a renewal while A's request is pending, for example following a database token refusal.
4. B's request joins A's unfinished renewal.
5. A's renewal receives a permanent refusal.
6. The storage adapter correctly preserves B's session.
7. B's waiting request receives A's refusal. If B's stored token has remained unchanged, the checks at lines 104–109 pass through to `end('expired')`, which erases B's session and requests its revocation.

The new test checks the contents of storage after A's refusal. It never makes a request for B while A's renewal is pending.

**Suggested fix:** Require evidence that the permanent refusal belongs to the current session's renewal key before ending that visit. A result belonging to an older renewal should cause a fresh check for B.

**Regression test:** Start A's renewal after initialization, change to B, make B request a forced renewal before releasing A's refusal, then verify B remains signed in and B's logout endpoint was never called.

#### B5. Failed storage erasure can leave a usable account behind a sign-in screen

`src/state/session.js:73–80,144–150`  
`src/lib/supabaseClient.js:126–135`  
`src/state/session.test.js:530–540`  
`docs/reviews/2027-01-02-sign-in-screens.md:383`

The review record acknowledges this when storage removal fails and the network is unavailable. The problem also exists **with a successful server logout**.

Supabase's own source confirms that an existing access token cannot be revoked by signing out (`GoTrueClient.ts:4033–4036`). The database role check uses the authenticated user ID and profile (`20261222000000_sign_in.sql:502–525`).

**Scenario**

1. A signs out while the access token still has 40 minutes of validity.
2. Local removal throws.
3. The application displays the ordinary sign-in screen without a warning.
4. The server accepts the logout.
5. A reload creates a fresh session controller, or Back clears `staysOut`.
6. The stored access token can still authorize requests until it expires.

The current test verifies only the original page and an ordinary wake notification.

**Suggested fix:** Show an explicit warning when the application cannot confirm local erasure, offer another removal attempt and explain that the device must not be handed over yet. Keep the failed-erasure restriction across restored pages.

**Regression test:** Make removal fail while reads continue working, let server logout succeed, then reopen the page with the same storage and an unexpired token.

### 2. Should fix

#### S1. An old API can use a new visit of the same account

`src/state/session.js:86–108`  
`src/state/session.test.js:518–528`

`accessToken()` compares the account ID returned by Supabase and the visit number remembered by this page. It never compares the current stored visit with `shown` before returning a token.

If A signs out and signs in again elsewhere, an old request can obtain A's new token before the original tab receives its storage notification.

The test calls `wake()` first, eliminating this ordering.

**Fix and test:** Compare the stored visit before and after asynchronous token acquisition. Repeat the test by calling the old API before `wake()`. Assert that no database request is sent.

#### S2. Storage access can still leave the application on loading

`src/lib/supabaseClient.js:98`  
`src/state/session.js:123–137`  
`src/state/useSession.js:5`  
`src/state/session.test.js:606–615`

`hasLeft()` reads `tab.length` and calls `tab.key()` without error handling. If the browser begins refusing those operations during a return, `start()` rejects before setting `ready`.

The React hook discards the promise. The screen remains in `starting`.

The new test makes `removeItem()` throw. It does not exercise enumeration.

**Fix and test:** Handle enumeration failure explicitly and ensure initialization failures reach a safe error screen. Test throwing `length`, `key()` and `getItem()` independently.

#### S3. Abandoned departures still leave verification codes

`src/state/session.js:170–184`  
`src/lib/supabaseClient.js:77–82,97–105`  
`src/state/session.test.js:139–144,572–578`

The 15-second departure timer resets the button without removing the verifier. An error occurring after verifier storage has the same problem.

There is also a new retention issue. The adapter ignores every removal of a key ending in `-code-verifier`, including Supabase's eviction of old attempts.

Library references:

- `auth-js/src/lib/helpers.ts:373–394`
- `auth-js/src/lib/constants.ts:56`

Supabase ordinarily limits the index to five pending attempts. The adapter prevents actual deletion of evicted verifier entries.

Repeated failed departures can leave additional entries for the lifetime of the tab, until application cleanup occurs.

**Fix and test:** Clean up the originating attempt on timeout and failed departure. Preserve newer attempts during cleanup. Test storage immediately after timeout without simulating Back, and repeat abandoned attempts beyond the library's limit.

#### S4. The documented 90-second maximum is incorrect

`docs/architecture.md:106`  
`docs/reviews/2027-01-02-sign-in-screens.md:364`  
`auth-js/src/GoTrueClient.ts:5644–5656`  
`auth-js/src/lib/constants.ts:4–13`

The ordinary session-read path uses a 90-second margin. The automatic renewal timer uses:

```js
Math.floor(remainingMilliseconds / 30000) <= 3
```

That permits renewal with almost **120 seconds** remaining.

A permanent refusal at 110 seconds can therefore leave the existing access token usable for 110 seconds.

The decision to keep a still-valid token is documented. Its stated time limit needs correcting.

**Regression test:** Use a visible document with 110 seconds remaining, trigger an automatic renewal refusal and observe both the stored session and subsequent request behavior.

#### S5. The renewal timeout is per attempt, and the library can retry more than once

`src/lib/supabaseClient.js:188–207`  
`auth-js/src/GoTrueClient.ts:4841–4866`  
`docs/reviews/2027-01-02-sign-in-screens.md:360`

The 15-second abort covers each individual token request, including reading its body.

Two completely unanswered attempts take approximately 30 seconds. However, Supabase retries transient failures using exponential delays while another attempt can start within its 30-second window.

Several quick failures followed by a hanging request can therefore take longer than 30 seconds overall.

The application's database request timeout remains 15 seconds (`src/lib/api.js:99–116`). A user can receive a loading error while authentication continues in the background.

**Fix and test:** Document the actual timing. Add tests for a stalled response body, several short failures followed by a stalled request, and the number of attempts made. The present test at `session.test.js:617–637` verifies eventual recovery only.

#### S6. Successful response validation still accepts malformed values

`src/lib/supabaseClient.js:147–154,170–172`  
`src/lib/supabaseClient.test.js:102–114`

The new validation checks that values are truthy. It does not check their types or ranges.

For example, a string `expires_in` causes string concatenation at line 152, producing an incorrect expiry. A negative duration also passes validation.

**Fix and test:** Require nonempty string credentials and user ID, and a finite positive numeric duration. Test wrong types and negative values alongside the existing missing-field tests.

#### S7. The old session format can remain stored and renewed while the screen says nobody is signed in

`src/lib/supabaseClient.js:59–65,91–95`  
`auth-js/src/GoTrueClient.ts:4880–4889,4960–4987`

The previous version stored sessions under the same `cio-session` key without a `visit` field.

The corrected application ignores those sessions. Supabase still recognizes them and can renew them. The adapter copies `before.visit`, which remains missing.

**Fix and test:** Explicitly discard or migrate sessions from the previous format before creating the client. Test a valid previous-format session, including renewal.

This currently concerns development and existing test installations. Production has not launched.

#### S8. A failed tab can continue renewing a hidden session

`src/state/session.js:137–164`  
`src/lib/supabaseClient.js:225–236`  
`auth-js/src/GoTrueClient.ts:5705–5745`

`staysOut` prevents the application from opening another account. It does not stop the underlying client's automatic renewal or visibility recovery.

Consequently, a visible tab displaying a failed sign-in can continue renewing the session of another account in shared storage. The same applies after failed local erasure.

**Fix and test:** Suspend automatic session activity while the tab is deliberately excluded from the stored visit. Test a failed return with an existing session near expiry and a visible document.

#### S9. The live-build check still cannot recognize demo data copied through `public/`

`scripts/data-mode.mjs:63–81`  
`vite.config.js:17–20`  
`scripts/data-mode.test.js:152–161,201–226`  
`docs/foundation.md:208`

The new traversal finds nested files and checks their contents for key patterns.

However, detection of demo code relies on `file.modules`. Files returned by `filesIn()` contain only `source`. A copied demo JSON or HTML file containing fake student data passes that part of the check.

The actual `public/` directory currently contains only `favicon.svg`. I found no such exposed file.

**Fix and test:** Check copied files for the project's known demo markers, or restrict `public/` to an approved set of assets. Include a harmless demo-data fixture.

Also test that the Vite plugin actually invokes this check. The current fixture test calls the helper directly and would still pass if the invocation at `vite.config.js:20` were removed.

#### S10. Several regression tests still miss the correction they claim to establish

| Test | Missing verification |
|---|---|
| `session.test.js:139–144` | The verifier has actually disappeared after timeout. |
| `session.test.js:189–207` | Both storage areas are empty of departure codes after success and refusal. |
| `session.test.js:435–461` | Sign-out after the adapter's own final comparison. |
| `session.test.js:509–516` | Reload during exchange with an existing account. |
| `session.test.js:518–528` | Old API used before notification of a new visit. |
| `session.test.js:530–540` | Reload and Back after failed erasure. |
| `session.test.js:549–561` | B actually requesting a renewal while A's refusal is pending. |
| `session.test.js:563–570` | Back after cancelling the second sign-in. |
| `session.test.js:606–615` | Storage enumeration failing before initialization. |

The broader limitation remains at `session.test.js:26–33`: broadcast channels are removed, console warnings are suppressed, and the document is always hidden. Automatic renewal behavior and actual cross-tab broadcasts remain unverified.

I also found no component-level test for the revised 500 ms button behavior in `GoogleButton.jsx:11–17`.

### 3. Questions about intent

1. **Should the last returning page win even when its exchange fails?**  
   `src/lib/supabaseClient.js:108–123`, `src/state/session.js:129–132`  
   If A's successful exchange is pending and B returns with a code whose exchange eventually fails, B's arrival replaces A's marker immediately. Both sign-ins can fail. The documentation specifies last arrival, so I am unsure whether this outcome is deliberate.

2. **Should a failed tab ever enter another account simply because the page was reloaded?**  
   `docs/architecture.md:104`, `src/state/session.js:152–155`  
   The architecture explicitly permits this after reload. On a shared device, a student may reasonably reload a refusal screen to try again. I recommend requiring a new account selection in that situation.

3. **Is the remaining cross-project storage risk accepted for development?**  
   `src/lib/supabaseClient.js:7,233`, `docs/reviews/2027-01-02-sign-in-screens.md:366`  
   Separate production and development origins address the ordinary deployment case. On a shared localhost origin, switching projects can still send the previous project's renewal credential to the newly configured project. The consequence goes beyond having to sign in again.

### 4. What I checked and found fine

Within the limits of this offline review:

- **Ordinary late Google exchange:** The arrival marker prevents an earlier exchange from replacing a later completed sign-in in the tested sequential order. Supabase does save a successful exchange twice (`GoTrueClient.ts:723,2083`). The adapter handles that ordinary double save.
- **Refused renewal cleanup:** The adapter protects a different stored renewal key from Supabase's direct removal (`supabaseClient.js:81–87`). B4 above concerns the separate application cleanup path.
- **Two departures:** The fixed verifier, individual verifier slots and flow index all end in `-code-verifier` in this library version. They are routed to the tab's own storage (`helpers.ts:346–349,380–394`).
- **Ordinary sign-out:** The device is cleared before waiting for the server. Local scope and the captured credential are passed correctly (`session.js:73–80`, `GoTrueAdminApi.ts:140–155`).
- **Request identity:** Supabase preserves the explicitly supplied authorization header (`supabase-js/src/lib/fetch.ts:92–104`). The database retry remains limited to one (`api.js:85–97`).
- **Temporary failures:** Unknown renewal error codes, ordinary filter responses, HTTP 429 and incomplete responses missing required fields are treated as transient in the covered cases.
- **Personal data:** Normal successful exchanges and renewals remove Google's separate credentials, name, address and photo before handing the answer to Supabase. The access token itself still carries the documented information.
- **Loading design:** Claude's explanation of the approved mockup is correct. Its `show()` function adds the gate layout and hides the header (`docs/mockups/connexion.html:145,242–243,262–265`).
- **Build separation:** The configuration continues refusing live builds on Netlify and excludes the preview HTML from live entry points. Nested public files use their relative paths.
- **Server rules:** Neither correction changes booking or database logic. I checked the relevant existing role, cutoff, calendar, locking, retry and booking enforcement in `20261222000000_sign_in.sql:83–116,486–525`, `20261220100000_time_rules.sql:42–93` and `20261221000000_book_slot.sql:365–519`. I found no newly introduced browser-only booking rule.

#### Test evidence

| Check | Result |
|---|---:|
| Focused session, client, return, account and API tests | 76 passed |
| Full `npm test` | 872 passed, 1 failed, 1 skipped |
| Diff whitespace check on application code and scripts | Passed |
| Working tree | Clean |

The failed file was `scripts/data-mode.test.js`. The installed Rolldown binding is Linux ARM64. This computer requires Windows ARM64. The file fails during import, before its assertions execute. I could not independently confirm the reported build results.

The full diff whitespace check also reports trailing spaces in the copied review Markdown. These are Markdown line breaks and have no application impact.

I did not change files, install dependencies, create branches, contact GitHub, access the network, perform a real sign-in or write additional test scripts.

**Recommendation:** Keep checkpoint 3 open until B1–B5 have been resolved and their regression tests added. Prioritize the Back and Retry cases because they can open another student's account through ordinary navigation without requiring precisely timed concurrent writes.

---

## What Claude Code did with it (2027-01-02)
**Blocking**
- **B2 and B3, the Back arrow and « Réessayer »: real, corrected.** They needed no unlucky moment, and B2 came from the correction of the same morning. The tab now remembers that its own sign-in failed or was cut short, a reload included, until one succeeds.
- **B4, the refusal of the last student's renewal: real, corrected.** The app ends a session only if the refused key is its own, and otherwise asks again once.
- **B5, a browser that refuses to erase: corrected.** The number of the ended visit is kept apart, and a session with that number is never opened, in any tab. No warning on screen: it would need a browser that refuses both to erase and to write.
- **B1, two tabs writing at the same instant: its consequence is corrected, not the instant itself.** What a late tab writes back after a sign-out is never opened (same number), and the sign-out has ended it on the server, unless there was no network. The same when the next student's sign-in replaces it. What is left: a sign-in of that very instant can be lost, and is made again. A lock between tabs wouldn't be a full guarantee either, and signing out would have to wait for it.

**Should fix**
- **S1, S2, S6: corrected.** **S3: corrected** at the next sign-in from that tab: removing the codes after 15 seconds would break a slow departure. **S4, S5: documents corrected.**
- **S7: nothing to migrate,** nobody has ever signed in with the older format; it is no longer read.
- **S8: left.** That tab only renews the session where it is, as the other student's own tab does; it shows nothing of it.
- **S9: left.** `public/` holds one icon, and any file added there is seen in a pull request.
- **S10: tests added** for each corrected point. Left: the channel between tabs, tried in a real browser when this step was built.

**Questions**
1. The last one back wins, even if it then fails: the other one signs in again. Left.
2. A reload after a failure no longer enters another account.
3. Only a developer's `localhost` can see two projects. Left.

## Claude's reviewer agents on these last corrections (2027-01-02)
`code-reviewer` and `security-privacy-auditor`, both High, since there is no third Codex review. Nothing blocking. Corrected, each with a test:
- **Back, then Forward to Google, still opened another student's account.** The tab now remembers from the moment it leaves, in one place, instead of from a failure, in two.
- **A late renewal could come back over the next student's sign-in** at the same instant: a replaced visit counts as ended too.
- **What is written back of an ended visit** is taken away by the next page; a browser that refuses to erase has the keys overwritten instead, and can sign in again.

**For Nadim:** a tab that stays out shows the sign-in screen, even if someone is still signed in on that device. A line could say so, with « Se déconnecter ». [PROPOSAL], not built: it changes a screen.

**Checked again by `code-reviewer`, then tried by `qa-tester`** (Medium) in Chromium, with a fake Google and a fake server: two tabs, Back, Forward, reload, « Réessayer », offline, refused renewals. No tab ever showed another student's account. Corrected since:
- a browser that refuses to erase could no longer sign in at all (the library saves a new session twice);
- a stray quick tap on an error screen left for Google: the button now waits half a second there too.

Left: if two tabs come back from Google together, one says « n'a pas abouti », and signs in at the next try. The same after Back, then Forward.

**Final results:** app tests 903 pass, 0 fail, 4 skipped. Lint 0 errors, demo and live builds OK.
