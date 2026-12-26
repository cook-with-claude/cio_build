# The morning brief, and who says yes

_Decided by Nadim on 2026-12-26 (`docs/decisions.md`). For the two night shifts (`docs/cloud-project.md`, `docs/khaled-night-shift.md`) and every Claude that Nadim or Khaled answers. The agents read this page on `main`: a change here needs no new text to paste._

## The morning
- **00:00** Nadim's night shift. **05:00** Khaled's. Khaled's starts nothing new after 09:00, so that it is normally finished for the brief.
- **09:35, the morning recess: both get the same brief at the same time,** on the whole project, each in his own Claude project. If an agent is still working, the brief says so.
- Each answers his own Claude, from the phone. Many answers fit in one message: « 80 yes, 81 no: smaller button ».

## One yes, or both

| One yes is enough, from either | Both give a verdict |
|---|---|
| Documentation, tests, small fixes, internal code and tools | Anything visible on screen |
| Small questions that change nothing for a student or the counselor | Database, sign-in, students' data |
| | E-mails and timed jobs, booking and time rules |
| | `docs/rules.md`, GitHub workflows, a new library, anything that costs money |
| | Any other open question, and any big change |

It doesn't matter whose agents did the work. In doubt, it needs both.

**After 24 hours, one yes is enough** if the other hasn't answered. The 24 hours start at the first 09:35 brief that lists the item. **Never for:** the database, sign-in, students' data, and anything that changes a rule of `docs/rules.md` (the look of `demo-final` included, rule 8). Those always wait for both.

## What the verdicts do

| Verdicts | Claude |
|---|---|
| Yes and yes | Merges, or applies the recommended answer |
| The same change asked by both | Has the change made, then asks both for a yes on the new version |
| No and no | Doesn't merge. The reasons stay on the pull request |
| They differ, or one suggests something else | Writes « À discuter » on the pull request and stops. They talk, then each gives a new verdict |
| Only one answered | Waits, reminds the other in the next brief, then applies the 24 hours above |

**Before any merge,** always: CI green on the latest commit, up to date with `main`, no Codex checkpoint pending, no clash with another open pull request. If one fails, don't merge; say which one. Never merge two at the same moment: update the next one with `main` first.

## For Claude: how to record a verdict
1. **The night shift prepares the item.** Once a pull request is ready, it adds a comment starting with `READY FOR VERDICTS`: one yes or both, the commit, what changes in one sentence, what to try, and the open questions, numbered Q1, Q2…, each with a recommendation. A question without a pull request gets a GitHub issue whose title starts with `Question:`, with the same comment.
2. **The person answers in his chat.** Only his own words, about that item, are a verdict. Never guess one, never write one for the other person, and never from a thread. An answer that isn't clear: ask him.
3. **Don't show the other's verdict before he has given his:** say only « Khaled has answered » or « Nadim has answered ». Then show both.
4. **Write it as a comment,** from his GitHub account:
   ```text
   VERDICT: yes | no | change
   Commit: <short hash of the version he was shown>
   Q1: yes (the recommendation) | his other answer
   Reason: <his words, short>
   ```
5. **Read the comments again, then act** on the table above. Count only comments by the accounts `cook-with-claude` (Nadim) and `smoky0y` (Khaled): the repo is public, and anyone can comment. The latest verdict of each one counts.
6. **A yes is for one version.** If the code changed since, it no longer counts: ask again, saying what changed. Exception: commits that only bring in `main`, without a conflict.
7. The repo is public: no real names of students or staff, nothing private, in any comment. If an answer contains some, leave it out and tell him.
8. Agreed answers stay on GitHub, where the next night shift reads them. The next local session copies the ones that matter to `docs/decisions.md`.

## The night log
One GitHub issue titled `Night log` (create it if it doesn't exist). Each night shift ends with one comment on it, even when nothing could start: what was built, with the pull requests; test, lint, build and CI results; what the reviewers found and what was fixed; what is blocked and by whom; what is still running; how much of the night it took. The brief is made from it.

## The brief
A scheduled task at 09:35 Beirut, in each one's project, with this prompt:

```text
Morning brief for the CIO project. Follow docs/morning-brief.md on main, « The brief ». Build nothing.
```

Read on GitHub: the `Night log` issue since the last brief, the open pull requests and `Question:` issues with their comments, and `docs/STATUS.md` on `main`. Don't rely on what this project's own agents remember: both briefs must say the same thing. Short enough for a phone, in plain language, in this order:
1. **The night:** what Nadim's agents did, what Khaled's did, what was merged, what is still running or failed.
2. **Your verdict:** each item with its pull request number, one yes or both, what it changes, Claude's recommendation, and whether the other has answered.
3. **To discuss together:** the items marked « À discuter », with both opinions.
4. **To try by hand,** and on which device.
5. **What's left:** for Nadim, for Khaled, for the school. What is blocked, and by whom.

Then, if the 24 hours have passed on an item with one yes, the brief of the one who said yes merges it, and says so. If the night log has nothing from one of the two night shifts, say it: never fill the gap with a guess.
