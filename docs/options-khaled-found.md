# The options Khaled found: Codex reviews

_Khaled's proposal, 2026-12-28. **Waiting for Nadim's answer: nothing here is decided, except the test of option 4 (Q2), and nothing is set up.** The rules in force stay those of `docs/codex-review.md`._

**For Claude Code:** when Nadim asks for « the options Khaled found », show him this page in short: the problem, the three options, Khaled's plan, then the questions one at a time. His answers go to `docs/decisions.md`, then this page is updated or removed.

## The problem
- **On GitHub, nobody can choose Codex's model.** OpenAI's page on [`@codex review`](https://learn.chatgpt.com/docs/third-party/github) shows no such setting, doesn't say which model runs, and says only the most serious problems are reported (P0 and P1).
- **Yet it could replace the review by hand at 5 of the 8 checkpoints** (1, 2, 4, 5 and 6) once the trial ends. Only 3, 7 and 8 are sure to stay by hand.
- **First comparison, PR #79:** on GitHub, no finding. By hand, with GPT-6.3 Astra at High: nothing blocking, but 3 things to correct and 2 questions, all real (`docs/reviews/2026-12-28-action-emails-by-hand.md`). GitHub was asked twice: with one sentence, then with the full prompt, on the same commit as the review by hand (`aff1f60`). It answered « no major issues » both times. **One case isn't proof:** none of the 3 things to correct was blocking, so GitHub may have left them out because it only reports the most serious problems.
- **Second comparison, PR #73 (2026-12-28):** by hand (GPT-6.3 Astra, extra high), 8 blocking points, 16 to correct and 2 questions. On GitHub, 2 findings, both real: one the review by hand had too, **and one nobody else had found.** Not a fair race: GitHub read the version already corrected (`docs/reviews/2026-12-28-live-data-github.md`). So far: the review by hand goes deeper, and the one on GitHub can still add something.

## The options

| | Choose the model? | Cost | Computer off? | Verdict |
|---|---|---|---|---|
| **1. Today's way:** `@codex review` with the full prompt, plus the review by hand | By hand only | The subscription | No, for the one by hand | Keep for now |
| **2. A GitHub Action** (`openai/codex-action`) | Yes | An API key, billed at each use | Yes | Doesn't suit us |
| **3. A ChatGPT task started by a pull request** | Not confirmed | Khaled's subscription | Not confirmed | Made precise in 4 |
| **4. Option 3 made precise (Claude's ping, flagged pull requests only), with the same task at a set time as a backup** (Nadim, 2026-12-28) | To check first | Khaled's subscription | Yes, to prove | **To test first, both:** `docs/test-scheduled-codex.md` |

**Fallback,** if 4 fails: a full review by hand at every checkpoint, with the best model.

### Option 2: why not
[The action](https://github.com/openai/codex-action) lets us choose the model and the effort, but it needs an OpenAI API account, paid on top of the subscription. Using a ChatGPT login instead is ruled out: OpenAI says [not to do it for a public repository](https://learn.chatgpt.com/docs/auth/ci-cd-auth), and ours is public.

### Option 3: how it would work
**It starts on an event, not at a set time.** Someone writes a comment such as `/deep-review` on a pull request, and ChatGPT starts a full review, with nothing to paste. Only Claude's night shifts and the morning brief run on the clock. OpenAI says one task [can't have both an event and a timetable](https://learn.chatgpt.com/docs/automations). The event suits us better: a night shift doesn't always finish at the same time.

#### Limitations
**Not tested yet. Only a test can tell:**
- Can we choose Astra at Extra High? The page says so for the computer app, not for tasks on the web.
- Can it post its review on GitHub with nobody there to approve? OpenAI says that writing outside ChatGPT [may need an approval](https://help.openai.com/en/articles/10291617), and the task then waits for it.
- Can it run the project's tests?
- Is it as good as the review by hand?
- Can it start on `/deep-review` only? OpenAI's pages mention filters by kind of activity, pull request, author, title or label, not by the words of a comment. Every comment might start a run that then has to stop by itself.
- Does it run with the computer off? The pages don't say it clearly.

**Known limits:**
- **It could loop.** If it started on new commits, Claude's correction would start another review, and so on. So only a `/deep-review` comment may start it, never a commit or one of Claude's replies. Filtering by author isn't enough: auto-fix (below) replies from the account of the person using it.
- **The repository is public, and anyone can comment.** So it only watches pull requests with a label we choose.
- **Khaled's Plus plan:** [5 active tasks; 30 runs an hour and 720 a day](https://help.openai.com/en/articles/10291617), all these tasks together. Runs also use up the plan's normal usage. Events close together may be combined into one run.
- **It comes on top of the review by hand,** and replaces nothing until Nadim and Khaled decide otherwise.
- **It only reports.** It never changes code, approves or merges.
- The rule of `docs/codex-review.md` stays: one review, a second only on important corrections, never a third.

#### How the findings get back to Claude
- **Plan A, GitHub:** ChatGPT posts its review on the pull request, and Claude reads it there. Claude Code's [auto-fix](https://code.claude.com/docs/en/claude-code-on-the-web) can watch a pull request: it reacts to new review comments and failed checks, pushes the corrections it is sure of, and asks first when a comment is unclear or touches the architecture. It needs the Claude GitHub App on the repository (not checked).
- **Plan B, a private Slack channel. Plan C, a shared document or a Linear issue.** Only if posting on GitHub fails. Both need a change to our « no connectors » rule, and posting with nobody there is untested there too.
- **Without auto-fix, a possible timetable** (an idea, not created): 00:00 Nadim's night shift, 05:00 Khaled's, 08:30 a new Claude task that collects the reviews, checks each finding and corrects the real ones, 09:35 the morning brief, which still builds nothing.

## Khaled's plan
1. Keep option 1 for now, with the review by hand **at all 8 checkpoints, even after the trial.**
2. Meanwhile, Khaled tests option 4 on PR #79 (`docs/test-scheduled-codex.md`).
3. If it works, Nadim and Khaled compare it with the review by hand, then decide. If it fails: the fallback.

## Questions for Nadim
- **Q1. Keep the review by hand at all 8 checkpoints, even once the trial ends?** Khaled proposes: yes.
- **Q2. May Khaled test option 3 on PR #79? Answered by Nadim on 2026-12-28:** test option 4 instead, on PR #79. One more review than « never a third », for the test only.
- **Q3. If ChatGPT can't post on GitHub by itself, may we use a connector (Slack, a document or Linear)?** Only to answer if that happens.

The Codex review of PR #79 has questions of its own for Nadim, on the e-mails: they are at the end of `docs/reviews/2026-12-28-action-emails-by-hand.md`.

_Pages read on 2026-12-28, through a fetch tool._
