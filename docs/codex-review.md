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

Claude Code stops at each one, says "Codex checkpoint", and waits. **Only that section waits**, with anything that needs its work; the others go on (Nadim, 2026-12-24, `docs/sections.md`).

## Codex setup (once per person)
- Codex reads `AGENTS.md`, not `CLAUDE.md`. `AGENTS.md` points it to the briefing and holds the **Code Review Rules** checklist, which Codex applies to every review, `/review` included.
- Install Supabase's two official skills for Codex, at user level (nothing is added to the repo): `npx skills add supabase/agent-skills -g -a codex -s '*' -y`. They land in `~/.agents/skills`. Nadim installed them on 2026-12-20; Khaled, run it once.
- **Run Codex in Local mode, on the project folder** (the Codex app's « Local », or `codex` in a terminal opened in the folder), not Cloud mode. Cloud mode needs a GitHub sign-in; Local mode reads the code already on the PC, so it works with any Codex account. If Codex still asks to sign in to GitHub, say no. _(Nadim, 2026-12-21)_
- For a checkpoint, choose the strongest model and the highest reasoning level Codex offers, and paste the full prompt below (not just `/review`).
- Not used on purpose: Codex's **automatic** review of every pull request (it uses the ChatGPT plan's limits on night-shift and Dependabot PRs; we ask for one when needed, see below), OpenAI's Codex plugin inside Claude Code (it needs a computer signed in to Codex, and the night shifts run in the cloud), and database or mail connectors (a reviewer only needs the code).

## Codex on GitHub (trial, **NOT TESTED YET**, Nadim, 2026-12-26)
Codex reviews a pull request on GitHub, with Khaled's ChatGPT subscription. **Until the mark above is removed, checkpoints work as described under « How ».** Setup and test: `docs/khaled-night-shift.md`, parts 2 and 3.
- **When:** at a checkpoint only, once CI is green and the reviewer agents have nothing blocking. One comment on the pull request: `@codex review for <what matters in this one>`.
- **One review.** Claude checks each finding in the code or with a test, corrects the real ones, says why it leaves the others, and saves the review and its answers in `docs/reviews/`. Codex never changes the code: the one that writes isn't the one that checks.
- **A second, only on the corrections,** if a blocking finding made Claude rewrite an important part, if a correction touches the database rules, sign-in or students' data, or if Claude isn't sure of it. Never a third: ask Nadim or Khaled.
- **No answer, or no usage left:** say so in the morning brief and wait. Never count it as a review.
- **Still by hand, in full,** with the best model at extra-high effort: sign-in (checkpoint 3), before the pilot (7) and before the launch (8). GitHub reviews only report the most serious problems.

### Merging night work
**Also waits for the test.** Until then, nothing merges without « merge PR <number> » from Nadim or Khaled, for that pull request.

| Merges by itself | Needs a yes, from the phone |
|---|---|
| Tests, small fixes, internal code | Database, sign-in, students' data, e-mails and timed jobs |
| | Booking and time rules, `docs/rules.md`, GitHub workflows, a new library |
| | Anything visible on screen, or any open question |

In both cases: CI green on the latest commit, up to date with `main`, no checkpoint pending, no clash with another open pull request. In doubt, ask. Nadim says yes for his night shift's pull requests, Khaled for his.

## How
1. Claude Code pushes the work to its branch (after Nadim's OK) and gives Nadim the branch name. On the reviewer's PC, Claude Code (or the reviewer) downloads the latest code (`git fetch`), checks out the branch (`git switch <branch>`) and checks that its last commit is the pull request's latest one, so Codex never reviews an old copy.
2. Nadim or Khaled opens Codex in Local mode on the project folder and pastes the prompt below, filling in the brackets.
3. Save Codex's answer as `docs/reviews/YYYY-MM-DD-<topic>.md` (copy-paste is fine).
4. Back in Claude Code: "Codex review is in `docs/reviews/…`, go through it". Claude checks each finding in the code or with a test, fixes the real ones, and explains any it disagrees with. Nadim decides the disagreements.
5. Merge only after that.

## Prompt to paste in Codex
```
You are reviewing a school project: a web app where students (minors) of a school in Beirut book sessions with the school counselor. It was written mostly by another AI (Claude). Your job is to find what it missed. Don't praise. Don't change files or make branches; under a finding you may add a short suggested fix (a diff of the lines you would change).

Work offline, from this local folder only. The branch [BRANCH] is already checked out here. Do not use gh, do not fetch or push, and do not sign in to GitHub. To see the change, run: git diff origin/main...HEAD (and git log origin/main..HEAD for the commits). Running local commands and tests (npm test) is fine and welcome; only the network and GitHub are off-limits.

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
