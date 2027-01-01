# Second-AI review (Codex)

**Why:** Claude writes the code and Claude's reviewer agents check it. They share the same blind spots. A different AI (usually Codex, run by Claude Code from the terminal of Nadim's or Khaled's PC) reviews at the important steps to catch what Claude missed. _(Nadim, 2026-12-02)_

## When: the 8 checkpoints
1. Technical design (`docs/architecture.md`), before any code.
2. Database schema and access rules (row-level security).
3. Sign-in and roles.
4. Any change to the booking, cutoff or time logic (dates, the same-week rule, the school calendar).
5. E-mails and scheduled jobs.
6. Google Calendar read/write.
7. Before the pilot (after `/ship-check`).
8. Before the launch (after `/ship-check`).

At each one Claude Code says "Codex checkpoint", runs the review itself (« How »), and builds nothing on that work before the findings are handled. A session in the cloud can't run it: it gives the filled-in prompt in the pull request and stops there. **Only that section waits**, with anything that needs its work; the others go on (Nadim, 2026-12-24, `docs/sections.md`).

## The model: always GPT-6.3 Astra, at High effort or more
_(Nadim, 2026-12-27.)_ Wherever the ChatGPT model can be chosen, take **GPT-6.3 Astra**, at **High**. **Extra High** only for the two reviews of the whole app, before the pilot and before the launch. **Never fast mode:** it uses up the plan's allowance much quicker. _(Effort and speed: Nadim, 2027-01-01.)_ If Codex no longer offers it, take the strongest model it has and tell Nadim.

| Where | Can we choose? | How |
|---|---|---|
| Codex app (by hand) | **Yes** | Under the box where you type: the model and reasoning control. If you see a « Power » slider, open **Advanced**. Pick GPT-6.3 Astra, then High; fast mode off. |
| Codex in a terminal | **Yes** | In the command (« How »). Or type `/model`, pick GPT-6.3 Astra, then High; `/fast off`. Needs version 0.177.1 or later. |
| `@codex review` on GitHub | **Not that we know** | OpenAI's pages show no such setting and don't say which model runs. If a choice ever appears in [the code review settings](https://chatgpt.com/settings/code-review), set it as above. |

- **Look at the control before pasting each checkpoint prompt.** Astra's own default effort is the lowest one (Light).
- **Don't count on naming a model inside the prompt.** OpenAI documents the control, the command and the settings file as ways to choose, never the prompt's text. After `@codex review`, it only documents what to focus on, so keep the model out of that comment.
- **Write the model and the effort at the top of each file in `docs/reviews/`,** as read on the control. For a GitHub review: « model not shown ».

Checked on 2026-12-27: OpenAI's pages on [models](https://learn.chatgpt.com/docs/models), [GitHub reviews](https://learn.chatgpt.com/docs/third-party/github) and [the app and its versions](https://help.openai.com/en/articles/20001275-agentic-tools-in-chatgpt), and [Codex's own model list](https://github.com/openai/codex/blob/main/codex-rs/models-manager/models.json).

## Codex setup (once per person)
- Codex reads `AGENTS.md`, not `CLAUDE.md`. `AGENTS.md` points it to the briefing and holds the **Code Review Rules** checklist, which Codex applies to every review, `/review` included.
- Install Supabase's two official skills for Codex, at user level (nothing is added to the repo): `npx skills add supabase/agent-skills -g -a codex -s '*' -y`. They land in `~/.agents/skills`. Nadim installed them on 2026-12-20; Khaled, run it once.
- **Run Codex in Local mode, on the project folder** (the Codex app's « Local », or `codex` in a terminal opened in the folder), not Cloud mode. Cloud mode needs a GitHub sign-in; Local mode reads the code already on the PC, so it works with any Codex account. If Codex still asks to sign in to GitHub, say no. _(Nadim, 2026-12-21)_
- For a checkpoint, set the model and the effort (above), and paste the full prompt below (not just `/review`).
- Not used on purpose: Codex's **automatic** review of every pull request (it uses the ChatGPT plan's limits on night-shift and Dependabot PRs; we ask for one when needed, see below), OpenAI's Codex plugin inside Claude Code (it needs a computer signed in to Codex, and the night shifts run in the cloud), and database or mail connectors (a reviewer only needs the code).

## Codex on GitHub (**TRIAL**, Nadim, 2026-12-26)
Codex reviews a pull request on GitHub. It answered for the first time on 2026-12-27 (PR #79), asked from Nadim's account. **While this section is marked TRIAL, its review comes on top of the one by hand (« How »), and doesn't replace it:** we are still comparing the two. Setup: `docs/khaled-night-shift.md`, part 2.

**For now, a review on GitHub never counts** (Nadim, 2026-12-30): not for closing a checkpoint, not for saying « Codex found nothing », not for merging. Every checkpoint is run on a PC (« How »). This holds until Khaled has tested the two cloud ways (PR #86: the ping and the set time). One is adopted only if it works well **and** its details show the best model at High effort or more (« The model »); Nadim decides then.

**Options Khaled found** for these reviews (his proposal, waiting for Nadim's answer): `docs/options-khaled-found.md`.

- **When:** at a checkpoint only, once CI is green and the reviewer agents have nothing blocking. The Claude that built the step asks, night shifts included.
- **Always with the full prompt** (Nadim, 2026-12-27): one comment on the pull request, made from « The prompt » below, GitHub version, every bracket filled in. Never a bare `@codex review` or a single sentence. The same prompt also goes in the pull request's description, by-hand version, while this is a trial.
- **One review.** Claude checks each finding in the code or with a test, corrects the real ones, says why it leaves the others, and saves the review and its answers in `docs/reviews/`. Codex never changes the code: the one that writes isn't the one that checks.
- **A second, only on the corrections,** if a blocking finding made Claude rewrite an important part, if a correction touches the database rules, sign-in or students' data, or if Claude isn't sure of it. Never a third: ask Nadim or Khaled.
- **No answer, or no usage left:** say so in the morning brief and wait. Never count it as a review.
- **Still by hand, in full,** on a PC (« How »): sign-in (checkpoint 3), before the pilot (7) and before the launch (8). GitHub reviews only report the most serious problems.

### Merging night work
Who says yes, and what to check before merging: `docs/morning-brief.md`.

**Once the trial is over, tests, small fixes and internal code merge by themselves,** after the same checks. Until then they need one yes. Everything else always needs its verdicts.

## How
_Claude Code does all of it, on Nadim's or Khaled's PC; no copy-paste between the two AIs (Nadim, 2027-01-01)._
1. Claude Code downloads the latest code (`git fetch`), checks out the branch in its own folder (a worktree, without `CLAUDE.local.md`) and checks that its last commit is the pull request's latest one, so Codex never reviews an old copy.
2. It fills in the prompt below (by-hand version), saves it in a temporary file, and runs Codex on it, in the background:
   ```
   codex exec --ignore-user-config -c 'approval_policy="never"' --web-search disabled -m gpt-6.3-astra --effort high -s workspace-write -C <folder> -o <answer file> - < <prompt file>
   ```
   `--ignore-user-config` leaves out that PC's own settings, fast mode included. On Windows, add `-c 'windows.sandbox="elevated"'`. Codex can write in that folder only, without the network.
   - **One review at a time:** the plan's allowance renews every 5 hours.
   - **An empty answer, or a usage limit, is not a review.** Wait for the allowance to renew and run it again; never buy credits.
3. It saves the answer, in full, as `docs/reviews/YYYY-MM-DD-<topic>.md`, with the model and the effort.
4. Claude checks each finding in the code or with a test, fixes the real ones, and explains any it disagrees with. Nadim decides the disagreements.
5. It runs the tests again, pushes, updates the pull request, and tells Nadim if all is good. **Nadim merges** (who says yes: `docs/morning-brief.md`).

## The prompt
One prompt for both ways, so that the answers can be compared. Only the « where » paragraph changes. Whoever fills it in replaces every [BRACKET]; the more precise « Look hardest at » is, the better the review. The repo is public: no real names in it.

**On GitHub,** the comment starts with this line, then an empty line, then the prompt:
```
@codex review for what the author missed, with the full instructions below.
```
Its « where » paragraph:
```
Review this pull request compared with main. Judge the code afresh: ignore earlier reviews of this same pull request, on this page or in docs/reviews/. Running local commands and tests (npm test) is fine and welcome.
```
**By hand,** its « where » paragraph:
```
Work offline, from this local folder only. The branch [BRANCH] is already checked out here. Do not use gh, do not fetch or push, do not switch branches, and do not sign in to GitHub. To see the change, run: git diff origin/main...HEAD (and git log origin/main..HEAD for the commits). Judge the code afresh: ignore earlier reviews of this same change in docs/reviews/. Running local commands and tests (npm test) is fine and welcome; only the network and GitHub are off-limits.
```
**The prompt:**
```
You are reviewing a school project: a web app where students (minors) of a school in Beirut book sessions with the school counselor. It was written mostly by another AI (Claude). Your job is to find what it missed. Don't praise. Don't change files or make branches; under a finding you may add a short suggested fix (a diff of the lines you would change).

[WHERE: the paragraph above, GitHub or by hand]

Read first: CLAUDE.md, docs/rules.md, docs/v1-scope.md, docs/definition-of-done.md (and docs/architecture.md if it exists).

Review: [WHAT: one sentence on what the change does, then its main files, the functions it replaces and its tests; the checkpoint numbers].

Left out on purpose: [what this step doesn't do yet, and any doc known to be out of date; or "nothing"].

Look hardest at: [the 3 to 5 risks of this change, as concrete situations: "an e-mail left for an appointment cancelled since", "two people acting on the same appointment"].

Look for:
- logic errors and edge cases (dates and times in Asia/Beirut, the 2-day cutoff, the same-week rule, holidays, two students booking the same slot, double taps, retries);
- any booking rule that is only checked in the browser and not by the database/server;
- privacy and security: one student reading or changing another's data, non-school accounts getting in, secrets, storing more than the allowed data;
- structure: unnecessary complexity, duplicated logic, things that will be hard to maintain after the builders leave;
- missing tests for the risky parts.

Report every finding, not only the most serious ones, in this format:
1. Blocking issues: file:line, what goes wrong, a concrete scenario, suggested fix.
2. Should fix.
3. Questions about intent (where the docs are unclear).
4. What you checked and found fine.
Only report what you can point to in the code. Say "unsure" when you are.
