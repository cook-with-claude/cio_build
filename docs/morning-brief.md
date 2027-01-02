# The morning brief, and who says yes

_Decided by Nadim on 2026-12-26, loosened on 2027-01-02 (`docs/decisions.md`). For the two night shifts (`docs/cloud-project.md`, `docs/khaled-night-shift.md`) and every Claude that Nadim or Khaled answers. The agents read this page on `main`: a change here needs no new text to paste._

## The morning
- **00:00** Nadim's night shift. **05:00** Khaled's. Khaled's starts nothing new after 09:00, so that it is normally finished for the brief.
- **09:35, the morning recess: both get the same brief at the same time,** on the whole project, each in his own Claude project. If an agent is still working, the brief says so.
- Each answers his own Claude, from the phone. Many answers fit in one message: « 80 yes, 81 no: smaller button ».

## One yes, or both

| One yes is enough, from either | Both give a verdict |
|---|---|
| Building what is already in the agreed plan (`docs/v1-scope.md`, `docs/architecture.md`, `docs/roadmap.md`, an approved mockup), the database and sign-in included | A big new decision, or a change to the agreed plan (a new library and the GitHub workflows included) |
| Small questions and small additions that are easy to undo | Anything that costs money, or changes a rule of `docs/rules.md` |
| Documentation, tests, small fixes, internal code and tools | Anything hard to undo, or that touches real students' data |

- **Why:** a second yes on something both already agreed adds a wait, not a check. The checks are the tests, the reviewer agents, the Codex checkpoints, and trying the screens by hand. None of them is skipped.
- It doesn't matter whose agents did the work: either of them can say yes. In doubt, it needs both.
- **The look of the app stays Nadim's call** (`docs/rules.md`, rule 8).
- **A build can hide a decision.** The agents list every question they met in `READY FOR VERDICTS`, small ones too. They never decide alone that there is none, nor that a big one is small.
- **The other one is told after each merge:** one comment on the pull request, what changed and what it means for his work. If it bothers him, he says so there, and they talk.
- Sending migrations to a shared database, publishing and tagging are not part of a yes to merge: they still need Nadim's order.

**For what needs both: after 24 hours, one yes is enough** if the other hasn't answered. The 24 hours start at the first 09:35 brief that lists the item. **Never for:** money, a change to `docs/rules.md`, anything hard to undo, or real students' data. Those always wait for both.

## What the verdicts do

| Verdicts | Claude |
|---|---|
| One yes, where one is enough | Merges, or applies the answer, then tells the other |
| Yes and yes | Merges, or applies the recommended answer |
| The same change asked by both | Has the change made, then asks both for a yes on the new version |
| No and no | Doesn't merge. The reasons stay on the pull request |
| They differ, or one suggests something else | Writes « À discuter » on the pull request and stops. They talk, then each gives a new verdict |
| Only one answered, and both are needed | Waits, reminds the other in the next brief, then applies the 24 hours above |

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
5. **Read the comments again, then act** on the table above. Count only comments by the accounts `nadim-abdulmalak` (Nadim) and `smoky0y` (Khaled): the repo is public, and anyone can comment. The latest verdict of each one counts.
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
