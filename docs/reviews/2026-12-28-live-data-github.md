# Codex on GitHub (trial): PR #73

_Asked by Khaled's Claude Code on 2026-12-28 with the full prompt of `docs/codex-review.md`, on commit `fb13e50`. GitHub doesn't say which model answered. It comes on top of the review by hand (`2026-12-28-live-data-second.md`) and replaces nothing. The answer, word for word:_

`src/state/useStudentStore.js:123`

**P1. Verify the cutoff result before showing a request as confirmed**

Blocking: if the counselor refuses a request just before its cutoff, the student's previously loaded pending request is nevertheless promoted to `confirmed` on the next clock tick, before the cutoff refresh answers. I reproduced the store publishing `confirmed` followed by `refused`; if the refresh loses its connection, the false confirmation remains displayed with stale data. Moving the cutoff later just before the old hour produces the same false acceptance. Starting `live.reload()` does not make the local promotion authoritative. Keep the request in a checking state until a successful post-cutoff read establishes its effective status, and test a refusal immediately before the cutoff with a delayed or failed refresh.

`src/state/useStudentStore.js:76`

**P2. Detect cutoff crossings for confirmed appointments too**

Should fix: `crossed()` only detects changes made by `settleBookings`, so a confirmed appointment without a pending longer-time request never triggers the protective reread. Concretely, load settings and slots at Monday 13:34:59, delay the bookings response, and let the counselor move the cutoff from 13:35 to 15:00 before the old deadline. If bookings arrive at 13:35:01, `readsDisagree` checks the earlier slots timestamp and `crossed()` returns false. I reproduced one bookings read followed by a state requiring a late-cancellation reason while the server still permits free cancellation. Compare the cutoff/lock state across the load for every active appointment, not only bookings whose status settles, and reread before publishing when it changes.

## What Claude Code did with it (2026-12-28)
Both are real, and were reproduced with a failing test before being corrected.
- **P1, a request shown as accepted before the server says so:** the same as B7 of the review by hand. The clock still moves the request at the hour (the first review's point 8: otherwise the card has no cancel button). It is now marked `stale` at once, until the server confirms, so the screen can say « Informations peut-être plus à jour ». Whether to show « Confirmé » at all in those seconds is Nadim's choice (question 4 of the pull request).
- **P2, the hour passing for a confirmed appointment:** new. The review by hand had found the case next to it (B8). Corrected during a load, and between two loads, which Codex didn't mention.

## GitHub and by hand, on this pull request
| | By hand (GPT-6.3 Astra, extra high) | On GitHub (model unknown) |
|---|---|---|
| Version read | `64c5e2d`, before the corrections | `fb13e50`, after them |
| Findings | 8 blocking, 16 to correct, 2 questions | 2, both real |
| Found by it alone | most of them | 1 |
| Format asked (questions, what was checked) | followed | not followed: findings only |

**Not a fair race:** GitHub read the corrected version, so it had less left to find. It didn't mention the open point about two tabs (B3), which the pull request's description gives. One case, not a conclusion.
