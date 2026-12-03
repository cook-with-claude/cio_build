# Status: read this first

_Last updated: 2026-12-02 (session 21). Rewrite this page at the end of every session (`/wrap-up`). Keep it under one screen._

## Where we are
- **Phase 2: building the real V1.** Current milestone: **M0, Foundations** (`docs/roadmap.md`).
- Demo finished and frozen at the git tag `demo-final`; online at https://cio-cpf.vercel.app. The counselor approved it (2026-11-04). The administration gave its agreement in principle (2026-12-02) and received the review documents the same evening.
- **None of the real app is built yet**: no database, no sign-in, no e-mails. `main` still holds the demo code.
- 179 unit tests pass on the demo code (`npm test`).

## Next tasks, in order
1. **Review and commit session 21's setup** (these docs and `.claude/`): read `docs/session-log.md`, then commit on a branch and merge. CI must go green on its first run.
2. ~~**Freeze the demo URL.**~~ Done 2026-12-03: `vercel.json` turns off Vercel deploys from `main`, so https://cio-cpf.vercel.app keeps its last production deployment (code identical to `demo-final`). Pull requests still get Vercel preview links. Never delete that production deployment in the Vercel dashboard.
3. **Technical design (plan only, no code). Codex checkpoint when done.** Write `docs/architecture.md`: data model, CPF sign-in and the counselor role, how each rule in `docs/rules.md` is enforced by the database, scheduled jobs (auto-decline, Liste définitive 15:05, reminder 7:00, year-end deletion), e-mails, Google Calendar read + write, environments (local / test / production), and how the demo store is replaced without changing the screens. Have `security-privacy-auditor` and `code-reviewer` review it, then get Nadim's approval.
4. **New cutoff + same-week rule (2026-12-02).** Change the booking logic in `src/lib/rules.js` (`lockDay` and friends) with tests, using the examples in `docs/v1-scope.md` (Booking rules): cutoff exactly 2 calendar days before, weekends and holidays included; same-week bookings only before 15:00; « Liste définitive » per day, also shown in the app. Include it in the design so the server enforces it. **Codex checkpoint** (time logic). Nadim to confirm with the counselor that weekend lists suit her.
5. **Prepare the questions for IT and the administration** (the blockers below) as one short message Nadim can send.

## Blockers: waiting on the school
| Question | Who answers | What it blocks |
|---|---|---|
| The Lebanese/European data rule: where may the data be stored? | Administration / IT | Creating the **production** Supabase project (its region can't be changed later) |
| Where do each student's name, class and level come from without a list? How do we keep staff accounts from booking? | IT (contact in `CLAUDE.local.md`) | Topic list per level, the Terminale rule, the counselor's view of who booked |
| Which CPF address owns the accounts (Supabase, Netlify, Google Cloud, e-mail)? | IT | Creating the real accounts |
| Subdomain name (« orientation » was rejected) | Administration | Final URL and the Google sign-in setup for production |
| Mark the app « Interne » in the CPF Google Workspace | IT | Google Calendar read + write |
| Will the school pay for Supabase Pro (backups)? If not, Supabase on CPF servers? | Administration | Backups before launch |
| After June 2027: we keep maintaining, or full handover? | Administration | Not blocking; shapes the handover docs |
| The rules e-mail: weekend lists, same-week rule, Calendar read + write, cancelling, her feedback after trying the demo | The counselor | Task 4 (time logic) and the Calendar work |

Building on a **development** database with fake data can start before these are answered.

## Calendar
- Christmas break: **19 Dec 2026 → 3 Jan 2027** (no school). About 12 school days before it.
- Pilot: **January 2027**. Launch date: set by the school.
