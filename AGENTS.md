# Instructions for AI agents other than Claude Code (e.g. Codex)

This project's full briefing is in `CLAUDE.md`: read it first, then `docs/rules.md` and `docs/v1-scope.md`.

In this project you are usually the **second reviewer**: Claude Code builds, and you look for what it missed. How to review and how to answer: `docs/codex-review.md`. Don't change code unless the person asks you to; report findings instead.

The repository is public: never add secrets or real people's data.

## Code Review Rules

These apply to every review (`/review`, a pasted checkpoint prompt, or a pull request). The exact numbers (hours, limits, lists) live in `docs/rules.md`; check the code against that file, not against this summary.

### How to report
- Only report what you can point to (file:line). Say "unsure" when you are. No praise.
- Don't change files or make branches. Under a finding you may add a short suggested fix (a diff of the lines you would change); Claude Code checks the finding, then applies, adapts or rejects the fix.
- Rank findings: blocking, should fix, questions about intent. A rule from `docs/rules.md` broken in code is blocking.
- If the code and the docs disagree, report it; don't guess which one is right.
- Claude wrote most of this code and reviewed it with Claude agents. Look hardest where a single author's blind spots hide: edge cases nobody tested, assumptions stated in comments but not enforced.

### The server is the referee (rule 9)
- Every booking rule must be enforced by the database or a server function, never only by the screen: cutoff, horizon, no same-day, school calendar, one upcoming booking, longer appointments, the Terminale rule, topics per level, free-text limits, counselor-only actions.
- Imagine a modified request sent straight from a browser with the public key: can it get around any rule?

### Time (rule 4)
- All times in Asia/Beirut, including around daylight-saving changes. Watch for `now()` or `new Date()` read in UTC or the server's zone, and for a date computed from a timestamp without the zone.
- The cutoff is exactly 2 calendar days before, at the counselor's cutoff hour, weekends and holidays included. The same-week rule (Monday to Sunday) applies on top. Check both at the edges: one minute before and at the cutoff, on a Saturday or Sunday, across a month or year end, during a break.
- The JavaScript rules (`src/lib/`) and the SQL rules must give the same answer for the same examples.

### Concurrency
- Two students booking the same slot at the same moment, a double tap, a retry after a timeout, the counselor closing a day while a student books: exactly one outcome, no duplicate rows, no lost booking.
- The clock must be read after the locks are taken.

### Privacy: the users are minors (rule 2)
- A student sees only « Disponible » slots and their own bookings: never another student's row, the counselor's activities or protected time, or who booked.
- Store only the listed minimum. Free text only where rule 2 allows it, with its length limit. Never session notes.
- Nothing about a student in logs, URLs, error messages or analytics.
- Only CPF accounts get in; only the counselor accounts do counselor actions.
- Everything stored about students is deleted at the end of the school year.

### Supabase (when the change touches `supabase/`)
- Every table in an exposed schema has row-level security on, with policies that check ownership, not just "signed in". Updates need both `USING` and `WITH CHECK`.
- `security definer` functions set a fixed `search_path` and check who is calling. Views don't bypass row-level security.
- Grants to `anon` and `authenticated` are the smallest needed. The service key never reaches the browser.
- A merged migration is never edited: a change is a new migration. One exception: a wrong calendar file never sent anywhere may be deleted (`TAKEN_OUT` in `scripts/merged-migrations.mjs`).
- If Supabase's skills are installed (`supabase`, `supabase-postgres-best-practices`), use them.

### Secrets and the public repo (rule 6)
- No keys, tokens or passwords anywhere in the repo. No real student or staff names, e-mails or classes, mock data and tests included.

### Tests
- Every risky rule above has a test that would fail if the rule broke, including the edge cases. Point out a risky change with no test.
