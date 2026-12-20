# Second-AI review (Codex)

**Why:** Claude writes the code and Claude's reviewer agents check it. They share the same blind spots. A different AI (usually Codex, run by Nadim or Khaled) reviews at the important steps to catch what Claude missed. _(Nadim, 2026-12-02)_

## When: the 8 checkpoints
1. Technical design (`docs/architecture.md`), before any code.
2. Database schema and access rules (row-level security).
3. Sign-in and roles.
4. Any change to the booking, cutoff or time logic (dates, the same-week rule, the school calendar).
5. E-mails and scheduled jobs.
6. Google Calendar read/write.
7. Before the pilot (after `/ship-check`).
8. Before the launch (after `/ship-check`).

Claude Code stops at each one, says "Codex checkpoint", and waits.

## Codex setup (once per person)
- Codex reads `AGENTS.md`, not `CLAUDE.md`. `AGENTS.md` points it to the briefing and holds the **Code Review Rules** checklist, which Codex applies to every review, `/review` included.
- Install Supabase's two official skills for Codex, at user level (nothing is added to the repo): `npx skills add supabase/agent-skills -g -a codex -s '*' -y`. They land in `~/.agents/skills`. Nadim installed them on 2026-12-20; Khaled, run it once.
- For a checkpoint, choose the strongest model and the highest reasoning level Codex offers, and paste the full prompt below (not just `/review`).
- Not used on purpose: Codex's automatic review of every pull request (it uses the ChatGPT plan's limits on night-shift and Dependabot PRs), OpenAI's Codex plugin inside Claude Code (Claude would then choose what Codex looks at), and database or mail connectors (a reviewer only needs the code).

## How
1. Claude Code pushes the work to its branch (after Nadim's OK) and gives Nadim the branch name.
2. Nadim or Khaled opens Codex on that branch and pastes the prompt below, filling in the two brackets.
3. Save Codex's answer as `docs/reviews/YYYY-MM-DD-<topic>.md` (copy-paste is fine).
4. Back in Claude Code: "Codex review is in `docs/reviews/…`, go through it". Claude checks each finding in the code or with a test, fixes the real ones, and explains any it disagrees with. Nadim decides the disagreements.
5. Merge only after that.

## Prompt to paste in Codex
```
You are reviewing a school project: a web app where students (minors) of a school in Beirut book sessions with the school counselor. It was written mostly by another AI (Claude). Your job is to find what it missed. Don't praise. Don't change files or make branches; under a finding you may add a short suggested fix (a diff of the lines you would change).

Read first: CLAUDE.md, docs/rules.md, docs/v1-scope.md, docs/definition-of-done.md (and docs/architecture.md if it exists).

Review: [WHAT: e.g. "the database schema and its access rules"] on branch [BRANCH], compared with main.

Look for:
- logic errors and edge cases (dates and times in Asia/Beirut, the 2-day cutoff, the same-week rule, holidays, two students booking the same slot, double taps, retries);
- any booking rule that is only checked in the browser and not by the database/server;
- privacy and security: one student reading or changing another's data, non-school accounts getting in, secrets, storing more than the allowed data;
- structure: unnecessary complexity, duplicated logic, things that will be hard to maintain after the builders leave;
- missing tests for the risky parts.

Answer in this format:
1. Blocking issues: file:line, what goes wrong, a concrete scenario, suggested fix.
2. Should fix.
3. Questions about intent (where the docs are unclear).
4. What you checked and found fine.
Only report what you can point to in the code. Say "unsure" when you are.
