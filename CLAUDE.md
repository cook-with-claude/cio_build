# CIO Booking — briefing for Claude Code

## What this is
A web app that lets students at Collège Protestant Français (CPF, Beirut) book orientation sessions with the school counselor (« la conseillère d'orientation ») online. Today, students walk into her office to ask for a slot. This interrupts the student who is in session, and some students are not comfortable asking in person. A survey of Terminale students (71 answers, Nov 2026) confirmed the problem.

**North star:** any CPF lycée student books a session from their phone in a few taps, the counselor gets **zero extra work**, and the school owns a tool that keeps running after its two student builders graduate (June 2027).

## Where we are
- **Phase 2: building the real V1** (real CPF Google sign-in, database, e-mails) from the clickable demo. The administration gave its agreement in principle on 2026-12-02. **Pilot with the counselor in January 2027**, then the launch.
- The **demo is finished and frozen** at the git tag `demo-final`. It stays online at https://cio-cpf.vercel.app (the administration has that link) and is the **UI/UX reference** for the live app.
- **Today's state, next tasks and blockers: `docs/STATUS.md`. Read it first, every session** (or run `/start`).

## Docs map: read what the task needs
| File | What it holds | Read it when |
|---|---|---|
| `docs/STATUS.md` | Current milestone, next tasks, blockers | Every session, first |
| `docs/sections.md` | The three sections built side by side, who owns which, the six rules | Before building anything or opening a pull request |
| `docs/rules.md` | Hard rules (golden rule, privacy of minors, time, wording, look) | Before any feature; never bend without Nadim |
| `docs/v1-scope.md` | What V1 is and isn't: DECIDED / VISION / OPEN items | Before building anything |
| `docs/roadmap.md` | Milestones to pilot and launch, and the Parked ideas | Planning, choosing the next task |
| `docs/decisions.md` | Dated decisions, newest first | When you need "why", or before reopening a choice |
| `docs/definition-of-done.md` | What "finished" means, with evidence | Before saying anything is done |
| `docs/cloud-project.md` | The cloud build project (night shift): how it works, its exact instructions and prompts | Changing the night shift, or checking what it was told |
| `docs/codex-review.md` | The 8 Codex checkpoints, how to run them, the prompt | At each checkpoint; `docs/reviews/` holds the results |
| `docs/runbook.md` | Procedures run by hand, with the clicks (« Send to cio-dev », later the counselor accounts and production) | Before touching cio-dev or production |
| `docs/supabase-pro-checklist.md` | What to do the day the school pays for Supabase Pro | As soon as Supabase Pro is mentioned: bring it up |
| `docs/session-log.md` | What each session did | Last entry at the start; add one at the end |
| `PRODUCT.md` | Users, principles, brand (used by the design skills) | UI work |
| `docs/brand.md` | Brand system and the brand block to paste into design/video prompts | Any e-mail template, PDF, slide, video, poster or new screen |
| `docs/vision.md` | The original vision, in French, as sent to the counselor | Wording, intent |
| `docs/edt-import-spec.md` | How the Pronote timetable PDF import works | Timetable code |
| `docs/archive/` | Demo-phase log (sessions 1–20), Apple-style motion map | Only for history |

Real names of the school staff and other private context live in `CLAUDE.local.md` (gitignored, loaded automatically when present). **Never copy anything from it into a tracked file.**

## Who you're working with
- **Nadim** (project lead) and **Khaled**, two Terminale students. No fixed roles: both build, and each reviews the other's work. Both may run Claude Code on this repo.
- **Nadim is not a developer.** Explain every technical choice in plain language, with a short analogy and the technical term in brackets. Give a clear recommendation; don't hand him a menu without one.
- **Terminal commands: one per code block. Never chain them.** Say what each command does and what success looks like. Nadim's PC is Windows (Surface, ARM).
- Nadim often dictates by voice. Common mis-transcriptions: "CEO" = CIO, "Prenote"/"Preneur" = Pronote, "employeetongue" = emploi du temps, "Khalid" = Khaled, "BK Lit UI" = Bklit UI.
- He sometimes drops an idea with "remind me later". Add it to the Parked list in `docs/roadmap.md` and bring it back when its milestone comes.

## Hard rules (summary; full text in `docs/rules.md`)
1. **Golden rule:** zero added work or friction for the counselor or the administration.
2. **Privacy:** the users are minors. Store only the listed minimum; never session notes; students see only « Disponible » slots and their own booking; data deleted at year end.
3. **Pronote/Moodle:** no API, scraping or integration. A link only. The student's own exported PDF is fine.
4. **Time:** Asia/Beirut; school bell grid 7:45–15:00; lunch 11:55–12:25 never bookable; cutoff exactly 2 calendar days before at the cutoff hour (her setting, 13:35 by default, the counselor 2026-12-18; weekends and holidays included); this week's days only bookable before that same hour; horizon today + 14 days; cancelling always possible; official CPF calendar.
5. **No personal costs:** CPF-owned accounts, free tiers unless the school pays. Spend money only on Nadim's order; otherwise [PROPOSAL].
6. **Public repo:** no secrets, no real student or staff data, mock data included.
7. **Wording:** French interface, polite, « vous » to the counselor; "CIO" is the office, she is « la conseillère d'orientation »; never frame the problem as her fault.
8. **Look:** match `demo-final` exactly unless Nadim approves a change. Anything that isn't the app (e-mails, PDFs, videos, print) follows `docs/brand.md`.
9. **The server is the referee:** every booking rule is enforced by the database/server, not only by the screen.

## Stack
- **Now:** Vite + React + shadcn/ui + Tailwind (approved 2026-10-21). Demo state lives in `src/state/useDemoStore.js` and `src/data/mockData.js`; the rules are pure functions in `src/lib/` with tests next to them.
- **Phase 2 (decided):** Supabase (Postgres database, Google sign-in restricted to the CPF domain, row-level security, scheduled jobs), hosted on **Netlify Free** under a CPF subdomain (name to be chosen), published only on purpose (never automatically: each publish costs credits). Test versions: Vercel pull-request previews with fake data. Google Calendar read + write once CPF IT marks the app « Interne ». Technical design: `docs/architecture.md`.
- **Tests:** `npm test` (Node's built-in runner, `*.test.js` next to the code). `npm run lint` (oxlint). `npm run build`. CI runs all three on every push (`.github/workflows/ci.yml`).
- **Libraries and services:** add one when Nadim asks for it; on your own initiative, propose it as [PROPOSAL] with the trade-off. Don't rely on memory for versions, APIs or prices: check the current docs.

## How to work
- **Plan before building** anything bigger than a small fix: what changes, which rules apply, risks, how it will be verified, and what Nadim will click. Write it in the pull request's description (`docs/sections.md`, rule 5) and go; don't wait for approval. `/feature` runs the full loop.
- **Small steps**, each one testable. Run `npm test` after every change. After each step, tell Nadim exactly what to open and click.
- **Evidence, not claims.** "Done" means the checks in `docs/definition-of-done.md` passed and you show the output. Never write "should work".
- **Fresh eyes:** after building, have the right reviewer agent check the work (`code-reviewer`; `security-privacy-auditor` for anything touching data, sign-in, e-mails or the database; `qa-tester` for any screen). Fix what blocks, then re-check.
- **Codex checkpoints (Nadim's rule, 2026-12-02).** A second AI (usually Codex, run by Nadim or Khaled) reviews the code, structure and logic to catch Claude's blind spots. When a step on this list is done, **stop that section, say clearly "Codex checkpoint: have it reviewed before this section goes on"**, and give the branch name and the ready prompt from `docs/codex-review.md`. Don't merge it, or build anything that needs it, until the findings are back and handled. Other sections go on (Nadim, 2026-12-24; `docs/sections.md`). Push back if Nadim wants to skip one. The checkpoints:
  1. the technical design (`docs/architecture.md`);
  2. the database schema and its access rules (row-level security);
  3. sign-in and roles;
  4. any change to the booking, cutoff or time logic (dates, the same-week rule, the school calendar);
  5. e-mails and scheduled jobs;
  6. Google Calendar read/write;
  7. before the pilot;
  8. before the launch.

  Codex's findings are saved in `docs/reviews/`. Verify each one yourself (in the code or with a test) before acting; say plainly which ones you disagree with and why.
- **Nadim's orders, no re-asking (2026-12-03):** adding a dependency or service, changing `docs/rules.md`, `docs/v1-scope.md` or `docs/vision.md`, building anything not in `docs/v1-scope.md`, anything that costs money, anything irreversible. Do these when Nadim asks for them, without asking again. On your own initiative, propose them as [PROPOSAL] instead of doing them.
- **Mark your own ideas** "[PROPOSAL]" instead of building them.
- **Push back** if a request breaks a rule or adds work for the counselor. Say why.
- If code and docs disagree, flag it. Keep `docs/STATUS.md`, `docs/session-log.md` and `docs/decisions.md` up to date at the end of each merge session (`/wrap-up`); section work leaves STATUS and the log alone. Record in `decisions.md` only what Nadim (or the school) decided.
- **Language:** the interface is in French. Code, comments, commit messages and docs in English (except `vision.md`).

## Git and deploys
- `main` is the real app. Work on a branch per feature (`feat/…`, `fix/…`), open a pull request, merge only when CI is green and no Codex checkpoint is pending on it. Titles start with the section's tag, `[0]`, `[A]`, `[B]` or `[C]`.
- Push, merge, tag, deploy and apply migrations when Nadim asks. Never force-push `main`; never move or delete the `demo-final` tag.
- Database changes go through migration files in the repo, never by hand in a dashboard.
- **Night shift (2026-12-17):** a cloud build project opens pull requests overnight (`docs/cloud-project.md`). At the start of a session, check open night-shift PRs and never build locally the area one is working on.
- **Where things run (Nadim, 2026-12-03):** testing and previews on **Vercel** (pull-request previews, fake data); the real live app on **Netlify**, published only when Nadim asks, never automatically on a merge. The demo URL stays frozen on `demo-final`.

## This repo is PUBLIC
- **No real people in the code.** No real student or staff names, emails, classes or school data, mock data included. Use obviously fake names (e.g. "Élève Test 1"). The school calendar is the one public exception.
- **No secrets.** No keys or tokens in the code. `.env*` files are gitignored; commit only `.env.example`. The Supabase service key never reaches the browser.

## Glossary
- **CIO**: the counselor's office (« le bureau du CIO »). **CPE**: head of vie scolaire. **Proviseur / censeure**: the school's head and deputy head.
- **EDT**: emploi du temps (timetable). **Q1/Q2**: the two alternating week types in Pronote.
- **Créneau**: a bookable slot. **Temps protégé**: time she blocks for her own work. **Liste définitive**: her summary e-mail at cutoff + 5 min. **Heure limite**: the cutoff (13:35 by default).
- **Toussaint break**: until its end, only Terminale students can book.
