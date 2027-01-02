# Khaled: set up your night shift

_Written for Khaled on 2026-12-26, at Nadim's request. Once it all works, his part of `docs/STATUS.md` (« Khaled: start here ») is removed; the texts stay here, so they are versioned._

**For the Claude Code session helping Khaled:** guide him one step at a time, in plain language, and wait for his « done » before the next. You can't click in his accounts: he does. If a screen doesn't match this page, ask him what he sees; don't guess. Nothing here asks him to paste a password or a key anywhere: if a screen does, stop.

## Why it's worth it
- **While you sleep, Claude builds one step of your section** (the counselor screens), tests it, has it reviewed and opens a pull request.
- **At 09:35 you and Nadim get the same brief on your phones,** on the whole project: his agents' work and yours. You answer there. What is already in the plan needs one yes, from either of you; big new decisions need both (`docs/morning-brief.md`).
- **Less copy-paste:** Codex reviews on GitHub, and Claude reads the answer by itself.
- **What stays yours:** decisions, and trying the app by hand from time to time, on a real phone and a laptop. The cloud agents run the automated tests and click through the app in a browser; only a person can say if it feels right for the counselor.

Nadim's night shift starts at 00:00 and builds the student screens, jobs and e-mails. Yours starts at 05:00 and builds the counselor screens. The gap keeps the Codex reviews in separate 5-hour windows.

## Today, in this order
1. Part 1, the Claude project (below).
2. Part 2, Codex on GitHub.
3. **Correct PR #73:** the list is at the end of `docs/reviews/2026-12-26-live-data.md`. The counselor screens can't start before it is merged. Until then, your night shift only writes a short « nothing to build » note in the night log: that is normal.
4. Part 3, the Codex test, on PR #73 once corrected.

## Part 1: the Claude project
1. Open [claude.ai/code](https://claude.ai/code) in your browser, signed in to **your** Claude account.
2. In the left bar: **Projects** › **New project**.
   - **Name:** `CIO nights` (or what you like).
   - **Repository:** `nadim-abdulmalak/cio_build`. If it isn't in the list, connect GitHub with your own account (`smoky0y`). If GitHub asks for the owner's approval, tell Nadim: the repo belongs to his account.
   - **Project coordinator:** leave it **on**. The coordinator hands out the work; the « threads » do it.
   - Upload no files. **Create project.**
3. **Project settings › General:** coordinator **Opus 5.6**; threads **Opus 5.6**, effort **high**. Turn on « Continue threads automatically when usage limits reset » if you see it.
4. [Plugins](https://claude.ai/customize/plugins), as Nadim has them. The threads load them by themselves:
   - **on:** `security-guidance` (warns about risky code), `context7` (current documentation), `playwright` (drives a browser, so the agents can click through the app);
   - **off:** `superpowers`. It wants a design approved before building, and nobody is there at night to approve one.
5. [Connectors](https://claude.ai/customize/connectors): turn off the personal ones (Gmail, Calendar, Drive…). The night shift doesn't need them.
6. In the project's conversation, paste the whole **message below**, in one go. The coordinator saves the instructions and creates the two tasks: the night shift (05:00) and the brief (09:35).
7. **Check:** it answers that all three are done and gives the next runs, 05:00 and 09:35 Beirut. Look yourself too: the instructions are in the project's settings, the tasks in [claude.ai/code/routines](https://claude.ai/code/routines). If it couldn't do one of them, paste that part there by hand.

**No « Projects » in the left bar?** They are being rolled out little by little. Join the [waitlist](https://claude.com/form/projects), and meanwhile: [claude.ai/code/routines](https://claude.ai/code/routines) › **New task**, schedule every day at 05:00, this repository, model Opus 5.6, and as its prompt both texts below, one after the other, with this line on top: « There is no coordinator here: build the step yourself. » Remove the connectors it lists. Then a second task at 09:35 with the brief's prompt.

**Already set up before the 09:35 brief existed (2026-12-26)?** Paste this instead:
```text
Please do three things from the repository's main branch, then confirm each one and tell me when each task runs next.

1. Replace this project's instructions with the text under « INSTRUCTIONS START » in docs/khaled-night-shift.md, word for word.
2. Replace the prompt of my 05:00 night shift task with the text between NIGHT PROMPT START and NIGHT PROMPT END in the same file, word for word. Keep its time.
3. Create a second scheduled task, every day at 09:35, Beirut time (cron 35 9 * * *, time zone Asia/Beirut), with the prompt in docs/morning-brief.md, « The brief ».

If you can't do one of them, tell me exactly where to click.
```

### The message to paste
````text
Please do three things, then confirm each one and tell me when each task runs next.

1. Save the text between INSTRUCTIONS START and INSTRUCTIONS END as this project's instructions, word for word.
2. Create a scheduled task that runs every day at 05:00, Beirut time (cron 0 5 * * *, time zone Asia/Beirut, so that it follows summer time) with the text between NIGHT PROMPT START and NIGHT PROMPT END as its prompt, word for word.
3. Create a second scheduled task that runs every day at 09:35, Beirut time (cron 35 9 * * *, time zone Asia/Beirut) with this prompt: « Morning brief for the CIO project. Follow docs/morning-brief.md on main, « The brief ». Build nothing. »

If you can't do one of them, tell me exactly where to click to do it myself.

INSTRUCTIONS START
Goal: build the counselor's side of V1 of the CIO booking app, in nadim-abdulmalak/cio_build: section [B] of docs/sections.md, step by step.

A thread builds one step and ends with one pull request, its title starting with [B]. Start from CLAUDE.md, docs/STATUS.md, docs/sections.md, docs/counselor-screens.md and the open pull requests (Khaled and Nadim also code themselves, and Nadim has his own night shift at 00:00), then follow the /feature skill (.claude/skills/feature/SKILL.md). Use Node 24. How to get there is yours to decide, within the limits below.

Done means: docs/definition-of-done.md is met with evidence, the reviewer agents that apply have nothing blocking left, CI is green, and the pull request's description holds the plan and the report. On every changed screen, the qa-tester agent clicks through the app in a real browser, phone and laptop sizes (.claude/agents/qa-tester.md says which browser to use here); if no browser works, say so in the report instead of claiming it. Commit and push work in progress regularly.

Limits (these override CLAUDE.md for cloud threads):
- Only section [B]. The six rules of docs/sections.md always apply. The coordinator hands out the step and writes the report; it doesn't build. A step that needs a shared file stops and says so: that is a separate [0] pull request, merged first.
- Never deploy, tag, force-push or delete branches. Merging and Khaled's answers: only as docs/morning-brief.md says (who must say yes, how a verdict is recorded, what to check first). If a condition fails, don't merge; say which one.
- Codex: only as docs/codex-review.md, « Codex on GitHub », says. Always ask with its full prompt. While that section is marked TRIAL, also give the branch name and the filled-in prompt for the review by hand, and wait for it.
- Supabase: build and test on a local database inside the thread (supabase start). Never write to any hosted project: no migrations, no data changes, no creating, pausing or deleting. Fake data only.
- Never run the « Send to cio-dev » GitHub workflow, and never change .github/workflows/ or GitHub environments without saying so in the pull request's title.
- Don't use connectors (Gmail, Calendar, Drive, Netlify, Vercel...). Never read or edit .env files.
- The repo is public: no real names, e-mails, school data or secrets in code, commits, comments or pull requests.
- Build only what docs/v1-scope.md allows. Mark your own ideas [PROPOSAL]. Any screen must match demo-final; a new look waits for Nadim's approval. Nothing may add work for the counselor.
- Never change docs/STATUS.md or docs/session-log.md. Never touch docs/decisions.md.

If something is missing (a decision, an access, a tool the proof needs), say exactly what and stop. Don't guess it or work around it.

Explain in plain language. Finish with what was built, the test/lint/build results, what Khaled should click, and what is blocked.
INSTRUCTIONS END

NIGHT PROMPT START
Night shift for the counselor screens. You plan the night: you choose the step and write the night log, you don't build. You can't start threads yourself; the project's coordinator (the project chat) does it for you.

Goal: by the morning, one finished step of section [B], in a pull request ready for verdicts, and one clear entry in the night log.

Choosing the step, from docs/sections.md, docs/STATUS.md on main and the open pull requests:
- Take the next [B] step, one a night. Never another section.
- Build nothing if [0] isn't finished (its step 3 is PR #73), if a [B] pull request is already open, if Khaled is on it, if three feature pull requests are open, or if the step needs unmerged work, an answer, a look Nadim hasn't approved, or a second open database pull request. Then finish what an open [B] pull request still needs (failing checks, review findings), or say in the night log what is waiting for whom, and stop.

Ask the project's coordinator, in one message, to start one thread for it, with the section and the step; the project instructions say the rest. Never build it yourself, even if the coordinator doesn't answer: in that case, say so in the night log. The coordinator tells you when the thread has finished or stopped; write the night log then.

Don't call the step done before its CI is green. After 3 failed attempts, stop and explain exactly what fails and why.

Limits:
- If usage runs short, stop properly rather than leave half a step: push, and say where it stands.
- Deadline 09:00 Beirut time: after it, start nothing new, so that the 09:35 brief is complete. If you were paused by a usage limit and resume later, only finish or safely stop, push, and report.

When a pull request is ready, prepare it for the verdicts. Then end the night with one comment in the night log. Both as docs/morning-brief.md says, in plain language. The 09:35 brief is another task: don't write it.
NIGHT PROMPT END
````

## Part 2: Codex on GitHub
It uses your ChatGPT subscription (Plus or higher), no API key. Never copy your Codex sign-in file (`auth.json`) into the repo or the cloud: OpenAI says not to for a public repo.

1. Signed in to ChatGPT, open [Codex's code review settings](https://chatgpt.com/settings/code-review) and connect GitHub with your account (`smoky0y`) if it asks. Give it **only** `nadim-abdulmalak/cio_build`.
2. **GitHub may say that the owner must approve or install it:** the repo belongs to Nadim's account. Send him the link GitHub shows; he approves for this repo only.
3. Choose the repo and leave **Automatic review off.** We ask for a review only when a pull request needs one, to save your usage.
4. **Model:** look for a model or effort choice. If there is one: **GPT-6.3 Astra, High effort, not fast**. If there is none, tell Nadim: OpenAI's pages show no such setting and don't say which model it uses (`docs/codex-review.md`, « The model »).

## Part 3: the Codex test
Codex on GitHub answered for the first time on 2026-12-27, on PR #79. What is left is to know how good it is.
1. Once PR #73 is corrected and pushed, tell your Claude: « Ask Codex on PR #73 ». It writes the comment with the full prompt of `docs/codex-review.md`, « The prompt ».
2. When Codex has answered: « Codex answered on PR #73, go through it ». Claude checks each finding, and corrects the real ones.
3. Tell Nadim how much of your usage it took (Codex settings › usage), and which model it used if the page says so. When the reviews on GitHub and by hand have been compared, Nadim decides whether the « TRIAL » mark in `docs/codex-review.md` comes off.
