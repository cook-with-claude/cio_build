# CIO Booking

A web app that lets students at Collège Protestant Français (CPF, Beirut) book sessions with the school counselor from their phone, instead of walking into her office. The counselor gets **zero extra work**, and the school keeps a tool that runs after its two student builders graduate (June 2027).

We are building the real V1; the pilot with the counselor is in January 2027. The demo is frozen at the git tag `demo-final` (https://cio-cpf.vercel.app) and is the reference for how the app looks and behaves.

**Start with `docs/STATUS.md`** (where we are, what's next, what blocks; if you work with Khaled, « Khaled: start here » comes first). **Before building, read `docs/sections.md`** (who builds what, the six rules) **and `docs/rules.md`** (the hard rules in full).

## What must never break
The exact numbers and lists are in `docs/rules.md` only, so they can't drift. Never bend these without Nadim.
1. **No added work for the counselor or the administration.** If a request adds some, say so before building.
2. **The users are minors.** Store only the listed minimum, never session notes. A student sees only the « Disponible » slots and their own booking. Nothing about a student in logs, URLs or errors.
3. **No Pronote or Moodle API, scraping or integration.** A link only. The PDF a student exports themselves is fine.
4. **All times are Asia/Beirut.** The bell grid, the cutoff, the same-week rule and the school calendar are subtle: read rule 4 before touching a date.
5. **No personal costs.** Accounts belong to the CPF, on free tiers. Spend only on Nadim's order.
6. **This repo is public.** No secrets, and no real student or staff names, e-mails or classes, test data included (use « Élève Test 1 »). Nothing from `CLAUDE.local.md` goes into a tracked file. The Supabase service key never reaches the browser.
7. **The interface is in French,** polite, « vous » to the counselor. "CIO" is the office; she is « la conseillère d'orientation ». Never present the problem as her fault.
8. **The app looks like `demo-final`** unless Nadim approves a change. E-mails, PDFs and print follow `docs/brand.md`.
9. **The server is the referee.** The database enforces every booking rule; the screen alone never counts.

## Working with Nadim and Khaled
- Two Terminale students; both build and review each other's work. **Nadim is not a developer:** plain language, a short analogy with the technical term in brackets, and one clear recommendation.
- Terminal commands: one per code block, never chained, with what success looks like. His PC is Windows on ARM.
- He often dictates: "CEO" = CIO, "Prenote"/"Preneur" = Pronote, "employeetongue" = emploi du temps, "Khalid" = Khaled, "BK Lit UI" = Bklit UI.
- "Remind me later" → the Parked list in `docs/roadmap.md`; bring it back at its milestone. If Supabase Pro comes up → `docs/supabase-pro-checklist.md`.
- **What Nadim orders, do without asking again,** even if it costs money, adds a library, changes a rule or can't be undone. **Your own ideas** of that kind: write [PROPOSAL] and don't build them.
- Push back when a request breaks a rule or adds work for the counselor.

## Building
- Plan anything bigger than a small fix in the pull request's description, then go without waiting. `/feature` is the full loop.
- Done means shown, not claimed: `npm test`, `npm run lint`, `npm run build` (database: `npm run test:db`), then `docs/definition-of-done.md`. Tell Nadim what to open and click.
- Then a reviewer agent: `code-reviewer` always, `security-privacy-auditor` for data, sign-in, e-mails or the database, `qa-tester` for a screen.
- **Codex checkpoints:** a second AI reviews the design, the database and access rules, sign-in and roles, any booking or time logic, e-mails and timed jobs, Google Calendar, and the whole app before the pilot and before the launch. Stop that section, say "Codex checkpoint", and run the review yourself as `docs/codex-review.md` says (High effort, never fast mode). Don't merge it or build on it before the findings are handled; check each finding yourself. Push back if Nadim wants to skip one.
- Versions, APIs and prices: check the current docs, not memory.
- Code, comments, commits and docs are in English.

## Git, database and deploys
- One branch and one pull request per step, its title starting with the section's tag. Merge only with green CI and no Codex checkpoint pending on it.
- Push, merge, tag, deploy and apply migrations only when Nadim asks. Never force-push `main`; never move or delete the `demo-final` tag or its Vercel deployment.
- The database changes only through new migration files, never by hand in a dashboard. `cio-dev` holds fake data only.
- Previews are on Vercel. The real app will be on Netlify, published only when Nadim asks: each publish costs credits.
- A night shift opens pull requests from the cloud (`docs/cloud-project.md`): check the open ones before building.
- `docs/decisions.md` records only what Nadim, the counselor or the school decided. If code and docs disagree, say so.

## Where things are
- `docs/v1-scope.md`: what V1 is and isn't. `docs/roadmap.md`: milestones and parked ideas. `docs/decisions.md`: the why, newest first.
- `docs/architecture.md`: the technical design. Long: read the section you need.
- `docs/runbook.md`: steps done by hand; read it before touching `cio-dev` or production. `docs/reviews/`: what Codex found.
- `docs/edt-import-spec.md`: the timetable PDF import. `docs/vision.md`: the original promise to the counselor, in French.

## Words
**CPE**: head of vie scolaire. **Proviseur / censeure**: head and deputy head. **EDT**: timetable; **Q1/Q2**: its two alternating weeks. **Créneau**: a slot. **Temps protégé**: time she keeps for herself. **Liste définitive**: her summary e-mail just after the cutoff. **Heure limite**: the cutoff hour.
