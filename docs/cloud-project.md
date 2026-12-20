# Cloud build project (claude.ai Projects): setup and texts

_Decided by Nadim on 2026-12-17. A claude.ai Project ("CIO build", coordinator + cloud threads) builds V1 at night. This file holds the exact texts pasted into it, so they stay versioned. If you change them in claude.ai, change them here too._

## How it works
- **The coordinator** is the main conversation of the project. **Threads** are Claude Code cloud sessions it starts; each works on its own branch and opens a pull request. They keep running with the laptop closed.
- **Night shift:** a scheduled task at 00:00 Beirut (cron `0 22 * * *` UTC in winter; `0 21 * * *` after Lebanon moves to summer time at the end of March) takes the next unblocked step from `docs/STATUS.md`, builds it, reviews it, gets CI green and reports. Deadline 06:30 Beirut so Nadim's morning usage stays free.
- **Usage:** the night uses 5-hour windows nobody touches, but the weekly limit is shared with all other Claude use. Check Project settings > Usage.
- **One area, one owner:** local sessions (Nadim, Khaled) never build what a night PR is working on, and the night never takes a step claimed in an open PR or in `docs/STATUS.md`.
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
- Read CLAUDE.md, docs/STATUS.md and docs/rules.md. Check open pull requests and don't touch an area someone else is working on (Nadim and Khaled also code locally).
- Follow the /feature skill (.claude/skills/feature/SKILL.md).
- Use Node 24.

Limits (these override CLAUDE.md for cloud threads):
- One builder thread at a time, two threads in total at most.
- Never deploy, tag, force-push or delete branches. Nadim merges, with one exception: Claude may merge a pull request only when Nadim explicitly says "merge PR <number>" in the project chat for that exact PR, AND all checks are green, AND no Codex checkpoint is open on it, AND it doesn't clash with other open work (Nadim's or Khaled's). If any condition fails, don't merge; say which one.
- Supabase: build and test on a local database inside the thread (supabase start). The Supabase connector may only search Supabase docs and READ the cio-dev project. Never write to any hosted project: no migrations, no data changes, no creating, pausing or deleting projects or branches. Database changes reach cio-dev only through migration files in the repo, applied when Nadim asks. Merging a PR never counts as applying it to cio-dev. Never run the « Send to cio-dev » GitHub workflow (Nadim clicks it himself), and never change .github/workflows/ or GitHub environments without saying so in the pull request's title. Fake data only.
- Don't use any other connector (Gmail, Calendar, Drive, Netlify, Vercel...).
- The repo is public: no real names, emails, school data or secrets in code, commits or pull requests.
- Never read or edit .env files.
- Build only what docs/v1-scope.md allows. Mark your own ideas [PROPOSAL]. Any screen must match demo-final; anything else visual follows docs/brand.md.
- Only change docs/STATUS.md and docs/session-log.md inside your own pull request. Never touch docs/decisions.md unless Nadim decided something in this thread.
- Before opening a pull request, run the code-reviewer agent (and security-privacy-auditor for anything touching the database, sign-in or e-mails) and fix what blocks.

Codex checkpoints (docs/codex-review.md): stop there, give the branch name and the filled-in prompt, and wait for the review.

If something is missing, say exactly what and stop. Don't guess or work around it.

Nadim is not a developer: explain in plain language. Finish with: what was built, test/lint/build results, what Nadim should click, and what is blocked. Commit and push work in progress regularly.
```

## Message to create the scheduled task
```text
Create a scheduled task for this project that runs every night at 00:00 Beirut time (cron 0 22 * * *, UTC) with the prompt below. If you can't create scheduled tasks from here, tell me exactly where to click.
```

## Night shift prompt
```text
Night shift for the CIO build.
1. Check open pull requests on cook-with-claude/cio_build. If one from an earlier night shift is still open (not merged), or one is waiting for a Codex checkpoint review, do not start new work: post a two-line note saying what is waiting for Nadim, then stop.
2. Otherwise, read docs/STATUS.md and take the next unblocked step of the current milestone. Never take a step Nadim or Khaled has claimed in an open pull request or in STATUS.md.
3. Build only that one step, following the project instructions and docs/definition-of-done.md:
   a. Write the tests first, then the code.
   b. Run npm test, npm run lint and npm run build, plus the database tests if the step touches the database. Fix until all pass.
   c. Run the code-reviewer agent (and security-privacy-auditor for anything touching the database, sign-in, e-mails or stored data). Fix everything that blocks, then run the checks in (b) again.
   d. Open one pull request and wait for CI. If CI fails, fix it and push again until CI is green.
   e. Only then call it done. If after 3 attempts something still fails, stop and explain exactly what is failing and why.
4. If the step is a Codex checkpoint, finish (a)-(d) first, then stop with the branch name and the filled-in prompt from docs/codex-review.md.
5. End with a morning report for Nadim in plain language: what was built, the test/lint/build/CI results (with the numbers), what the reviewers found and what was fixed, what to click, what is blocked, and how much of the night it took.
6. Deadline: check the time (Beirut). After 06:30, don't start any new work. Finish or safely stop what you're doing, push it, and write the morning report. If you were paused by a usage limit and resume after 06:30, do only that: push and report, then stop.
```
