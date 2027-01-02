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
- **S5: corrected.** A renewal is given up after 15 seconds, like the exchange. The library tries once more, so about 30 in all.
- **S12: corrected.** `public/` is checked too, old-style keys included.
- **S15: corrected.** The button ignores a tap only when its screen has just replaced another one.
- **S16: partly.** The tests now play the tabs in the order that failed, without the other tab's signal. Not added: the library's own timers, and the channel between tabs.
- **S1: left, now written in `docs/architecture.md` 4.1.** The old key is used until it ends, 90 seconds at most. The database accepts it until then whatever the app does.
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
