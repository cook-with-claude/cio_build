# Definition of done

A feature is **done** only when every item that applies is checked **with evidence**: command output, a screenshot, a test name, or a reviewer's report. "It should work" is not evidence. If an item can't be checked, say so plainly; don't tick it.

Why this exists: the person writing the code (Claude) is also the one testing it, and Nadim can't read code. Without evidence and a second pair of eyes, a confident "done" is worth little.

## 1. Behaviour
- [ ] Does what `docs/v1-scope.md` says, and nothing it doesn't.
- [ ] Every rule in `docs/rules.md` that touches it is respected. Times in Asia/Beirut.
- [ ] French interface text: polite, « vous » to the counselor, consistent with the existing wording.

## 2. The server is the referee (rule 9)
- [ ] Each booking rule involved is enforced by the database/server, not only hidden in the screen.
- [ ] Tested by sending the forbidden request directly (as a modified browser would): past the cutoff, same day, holiday, second booking, wrong level, topic not in the list, a text one character over its limit, another student's booking, a non-CPF account, a student calling a counselor action.

## 3. States a real user will see
- [ ] Loading: nothing jumps, nothing can be tapped twice while waiting.
- [ ] Empty, error (network down, server refuses), and slow network (throttled).
- [ ] Session expired or signed out mid-action: clear message, no lost or duplicated booking.

## 4. Misuse (how real students use phones)
- [ ] Double and triple taps on every button that changes data → exactly one result.
- [ ] Tapping before the page has loaded; reloading in the middle of an action; back button; two tabs open.
- [ ] Two students booking the same slot at the same moment → one gets it, the other a kind message.
- [ ] Around the cutoff (one minute before, at, and one minute after, with the default hour and with another she can choose) and at midnight Beirut time.

## 5. Privacy and security
- [ ] Student A can't read or change anything of student B's (tested, not assumed).
- [ ] Only the minimum data in `docs/rules.md` rule 2 is stored. Nothing about a student in logs, URLs or error messages.
- [ ] No secret in the code or in the built site. The service key never reaches the browser.
- [ ] `npm audit --omit=dev`: no high or critical issue (or explained).
- [ ] `security-privacy-auditor` ran on anything touching data, sign-in, e-mails or the database: no blocking finding left.
- [ ] Database changes: CI's `npm run db:advisors` step is green (Supabase's security and performance checks, red on any warning). After a migration reaches `cio-dev` or production, Claude also runs the Advisors there (Supabase plugin, `get_advisors`) and reports what they say.

## 6. Look and feel (rule 8)
- [ ] Matches `demo-final` on phone (375 and 390 px) and laptop (1280 px), light and dark.
- [ ] Touch targets ≥ 44 px, inputs ≥ 16 px, contrast ≥ 4.5:1, reduced motion respected, iPhone safe areas.
- [ ] `qa-tester` ran on every changed screen: no blocking finding left.

## 7. Code
- [ ] `npm test`, `npm run lint`, `npm run build` pass locally, and CI is green.
- [ ] New logic has tests next to it (`*.test.js`), including the edge cases above.
- [ ] `code-reviewer` ran on the diff: no blocking finding left.
- [ ] No new library or service without Nadim's recorded OK.
- [ ] If it's a Codex checkpoint (`docs/codex-review.md`): the review is in `docs/reviews/` and every finding was fixed or answered.

## 8. Hand-off to Nadim
- [ ] He was told exactly what to open and click to see it working, one command per block.
- [ ] The plan and the report are in the pull request's description; at the merge, `docs/STATUS.md` and `docs/session-log.md` updated (`docs/sections.md`, rule 5); Nadim's decisions copied to `docs/decisions.md`.
