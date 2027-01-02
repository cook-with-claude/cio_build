# Cloud build project (claude.ai Projects): setup and texts

_Decided by Nadim on 2026-12-17. A claude.ai Project ("CIO build", coordinator + cloud threads) builds V1 at night. This file holds the exact texts pasted into it, so they stay versioned. If you change them in claude.ai, change them here too._

**Khaled has his own night shift** (Nadim, 2026-12-26): 05:00 Beirut, one step of section `[B]` a night, in his own Claude project. His texts: `docs/khaled-night-shift.md`. The texts below are Nadim's.

## How it works
- **The coordinator** is the main conversation of the project. **Threads** are Claude Code cloud sessions it starts; each works on its own branch and opens a pull request. They keep running with the laptop closed.
- **Night shift:** a scheduled task at 00:00 Beirut (it follows summer time by itself) takes up to two steps, in two different sections (`docs/sections.md`), each in its own thread, builds them, reviews them, gets CI green and reports. _(Two a night since 2026-12-24, Nadim; was one.)_ Deadline 06:30 Beirut so Nadim's morning usage stays free.
- **Usage:** the night uses 5-hour windows nobody touches, but the weekly limit is shared with all other Claude use. Check Project settings > Usage.
- **One section, one open pull request** (`docs/sections.md`): local sessions (Nadim, Khaled) never build what a night PR is working on, and the night never takes a step claimed in an open PR or in `docs/STATUS.md`.
- **Separate from the chat project:** the private planning/e-mail project (with real names) never writes to this repo; it reads it only (see "One source of truth" below). This project gets no uploaded files.
- **What threads have:** the repo's `CLAUDE.md`, skills (`.claude/skills`) and agents (`.claude/agents`); plugins turned on at claude.ai/customize/plugins (security-guidance, context7, playwright). Not: `CLAUDE.local.md`, the repo's hooks and permission rules, `.mcp.json`, LSP plugins.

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
1. claude.ai/customize/plugins: turn on security-guidance, context7 and playwright (Nadim, 2026-12-26: the threads click through the app in a browser). Keep superpowers off (Nadim, 2026-12-24): it wants a design approved before building, and nobody is there at night to approve one.
2. claude.ai/customize/connectors: turn off Gmail, Google Calendar, Google Drive and the other personal connectors. Keep Supabase.
3. claude.ai/code > Projects > New project: name "CIO build", add the repo `nadim-abdulmalak/cio_build`, Project coordinator on. Install the Claude GitHub App on this repo only if asked. Upload no files.
4. Project settings > General: coordinator Sonnet 5.6; threads Opus 5.6, high effort. Keep "Continue threads automatically when usage limits reset" on.
5. Paste the project instructions below.
6. In the project conversation, ask for the scheduled task (message below).
7. Each morning at 09:35: read the brief and answer it (`docs/morning-brief.md`). From a PC, the **merge checks** in a local session stay useful before merging (Nadim, 2026-12-18; replaces "have the PR reviewed": the thread already ran the reviewer agents, and Codex is the second opinion at checkpoints): CI green, no clash with other open pull requests, still fits the latest decisions, and anything only Nadim's PC can show (e.g. `npm install` after a new dependency).

## Project instructions
```text
Goal: build V1 of the CIO booking app in nadim-abdulmalak/cio_build, milestone by milestone.

A thread builds one step of one section and ends with one pull request. Start from CLAUDE.md, docs/STATUS.md, docs/sections.md and the open pull requests (Nadim and Khaled also code locally, at night too), then follow the /feature skill (.claude/skills/feature/SKILL.md). Use Node 24. How to get there is yours to decide, within the limits below.

Done means: docs/definition-of-done.md is met with evidence, the reviewer agents that apply have nothing blocking left, CI is green, and the pull request's description holds the plan and the report. Commit and push work in progress regularly.

Limits (these override CLAUDE.md for cloud threads):
- The six rules of docs/sections.md always apply. The coordinator hands out the steps and writes the report; it doesn't build. Two builder threads at a time at most, never in the same section. [B] is Khaled's: never build it unless Nadim asks. A step that needs a shared file stops and says so: that is a separate [0] pull request, merged first.
- Never deploy, tag, force-push or delete branches. Merging and Nadim's answers: only as docs/morning-brief.md says (who must say yes, how a verdict is recorded, what to check first). If a condition fails, don't merge; say which one.
- Supabase: build and test on a local database inside the thread (supabase start). The Supabase connector may only search Supabase docs and READ the cio-dev project. Never write to any hosted project: no migrations, no data changes, no creating, pausing or deleting projects or branches. Database changes reach cio-dev only through migration files in the repo, applied when Nadim asks; merging a PR never counts as applying it. Fake data only.
- Never run the « Send to cio-dev » GitHub workflow (Nadim clicks it himself), and never change .github/workflows/ or GitHub environments without saying so in the pull request's title.
- Don't use any other connector (Gmail, Calendar, Drive, Netlify, Vercel...). Never read or edit .env files.
- The repo is public: no real names, emails, school data or secrets in code, commits or pull requests.
- Build only what docs/v1-scope.md allows. Mark your own ideas [PROPOSAL]. Any screen must match demo-final; anything else visual follows docs/brand.md.
- Never change docs/STATUS.md or docs/session-log.md. Never touch docs/decisions.md unless Nadim decided something in this thread.

At a Codex checkpoint (docs/codex-review.md), once CI is green and the reviewer agents have nothing blocking, ask Codex on the pull request with the full prompt, as « Codex on GitHub » says there, and handle its findings. Then that section stops: while « Codex on GitHub » is marked TRIAL, also give the branch name and the filled-in prompt for the review by hand, and wait for it. Don't build anything that needs that work. Other sections go on.

If something is missing (a decision, an access, a piece of information, a tool the proof needs), say exactly what and stop. Don't guess it or work around it.

Nadim is not a developer: explain in plain language. Finish with what was built, the test/lint/build results, what Nadim should click, and what is blocked.
```

## Message to paste after a change to these texts
```text
Please do three things from the repository's main branch, then confirm each one and tell me when each task runs next.

1. Replace this project's instructions with the text under « Project instructions » in docs/cloud-project.md, word for word.
2. Replace the prompt of my 00:00 night shift task with the text under « Night shift prompt » in the same file, word for word. Keep its time.
3. Create a second scheduled task, every day at 09:35, Beirut time (cron 35 9 * * *, time zone Asia/Beirut), with the prompt in docs/morning-brief.md, « The brief ».

If you can't do one of them, tell me exactly where to click.
```

## Message to create the scheduled task
```text
Create a scheduled task for this project that runs every night at 00:00, Beirut time (cron 0 0 * * *, time zone Asia/Beirut) with the prompt below. If you can't create scheduled tasks from here, tell me exactly where to click.
```

## Night shift prompt
```text
Night shift for the CIO build. You plan the night: you choose the steps and write the night log, you don't build. You can't start threads yourself; the project's coordinator (the project chat) does it for you.

Goal: by the morning, up to two finished steps, in two different sections, each in a pull request ready for verdicts, and one clear entry in the night log.

Choosing the steps, from docs/sections.md, docs/STATUS.md on main and the open pull requests:
- A section is busy if it has an open pull request (PR #60 counts as [C]) or if STATUS.md says Nadim or Khaled is on it. Docs-only and Dependabot pull requests don't count.
- While the foundation isn't finished: the next [0] step and the next [C] step. After that: the next [C] step and the next [A] step. Never [B]: it is Khaled's.
- Leave a step for another night if it needs unmerged work, an answer or a look Nadim hasn't approved, a second open database pull request, or a fourth open feature pull request.
- One step is fine. If nothing can start, say in the night log what is waiting for whom, then stop.

One thread per step. Ask the project's coordinator, in one message, to start them. For each one, give its section, its step, and what the other thread is building; the project instructions say the rest. Never build a step yourself, even if the coordinator doesn't answer: in that case, say so in the night log. The coordinator tells you when each thread has finished or stopped; write the night log once all of them have. Don't call a step done before its CI is green. A thread still failing after 3 attempts stops and explains exactly what fails and why. A step at a Codex checkpoint ends as the project instructions say: Codex asked on the pull request, its findings handled, and the filled-in prompt for the review by hand; the other thread goes on.

Limits:
- Never a third step. The two pull requests must not change the same files.
- If usage runs short, finish one step properly rather than leave two half done.
- Deadline 06:30 Beirut time: after it, start nothing new. Finish or safely stop, push, and report. If you were paused by a usage limit and resume after 06:30, do only that.

When a pull request is ready, prepare it for the verdicts. Then end the night with one comment in the night log. Both as docs/morning-brief.md says, in plain language, with the numbers, the order to merge and which pull requests need Codex. The 09:35 brief is another task: don't write it.
```
