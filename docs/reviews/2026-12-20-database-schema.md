# Codex checkpoint #2: database schema and access rules (2026-12-20)

_Run by Nadim on branch `claude/project-thread-npz70c` (commit `e6ecaee`), compared with `main` (`17e8011`). Pasted as Codex wrote it. Claude Code's notes per finding are at the end._

---

Verdict — Do not merge yet. I found three blocking issues, including one that could cause valid booking transactions to fail when the browser-callable functions are added.

Reviewed origin/claude/project-thread-npz70c at e6ecaee against main at 17e8011, including the two previously merged reference migrations.

Below, main_tables.sql refers to supabase/migrations/20261220000000_main_tables.sql. Test filenames refer to supabase/tests/database/.

## 1. Blocking issues

### B1. Deferred booking checks can fail under the actual student's permissions

Files: main_tables.sql:366–401, 580–593, supabase/config.jsonc:52, 20_tables.test.sql:16–19, 21_access_rules.test.sql:49–50.

The project targets PostgreSQL 17. In that version, a deferred trigger runs with the permissions active when it fires, potentially after the privileged server function has returned. PostgreSQL changed this behaviour in version 18. Official PostgreSQL release notes.

Both deferred trigger functions use ordinary caller permissions. They call private.check_booking_holds(), which the student has no permission to execute.

Scenario: A student successfully calls the future book_slot function. The function creates the booking and its hold using the owner's permissions. It returns successfully. At commit, the deferred check runs under authenticated, encounters a permission error and rolls back the booking.

The existing tests miss this because they execute these checks as the owner.

Suggested fix: Give the two private deferred trigger functions SECURITY DEFINER, retain their empty search_path, keep browser execution revoked and use a trusted owner.

Add an integration test on PostgreSQL 17 that performs a booking through a privileged test function called as authenticated, then forces the deferred checks while still authenticated. Test cancellation too.

### B2. A booking can contain a late-cancellation reason without being cancelled

Files: main_tables.sql:211–214, 20_tables.test.sql:335–340, docs/rules.md:6.

The constraint is:

check (late_reason is null or cancelled_by = 'student')

When cancelled_by is null and late_reason is populated, this expression evaluates to SQL NULL. PostgreSQL accepts a CHECK result of either true or null. PostgreSQL constraint documentation.

Scenario: A confirmed online booking contains late_reason = 'malade' and cancelled_by = NULL. All the relevant constraints pass despite the student never cancelling.

This permits storing health-related information outside the situation explicitly permitted by rule 2.

Suggested fix: Require a non-null, exact student cancellation whenever a reason exists, using IS NOT DISTINCT FROM 'student'. Add negative tests for pending, confirmed and refused bookings carrying a reason.

### B3. Timetables can store prohibited information

Files: main_tables.sql:403–428, 20_tables.test.sql:411–426, docs/rules.md:8.

is_timetable_grid() rejects string values but accepts arbitrary short object keys, arbitrary numbers and nested structures.

For example, this passes the documented checks:

```json
{
  "Q1": {
    "Maths": {
      "Salle12": true
    }
  }
}
```

Scenario: A future timetable-saving function passes through a malformed grid. The database stores a subject and room number despite rule 2 explicitly forbidding both.

The existing test rejects a long key containing spaces. It misses short, individually valid-looking keys.

Suggested fix: Define one exact storage format with permitted week types, weekdays, period identifiers and boolean occupancy values. Reject unknown keys, extra nesting and arbitrary numeric values. Test each independently.

Also test a round trip from the real timetable representation in src/lib/timetable.js:4–7, 45–51. Its current time keys and string values would be rejected by this schema without conversion.

Scope clarification: B2 and B3 are weaknesses in the database's promised second layer of protection. The current browser grants prevent students from directly inserting these rows.

## 2. Should fix

### S1. Two transactions can create different slot lengths in the same week

Files: main_tables.sql:151–158, 20_tables.test.sql:104–109, docs/architecture.md:320, 370–372.

The weekly length trigger reads existing slots without locking the week.

Two transactions starting with an empty week can each see no existing slots. One inserts a 25-minute Monday slot, the other a 30-minute Tuesday slot. Their times do not overlap, so the exclusion constraint permits both.

The planned day locks cover different dates and the shared settings lock allows concurrent callers. PostgreSQL's default transaction isolation hides uncommitted inserts. PostgreSQL transaction isolation.

Fix: Serialize the choice of duration for each week, using a consistent week-level lock or a separate week record. Add a two-connection test.

### S2. Counselor linking and class assignment can race

Files: main_tables.sql:458–469, 480–496, 20_tables.test.sql:374–383.

Each trigger checks the opposite table without coordinating with a concurrent change.

A class assignment and a runbook operation linking the same account as counselor can each see the previous state and both succeed.

Fix: Make both operations lock the same account row before checking and writing. Test both execution orders with separate connections.

### S3. The notification address can be outside the school's domain

Files: main_tables.sql:436–440, 501–506, 20_tables.test.sql:384–397.

The foreign key guarantees that the notification address appears in private.counselors. That table accepts any syntactically valid lowercase address, including an external domain, before any account signs in.

A runbook typo could therefore configure an external recipient for future lists containing students' names.

Fix: Require the notification address's exact domain to equal allowed_domain. Validate every stored counselor address against the configured domain as well. Include a test using a valid-looking external address.

### S4. Requested longer appointments can be structurally impossible

Files: main_tables.sql:343–362, 20_tables.test.sql:229–238.

The check enforces the two-slot rule only after a request is granted.

The existing successful test actually requests a longer appointment starting at 12:25. Its next slot starts at 12:50, across a bell. The same test file correctly rejects that pair when granted at lines 197–208.

Fix: Use an eligible pair in the positive test. Add a negative test for structurally impossible requests, including non-25-minute weeks. The future book_slot function remains responsible for checking current availability.

### S5. Copy retries lose their history when every copied slot disappears

Files: main_tables.sql:106, 112, docs/architecture.md:376–380.

The copy operation's identifier exists only on the copied slots.

If a copy succeeds, its reply is lost, and all its slots are subsequently removed or undone, a retry cannot distinguish that completed operation from a new one.

Fix: Keep a separate record of completed copy requests, similar to private.day_cancellations, including copies that created zero slots.

### S6. Several important guarantees lack regression tests

Files: 20_tables.test.sql:141–148, 240–260, 347–351, 442–455, 21_access_rules.test.sql:57–72.

Add tests for:

- Two database connections competing for the same slot, including an in-person meeting against an online booking.
- Cancelling a granted 50-minute appointment and verifying both holds disappear.
- Refusing a pending booking and checking its hold disappears.
- Reusing an in-person request ID.
- Reusing the same request ID across different students, which should be permitted.
- Deleting an account that actually owns a timetable. The current deletion test deletes student B, while the saved timetable belongs to A.
- Directly deleting or moving an active hold and checking that commit fails.

The permissions inventory also omits PostgreSQL 17's MAINTAIN privilege despite claiming to enumerate every table privilege. PostgreSQL privilege functions.

### S7. Windows line endings cause false reference-data failures

Files: scripts/reference-data.mjs:412–424, scripts/reference-data.test.js:212–219, 20261219000001_reference_data.sql:7–16.

This is an existing issue on main, relevant to maintaining these migrations.

I reproduced two failing reference-data tests because Windows checked out SQL files with CRLF line endings while the generator produces LF. Both files match exactly after normalizing line endings.

Following the generator's error message could create an unnecessary migration that subsequently refuses to run because public.bookings now exists.

Fix: Enforce LF for generated SQL files through .gitattributes, or normalize line endings before comparison.

## 3. Questions about intent

1. How does the timetable remember which calendar week is Q1?
   main_tables.sql:425–430, src/lib/timetable.js:74–79, src/state/useDemoStore.js:168–173. The demo stores a reference Monday and its week type. The database has no equivalent field. Unsure whether the intention is a school-wide reference week or an individual one. This matters when a student switches devices.
2. Does a completely emptied week keep its previous slot duration?
   docs/v1-scope.md:69, docs/architecture.md:320, main_tables.sql:151–158. If all slots are removed but cancelled booking history remains, the schema forgets the week's previous duration. Unsure whether that week becomes unprepared again.
3. Are the sender and maintainer addresses deliberately deferred?
   docs/architecture.md:245, main_tables.sql:501–508. The architecture includes them in private.config. The migration omits them. If they belong to M4, record that explicitly alongside the other deferred tables.

## 4. What I checked and found fine

- Students cannot directly read another student's profile or timetable: main_tables.sql:552–558, 21_access_rules.test.sql:114–119, 173–181
- No direct browser access to bookings, protected slots or holds: main_tables.sql:543–549, 567–577
- No direct browser writes: main_tables.sql:543–549, 21_access_rules.test.sql:57–73, 128–144
- Signed-out users and authenticated users without profiles: 21_access_rules.test.sql:183–211
- Private reference tables, schema permissions and RLS: 20261219000000_private_reference_tables.sql:13–16, 80–89
- One appointment per slot, including longer appointments: main_tables.sql:264–269, 335–362
- Overlapping slots, bells, lunch, weekends, holidays and missing school years: main_tables.sql:58–67, 108–110, 139–149
- Topic validation by level and the 25/30/40-character limits: main_tables.sql:195–222, 235–259
- Separate retry uniqueness for online and in-person bookings: main_tables.sql:225–228
- Default cutoff of 13:35, approval enabled and two-week horizon: main_tables.sql:87–97
- No apparent secrets or real student records in the reviewed SQL: all five requested SQL files

I found no direct cross-student read or write path in the current grants and policies.

Intentionally deferred: CPF sign-in enforcement, counselor reads, one upcoming booking per student, the two-day cutoff, same-week restrictions, Beirut clock boundaries, automatic acceptance and full request-retry behaviour. The architecture assigns these to later functions. I have not counted their absence as defects in this checkpoint.

Verification limits: I reviewed the SQL and tests directly from the requested branch. Docker and PostgreSQL executables were unavailable locally, so I could not independently execute pgTAP or the concurrency tests. The reference-data JavaScript tests produced 18 passes and two line-ending failures. I independently verified that both committed generated SQL files exactly match the generator output. No files were changed.

Recommendation: Resolve B1–B3 before merging or applying these migrations to cio-dev. Give B1 priority because testing exclusively as the database owner currently conceals it.

---

## Claude Code's notes (2026-12-20)

Each finding was checked in the code (and, where possible, with a test) before any change. All fixes are in the same migration, `20261220000000_main_tables.sql`, which had not been applied anywhere. Then `code-reviewer` and `security-privacy-auditor` reviewed the fixes: nothing blocking; their should-fix items were applied too (listed at the end).

**Blocking: all three real, all fixed.**
- **B1: real, and proven.** `bookings_holds_check()` and `slot_holds_check()` are now `security definer` (empty `search_path`, still revoked from every browser role). New `22_commit_checks.test.sql` books and cancels through a definer function **as the student** and fires the deferred checks while the student is the current user. Proof: on a throwaway branch with the old code, CI failed exactly there with `42501 permission denied for schema private` (4 of the 8 tests); with the fix, all pass. A guard test also fails if any future deferred check in `public`/`private` is not `security definer`.
- **B2: real.** `late_reason is null or cancelled_by is not distinct from 'student'`. Tests: a refused, a confirmed and a pending booking carrying a reason are all refused. All other checks on `bookings` were reviewed for the same "unknown passes" trap: none.
- **B3: real.** `is_timetable_grid` now accepts one exact shape: `{"Q1": W, "Q2": W}`, `W` = the weekdays `"1"`–`"5"`, each a non-empty object whose keys are **only the 8 period starts** of `PERIODS` (`src/lib/timetable.js`) and whose values are `true` (class), `false` (free) or `null` (« À vérifier », kept so the demo's « N à vérifier » badge survives a change of device, rule 8). A unit test in `timetable.test.js` keeps the SQL list equal to `PERIODS`. 18 shape tests, including Codex's example, a subject as a day key, a room as a period key, an unlisted time, a list, a number, nesting. The demo's own grid (all 8 periods, both weeks) is accepted.

**Should fix.**
- **S1: real (in principle; one counselor makes it rare).** `slots_guard` takes a week lock (`pg_advisory_xact_lock(1, week)`) before choosing the length; lock order documented in architecture 7.5 (after the day locks). A test checks the lock is taken. **The two-connection race test is deferred** to the `book_slot` step, where the race-test setup is built (STATUS).
- **S2: real (rare).** `counselors_guard` and `profiles_guard` both take the account lock (`(2, hash of the user id)`) before checking each other's table. Lock tests for both. Two-connection test: deferred, as S1.
- **S3: real.** `private.config` checks that her notification address is on `allowed_domain`. Also (security audit): a counselor address is linked to an account only if it is on `allowed_domain`, so the config row must exist first (runbook order written in architecture 4.3). Addresses stored but never linked can't do anything.
- **S4: real.** A `requested` longer appointment must be possible on the bell grid (25-minute first slot, next 25-minute start in the same bell period; shared helper `private.is_long_pair`). The positive test now uses 10:05 + 10:30; new negative tests for 12:25 (across the 12:50 bell) and a 30-minute week.
- **S5: real, deferred on purpose.** `copy_previous_week` isn't built yet; the record of finished copies (like `private.day_cancellations`) is written into architecture 7.5 for that step, so it comes with the function and its tests, not as an unused table now.
- **S6: mostly done.** Added: removing or moving a hold of an active appointment fails; cancelling a 50-minute appointment frees both slots; refusing a request frees its slot; an in-person request id can't be reused; two students may send the same request id; deleting an account that owns a timetable deletes it; `MAINTAIN` added to the privilege inventory. **Deferred:** the two-connection tests (same slot, in-person vs online), with the `book_slot` race test.
- **S7: real on Nadim's PC too** (2 tests failed there). `.gitattributes` keeps `*.sql` on LF; the 20 reference-data tests now pass on Windows.

**Questions (for Nadim, see STATUS).**
1. Q1/Q2 reference week: not stored yet. Needs a decision (per student, as in the demo, or one school-wide reference per school year) before `save_my_timetable`; either way a new column or table in that step.
2. An emptied week: with no slot left, the week counts as not prepared (her current length setting applies again). Cancelled bookings keep their own times, so nothing a student sees changes. Recommended as is; Nadim to confirm.
3. Sender and maintainers' addresses: deliberately deferred to M4 (written in the migration comment and architecture).

**From the reviewers of these fixes (applied).** Period keys limited to the 8 starts (both); lock tests and the read-committed assumption written down (both); counselor domain at link time, guard test for future deferred checks, "never force row-level security" (comment and test), week and day tested as other JSON types (security audit); `is_long_pair` helper, unreachable size cap removed, Codex's example tested on the right path (code review). **Not done, with reason:** `search_path = pg_catalog, pg_temp` instead of `''` (only matters to a raw SQL session that can create temporary objects, which no browser role has; `''` is Supabase's recommendation and is used everywhere); a deletion test as `supabase_auth_admin` (deferred to the sign-in step, Codex #3, where that role is used); a fixed class list for `class_name` (comes with `assign_class`, Codex #3).

**Result:** database tests on CI (Postgres 17): see the session log for the final numbers.
