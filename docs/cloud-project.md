# Cloud build project (claude.ai Projects): setup and texts

_Decided by Nadim on 2026-12-17. A claude.ai Project ("CIO build", coordinator + cloud threads) builds V1 at night. This file holds the exact texts pasted into it, so they stay versioned. If you change them in claude.ai, change them here too._

## How it works
- **The coordinator** is the main conversation of the project. **Threads** are Claude Code cloud sessions it starts; each works on its own branch and opens a pull request. They keep running with the laptop closed.
- **Night shift:** a scheduled task at 00:00 Beirut (cron `0 22 * * *` UTC in winter; `0 21 * * *` after Lebanon moves to summer time at the end of March) takes up to two steps, in two different sections (`docs/sections.md`), each in its own thread, builds them, reviews them, gets CI green and reports. _(Two a night since 2026-12-24, Nadim; was one.)_ Deadline 06:30 Beirut so Nadim's morning usage stays free.
- **Usage:** the night uses 5-hour windows nobody touches, but the weekly limit is shared with all other Claude use. Check Project settings > Usage.
- **One section, one open pull request** (`docs/sections.md`): local sessions (Nadim, Khaled) never build what a night PR is working on, and the night never takes a step claimed in an open PR or in `docs/STATUS.md`.
- **Separate from the chat project:** the private planning/e-mail project (with real names) never writes to this repo; it reads it only (see "One source of truth" below). This project gets no uploaded files.
- **What threads have:** the repo's `CLAUDE.md`, skills (`.claude/skills`) and agents (`.claude/agents`); plugins turned on at claude.ai/customize/plugins (superpowers, security-guidance, context7). Not: `CLAUDE.local.md`, the repo's hooks and permission rules, `.mcp.json`, LSP plugins.

## One source of truth (Nadim, 2026-12-17)
Three Claudes work on the project. **The repo (`main`) is the single source of truth**; nobody syncs them by hand.

| Claude | Role | Learns news by |
|---|---|---|
| **Claude Code** (local, on Nadim's or Khaled's PC) | The only one that **records** decisions and news (`docs/decisions.md`, `docs/STATUS.md`, scope, roadmap), through a pull request | Nadim or Khaled tells it or pastes it |
| **Night shift** (this project) | Builds | Reads `main` |
| **Chat project** (claude.ai, phone; private, with real names) | Drafting desk: e-mails, quick ideas, thinking out loud | Reads the repo, read-only (GitHub added as project knowledge) |

- **A new answer, e-mail or decision goes to Claude Code first.** Once merged, the night shift and the chat both see it.
- **When something matters in the chat** (a decision, a mail sent, an idea), ask it for a short summary for Claude Code and paste that into a local session. Ideas that wait go to the Parked list in `docs/roadmap.md`.
- **The chat never writes to the repo.** Real names stay in its own instructions and in `CLAUDE.local.md`. Reading the public repo can't leak anything; only writing could.
- **The chat's copy doesn't update by itself:** after a merge that matters (and before asking the chat about recent news), press **Sync now** in the chat project's knowledge. The night shift needs nothing: it reads GitHub directly.

## Setup (Nadim, once)
1. claude.ai/customize/plugins: turn on superpowers, security-guidance, context7.
2. claude.ai/customize/connectors: turn off Gmail, Google Calendar, Google Drive and the other personal connectors. Keep Supabase.
3. claude.ai/code > Projects > New project: name "CIO build", add the repo `cook-with-claude/cio_build`, Project coordinator on. Install the Claude GitHub App on this repo only if asked. Upload no files.
4. Project settings > General: coordinator Sonnet 5.5; threads Opus 5.5, high effort. Keep "Continue threads automatically when usage limits reset" on.
5. Paste the project instructions below.
6. In the project conversation, ask for the scheduled task (message below).
7. Each morning: read the report, check Usage after the first nights, then **merge checks** in a local session before merging (Nadim, 2026-12-18; replaces "have the PR reviewed": the thread already ran the reviewer agents, and Codex is the second opinion at checkpoints): CI green, no clash with other open pull requests, still fits the latest decisions, and anything only Nadim's PC can show (e.g. `npm install` after a new dependency).

## Project instructions
```text
Goal: build V1 of the CIO booking app in cook-with-claude/cio_build, milestone by milestone.

Start of every thread:
- Read CLAUDE.md, docs/STATUS.md, docs/sections.md and docs/rules.md. Check open pull requests. Nadim and Khaled also code locally, at night too.
- Follow the /feature skill (.claude/skills/feature/SKILL.md).
- Use Node 24.

Sections (docs/sections.md has the full rules; they always apply):
- [0] foundation, [A] student screens, [B] counselor screens (Khaled's: never build it unless Nadim asks), [C] jobs and e-mails.
- One thread = one section = one step = one pull request. The title starts with the section's tag, e.g. "[C] ...".
- One open pull request per section. Never build on unmerged work.
- One open database pull request at a time, all sections together (anything in supabase/migrations/). A new migration's date is later than every one on main.
- Three open feature pull requests at most (docs-only and Dependabot ones don't count).
- A thread stays in its section's files. If it must change a shared file (list in docs/sections.md, rule 6), it stops and says so: that is a separate [0] pull request, merged first. Only a [0] thread changes shared files.

Limits (these override CLAUDE.md for cloud threads):
- Two builder threads at a time at most, never two in the same section. The coordinator hands out the steps and writes the report; it doesn't build.
- Never deploy, tag, force-push or delete branches. Nadim merges, with one exception: Claude may merge a pull request only when Nadim explicitly says "merge PR <number>" in the project chat for that exact PR, AND all checks are green, AND no Codex checkpoint is open on it, AND it doesn't clash with other open work (Nadim's or Khaled's). If any condition fails, don't merge; say which one.
- Supabase: build and test on a local database inside the thread (supabase start). The Supabase connector may only search Supabase docs and READ the cio-dev project. Never write to any hosted project: no migrations, no data changes, no creating, pausing or deleting projects or branches. Database changes reach cio-dev only through migration files in the repo, applied when Nadim asks. Merging a PR never counts as applying it to cio-dev. Never run the « Send to cio-dev » GitHub workflow (Nadim clicks it himself), and never change .github/workflows/ or GitHub environments without saying so in the pull request's title. Fake data only.
- Don't use any other connector (Gmail, Calendar, Drive, Netlify, Vercel...).
- The repo is public: no real names, emails, school data or secrets in code, commits or pull requests.
- Never read or edit .env files.
- Build only what docs/v1-scope.md allows. Mark your own ideas [PROPOSAL]. Any screen must match demo-final; anything else visual follows docs/brand.md.
- Never change docs/STATUS.md or docs/session-log.md: put your plan and your report in the pull request's description. Never touch docs/decisions.md unless Nadim decided something in this thread.
- Before opening a pull request, run the code-reviewer agent (and security-privacy-auditor for anything touching the database, sign-in or e-mails) and fix what blocks.

Codex checkpoints (docs/codex-review.md): that section stops there. Give the branch name and the filled-in prompt, and wait for the review. Don't build anything that needs that work. Other sections go on.

If something is missing, say exactly what and stop. Don't guess or work around it.

Nadim is not a developer: explain in plain language. Finish with: what was built, test/lint/build results, what Nadim should click, and what is blocked. Commit and push work in progress regularly.
```

## Message to create the scheduled task
```text
Create a scheduled task for this project that runs every night at 00:00 Beirut time (cron 0 22 * * *, UTC) with the prompt below. If you can't create scheduled tasks from here, tell me exactly where to click.
```

## Night shift prompt
```text
Night shift for the CIO build. You are the coordinator: you hand out steps to threads, you don't build.
1. Read docs/sections.md and docs/STATUS.md on main, then check open pull requests on cook-with-claude/cio_build. A section is busy if it has an open pull request (PR #60 counts as [C]) or if STATUS.md says Nadim or Khaled is on it. Ignore docs-only and Dependabot pull requests.
2. Choose up to two steps, in two different free sections:
   - while the foundation isn't finished: the next [0] step and the next [C] step;
   - after that: the next [C] step and the next [A] step. Never [B]: it is Khaled's.
   Skip a step if it needs unmerged work, if it needs an answer or a look Nadim hasn't approved, if it would open a second database pull request, or if it would make more than three open feature pull requests. One step is fine. If nothing can start, post a short note saying what is waiting for whom, then stop.
3. Start one thread per step. Tell each one its section, its single step, and what the other thread is building. Each thread follows the project instructions and docs/definition-of-done.md:
   a. Write the tests first, then the code.
   b. Run npm test, npm run lint and npm run build, plus the database tests if the step touches the database. Fix until all pass.
   c. Run the code-reviewer agent (and security-privacy-auditor for anything touching the database, sign-in, e-mails or stored data; qa-tester if a screen changed). Fix everything that blocks, then run the checks in (b) again.
   d. Open one pull request, with the section's tag in the title and the plan and report in the description. Wait for CI. If CI fails, fix it and push again until CI is green.
   e. Only then call it done. If after 3 attempts something still fails, stop and explain exactly what is failing and why.
4. If a step is a Codex checkpoint, its thread finishes (a)-(d), then stops with the branch name and the filled-in prompt from docs/codex-review.md. The other thread goes on.
5. When both threads are finished, check that their pull requests don't change the same files. Don't start a third step.
6. End with one morning report for Nadim in plain language. For each section: what was built, the test/lint/build/CI results (with the numbers), what the reviewers found and what was fixed, what to click. Then: what is blocked, in which order to merge, which pull requests need Codex, and how much of the night it took.
7. If usage runs short, finish one step properly rather than leave two half done.
8. Deadline: check the time (Beirut). After 06:30, don't start any new work. Finish or safely stop what you're doing, push it, and write the morning report. If you were paused by a usage limit and resume after 06:30, do only that: push and report, then stop.
```
