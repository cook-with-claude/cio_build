# Architecture review (Khaled + Claude Code): 8 December 2026

Second read of `docs/architecture.md` (approved 2026-12-04, updated 2026-12-05) against `docs/v1-scope.md`, `docs/rules.md`, `docs/decisions.md` and the demo code on `main` at `ccc0d3f`. Codex checkpoint #1 and its fixes (`2026-12-03-architecture.md`) are taken as read. This review looks only for what's still missing. Nothing in here is decided: items that change a rule or the scope are marked [PROPOSAL] for Nadim.

## 1. Should fix before the M1 code is written

1. **Nobody says where the counselor's e-mails go.** §10 sends her the « Liste définitive » and late-cancellation notices, and §4.3 gives her three accounts that "all act as the one counselor". Neither `private.config` (§5) nor `private.counselors` names a recipient. If they go to all three accounts, she gets every e-mail three times. If they go to one, which one? Suggested fix: add a `counselor_notify_email` to `private.config`, set by the runbook. Ask her which inbox she reads.

2. **Sudden closures have no fast path.** Q12 (decided) cancels bookings automatically "when a closure day is added", which also covers sudden closures (security, strikes). But a day off only reaches the database through `schoolCalendar.js` → generator → migration → `db push`, and the screens need a Netlify publish. In Beirut a closure can be announced the evening before, and after June 2027 there may be no builder available that evening. The counselor's only path is cancelling each booking by hand (rule 1). Also:
   - §9 doesn't say which step runs Q12's cancellation and its e-mails;
   - the screens show holidays from the JS file. A closure that exists only in the database would show an empty day with no explanation.

   [PROPOSAL] a `private.add_closure(date, label)` function: one runbook SQL line, no deploy, runs the Q12 path. `list_bookable_slots` would return a `holiday` reason with the label for the day note. Later, possibly a « Fermeture exceptionnelle » action on her side (a new screen element, so Nadim's call).

3. **Direct reads still show the raw `pending` status.** §7.2 says a pending request on a locked day counts as refused "in every read", through `private.effective_status()`. But §6 lets the student and the counselor read `bookings` directly through row-level security, which returns the stored `pending` until the tick rewrites it. The rule then lives only in the browser, which goes against rule 9's spirit and the Codex S1 fix. Suggested fix: reads go through a `security_invoker` view, or `my_bookings()` / `counselor_bookings()` functions, that apply `effective_status()`. Test it with the tick stopped.

4. **The counselor's first sign-in shows her the student screen.** The profile trigger (§4.2) creates a `profiles` row for every CPF account, including hers (level empty). She only becomes the counselor once a builder runs the runbook line after that first sign-in (§4.3). So on pilot day 1 she sees « classe inconnue », or the class picker under option c, until someone runs SQL. That's friction for her (rule 1) and a call to a builder. Suggested fix: the runbook stores the addresses **before** she signs in, and the profile trigger fills in `private.counselors.user_id` when the new account's address matches exactly (lowercase). This is as safe as the after-the-fact lookup: the domain is checked twice and address changes are blocked (§4.1.4). Counselor rows also never get a class or level, and the app picks the role before showing any student screen.

5. **Nothing runs the calendar sync every minute.** §11 says `calendar-sync` runs every minute, and §9 describes the calendar cleanup. But §9's tick steps (1–5) never call `calendar-sync` or the cleanup worker. Add them as tick steps, or as their own `pg_cron` job, and say which. This matters at M4b, not before.

6. **Switching approval mode off with requests waiting: not specified.** `update_settings` (§8) doesn't say what happens to `pending` requests when she switches approval mode off. The demo keeps them pending (`useDemoStore.js:161`, `updateSettings` merges the settings and nothing else). Suggested: keep the demo's behaviour (she can still answer them, otherwise the cutoff declines them). Write it down and test it.

## 2. Stale lines (decided, but the design still says open)

- §7.2, "One upcoming booking" row: still "on or after today … When "upcoming" ends: Q10". Q10 was decided on 2026-12-04: from the **end of the session**. The row should say "no other active booking whose session hasn't ended yet".
- §9 step 1: "what happens to the booking itself: Q12". Q12 was decided on 2026-12-04 (cancelled automatically, a kind e-mail to the student, one line to her). See item 2 for where that should run.
- `docs/STATUS.md` says "179 unit tests pass". Today's `npm test`: 179 tests, **178 pass, 1 skipped**.

## 3. Risks to write down

- **Gmail option (§10, choice 6).** Per Google's OAuth docs, a refresh token that carries Gmail scopes is revoked when the account's password changes (to verify at M4). If IT resets the sending mailbox's password, every e-mail stops until someone reconnects it. The alarm would catch it through `failed` outbox rows, but the runbook should say how to reconnect, and IT should know that resetting the password breaks the app's e-mails.
- **Year-end account purge, "not used since `last_day`" (§9).** "Used" isn't defined. If it means Supabase's `last_sign_in_at`, that value doesn't move when a session refreshes itself, and §4.1.5 says sessions never end by default. A student still signed in from June who books in September before a late run would lose that booking (it cascades). Unlikely on a plan that never pauses. Suggested: keep any account with a booking, timetable or profile change dated after `last_day`.
- **The dev project sits in Nadim's personal Supabase org.** It isn't on the M8 handover list (that list names the GitHub org and the Vercel team). Khaled also needs an invite to work on it.

## 4. Questions about intent

- **Approval mode: is she told about new requests?** §10 sends her no e-mail when a request arrives. If she doesn't open the app before the cutoff, the request is declined automatically and the student gets a « pas pu être validée à temps » e-mail. That may be intended (approval mode is off by default and notices would add e-mail to her inbox), but it should be a stated choice.

## 5. Checked and fine

- Data-model values match the demo code: topic ids incl. `autre` (`src/lib/topics.js`), late-cancel reasons `malade` / `controle` / `cours` / `autre` (`src/lib/messages.js`), levels `terminale` / `premiere` / `seconde` (`src/data/mockData.js`), the cutoff options 12:00–20:00 (`SettingsSheet.jsx:26`).
- The §7.3 time functions match rule 4 and the `v1-scope.md` worked examples (2-day cutoff incl. weekends, same-week rule on her setting, horizon today + 14).
- Every Codex #1 finding is reflected in the design (owner check on cancel, clock read after the locks, `days_closed`, school year required, retry ids, move checks, at-least-once outbox, calendar cleanup queue).
- Lock order (§7.5) is consistent across `book_slot`, `set_cell`, `move_booking` and `update_settings` as described.
- The build order in §19 matches the roadmap's M1 and the Codex checkpoints #2, #4 and #3.
