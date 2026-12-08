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

---

# Part 2: the V1 scope as an MVP for the January pilot

Read against `docs/v1-scope.md`, the "Minimum pilot" in `docs/roadmap.md` and today's date (8 Dec: about 9 school days before the Christmas break, nothing of the real app built yet). Everything here is a [PROPOSAL] for Nadim unless it says otherwise.

## 6. The minimum pilot: what to add, what could wait

7. **All the "at once" e-mails should be in the pilot, not only the confirmation.** The roadmap's minimum pilot keeps "at least the booking confirmation". But if she cancels or moves a booking and no e-mail goes out, the student turns up for a session that no longer exists. And if a student cancels late and she isn't told, she waits for nobody. Once one e-mail works (outbox → `send-emails` → provider), the others are only more texts, already written in `messages.js`. Suggested pilot minimum: confirmation, cancelled by her, moved by her, and the late-cancellation notice to her. Only the timed ones (the 7:00 reminder and the « Liste définitive » e-mail) can wait.

8. **Approval mode could wait until after the pilot, unless she plans to use it.** It's VISION and off by default, yet it adds a lot: `pending` and `refused` statuses, `effective_status()` in every read and check, auto-decline at the cutoff in the tick, a requests card, 3 more e-mails, and the open questions in items 3 and 6 above. Ask her whether she'd switch it on in January. If not, leave it out of the pilot and add it later. The schema can keep the status values, so nothing has to be redone.

9. **Moving a booking could also wait until after the pilot.** `move_booking` is the most involved counselor function (§8: source and target checks, one-upcoming on the result, a reminder reset, an e-mail naming both times). During a small pilot, "cancel with a kind e-mail, and the student books again" covers the same need. Moving is promised in `vision.md`, so it would come back before launch, not be dropped.

## 7. Gaps in the scope

10. **A sick day means cancelling bookings one by one.** « Fermer la journée » (`close_day`, demo `closeDay`) removes only free slots: bookings stay. If she is ill with 6 bookings, she cancels 6 times (rule 1), and the morning she's ill is exactly when she has no time for it. [PROPOSAL] one action, « Annuler les rendez-vous de la journée », that cancels a day's bookings with the kind e-mail to each student. It's the same server path as Q12 and the sudden closures in item 2, so one function `cancel_day(date)` would serve all three (her button, the runbook line, a holiday added later).

11. **Walk-ins.** The app never blocks walk-ins (decided), but when she gives a student a slot in person, nothing in V1 records it. Until Google Calendar is connected (M4b, not in the pilot), she has to close or protect that time in the app herself, or a student may book it online. That's one click, probably fine, but it's work the scope doesn't mention. Tell her during the pilot briefing.

12. **The pilot has no success criteria.** M6 says "feedback written down and the blocking items fixed", but not what "it worked" means. The administration will ask. [PROPOSAL] decide before January, for example: the number of bookings made online; zero double bookings and zero rule breaks; how many minutes a week her side takes (rule 1: seconds, not minutes); whether she'd keep it; 3–5 students' feedback. All of that can be gathered by talking to people and counting bookings, with no new tracking (rule 2).

## 8. Facts that change the decisions still open

13. **The Terminale-only rule doesn't apply during a January pilot.** This year's Toussaint break ended on 1 Nov 2026 (`schoolCalendar.js`). From now until next September, every level can book, so during the pilot the level only picks the topic list. That makes option c (§4.2, the student picks their class once) much less risky **for the pilot**: the worst case is a Seconde student seeing Terminale topics, and she sees name and class at the session anyway. The real risk under option c is staff accounts booking, and that doesn't depend on the season. If IT hasn't answered Q1 by mid-December, Nadim could accept option c **for the pilot only**, with a written plan to replace it before September. That way, the class question doesn't hold up the pilot.

14. **The pilot date depends on the school, not on the build.** Real student data needs the production database, and that needs the data-location answer, a CPF-owned account and (choice 12) Supabase Pro paid by the school. As `roadmap.md` already says, answers after about 15 Dec push the pilot to mid-January or later. Worth saying plainly to the administration when the IT message goes out: each week of delay on those answers is a week off the pilot.

---

# Part 3: M0 (Foundations) checked against its "done when"

| M0 item (`docs/roadmap.md`) | Result | Evidence |
|---|---|---|
| Demo URL frozen on `demo-final` | ✅ | `demo-final` → `4e4e5f4`; https://cio-cpf.vercel.app answers 200 and serves `index-DwUQ5Ebg.js` / `index-CGHOA27V.css`, the **same file names** as a fresh build of the tag (content-hashed, so same code); `vercel.json` turns off deploys from `main`; the tag is frozen by the « Freeze demo-final tag » ruleset |
| `docs/architecture.md` approved by Nadim | ✅ | status line + `decisions.md` 2026-12-04. Open items from parts 1–2 of this review |
| CI green | ✅ | last 5 runs on `main` all `success` (CI + CodeQL, 5 Dec). Locally on Node 24.14.1: 178 tests pass + 1 skipped, lint exits 0, build OK |
| `main` protected | ✅ (partly checked) | ruleset « Protect main »: no deletion, no force-push; required status check `check` for everyone. The pull-request requirement sits in settings only admins can read (Khaled has push, not admin), so not checked here |
| Development Supabase project exists | ❓ not checkable | `cio-dev` is in Nadim's personal Supabase org; Khaled has no access yet |
| Netlify site exists | ❌ | none yet (STATUS); blocked on which CPF address owns the accounts |

**Verdict:** M0 is done except the Netlify site, and that one is waiting on the school, not on us.

**[PROPOSAL] close M0 now and move "Netlify site" to the production setup (M5).** The Netlify site is only for production. All testing goes on Vercel previews (decided 2026-12-03), so nothing in M1–M4 needs it. Leaving it in M0 keeps M0 open for weeks for no reason. It's a roadmap change, so Nadim decides.

**Before the first M1 tables are written,** decide items 1, 3 and 4 of part 1 (the counselor's e-mail address, reads through `effective_status()`, the counselor's first sign-in). They change the schema, and the schema is Codex checkpoint #2.

**Small things found along the way**
- **Lint noise:** `oxlint` also scans the vendored design-skill scripts in `.claude/skills/` (about 100 warnings, from one 13,000-line file), which buries the 4 real warnings in `src/`. Fix: add `"ignorePatterns": [".claude/**"]` to `.oxlintrc.json`.
- **`.env.example` doesn't exist yet.** `CLAUDE.md` says to commit only that file. It's needed at M1, when the Supabase URL and key come in.
- **Bundle size:** the main JS file is 533 kB (Vite warns above 500 kB). The PDF reader is already split out (444 kB + a 1.27 MB worker), so it only loads for the timetable import. Worth a look at M2/M5 for phones on school Wi-Fi and Netlify bandwidth credits; not an M0 issue.
- **Access for Khaled:** an invite to `cio-dev` (Supabase) and to the Vercel team, so he can open previews and work on the dev database.
