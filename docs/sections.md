# Sections: who builds what, side by side

_Decided by Nadim on 2026-12-24 (`docs/decisions.md`). Until M1 every step was built on the one before. After the foundation, the rest of the pilot splits into three sections that can move at the same time. Progress and next tasks: `docs/STATUS.md`._

## The sections

| Tag | Section | Milestone | Who | Can start when |
|---|---|---|---|---|
| `[0]` | **Foundation**: the shared part of the screens | start of M2 | night shift | now for steps 1 and 2; step 3 needs PR #60 merged |
| `[A]` | **Student screens** | M2 | Nadim (day), night shift | `[0]` finished |
| `[B]` | **Counselor screens** | M3 | Khaled (day), his night shift at 05:00 | `[0]` finished |
| `[C]` | **Jobs and e-mails** (database and server) | M4 | night shift | PR #60 merged |

After the pilot sections: hardening (M5) needs the finished app, so it comes last. Google Calendar (M4b) comes after the pilot and touches the booking functions, so it is not a parallel section today.

**Why three (checked in the code, 2026-12-24):** the student and counselor screens live in separate folders and have no action in common. Jobs and e-mails are database and server work. Splitting further would collide: closing a day and sending its confirmations change the same functions, and the student screens meet in `StudentView.jsx`.

## The six rules
1. **One open pull request per section.** Never build on work that isn't merged.
2. **One open database pull request at a time, all sections together** (anything in `supabase/migrations/`). Migrations are applied in order, and each one updates the same list of functions in `21_access_rules`. A new migration's date is later than every one on `main`.
3. **A Codex checkpoint blocks its own section, and anything that needs that work.** The other sections go on. Nothing under review is merged before its findings are handled.
4. **Three open feature pull requests at most.** Documentation and Dependabot ones don't count. At three, review and merge before building.
5. **Only the merge session edits `docs/STATUS.md` and `docs/session-log.md`.** Section work puts its plan and its report in the pull request's description; whoever merges copies them over. Otherwise every pull request changes the same lines.
6. **A change to a shared file is its own small pull request `[0]`, merged before the sections that need it go on.** Shared: everything used by both sides, i.e. `src/App.jsx`, `src/index.css`, `src/components/*.jsx`, `src/components/ui/`, `src/lib/`, `src/data/`, `src/state/`. Exceptions: a file only one side uses (e.g. `src/lib/timetable.js` for `[A]`), and each side's own store file once the foundation has made it.

**How to follow them:** pull request titles start with the tag, e.g. `[C] The timed job closes days`. PR #60, opened before this page, counts as `[C]`. A section is **busy** when it has an open pull request, or when `docs/STATUS.md` says somebody is on it.

## Steps, in order

**`[0]` Foundation** (`docs/architecture.md` 13). The screens must look and behave exactly as before after each step.
1. Move the shared helpers out of the demo store into `src/state/selectors.js` (13.1).
2. Split `App.jsx`: a student side and a counselor side, each in its own file, around one shared frame. The demo keeps working.
3. The connection to the database (`src/lib/api.js`, with every call both sides need, so it rarely changes afterwards), and **one store file per side** instead of the single `useLiveStore.js` of 13.3, so that `[A]` and `[B]` never edit the same one. This step updates 13.3.
4. Sign-in, sign-out, loading and error screens. Nadim approves the look first. Codex checkpoint #3 if it changes who can get in.

**`[A]` Student screens**
1. The week and booking a time. 2. Their booking and cancelling. 3. The timetable (« Compatible » waits for the Q1/Q2 answer). 4. The « open in Safari or Chrome » screen, look approved by Nadim. 5. The first browser tests in CI.

**`[B]` Counselor screens**
1. Her grid: open, protect, close, copy the previous week and undo. 2. Bookings, requests (50 minutes included) and cancelling. 3. « Liste définitive », notifications and settings. 4. « Ajouter un rendez-vous » and « Annuler les rendez-vous de la journée », look approved by Nadim before building.

**`[C]` Jobs and e-mails** (`docs/architecture.md` 9 and 10). Codex checkpoint #5 on each step, and #4 too when a booking function changes.
1. The waiting list of e-mails (outbox) and the timed job: closing days, accepting requests, her list. 2. Each action puts its e-mail in the outbox. 3. Sending: built and tested with a fake sender; the real one waits for the school's mailbox. Nadim sees the French texts first. 4. The 7:00 reminder and housekeeping. 5. The year-end deletion.

`[A]` and `[B]` need a Codex checkpoint only when they change a booking rule, sign-in or who can read what. Checkpoint #7 reviews the whole app before the pilot.

## Reviewing and merging each other's work (Nadim, 2026-12-24, loosened 2026-12-26)
- Khaled reviews Nadim's pull requests and Nadim reviews Khaled's. **The reviewer merges.**
- **Simple work doesn't wait for the other one:** its owner merges it after `code-reviewer` (not needed for documentation) and green CI, and tells the other if it changes something on his PC. Simple = documentation, tests, small fixes and internal code or tools. **Never simple:** anything in the « Needs a yes » column of `docs/codex-review.md` (« Merging night work »), or a big change. In doubt, ask the other one. Night work keeps its own rules, on that page.
- For the rest, reviewing = Claude Code runs the `code-reviewer` agent on the branch, the reviewer opens the app and clicks through the change, CI is green, and no Codex checkpoint is pending.
- One merge at a time. The next pull request is then updated with `main`, and CI runs again (GitHub already requires it).
- If the other is away, Nadim merges after the same checks. Sending to `cio-dev` stays Nadim's click.
