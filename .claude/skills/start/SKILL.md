---
name: start
description: Start a work session on the CIO booking app. Reads the current status and tells Nadim where we are and what to do next.
disable-model-invocation: true
---

Start of a work session. Don't change any file in this step.

1. Read `docs/STATUS.md`, then the newest entry of `docs/session-log.md`.
2. Check the repo: `git status`, `git branch --show-current`, `git log --oneline -10`. Note uncommitted work, the current branch, and whether `main` is behind GitHub (`git fetch`).
3. Look for drift: does anything in STATUS contradict the code or the git history (a task marked next that is already done, a branch that no longer exists)? Has an Open item in `docs/v1-scope.md` been answered in `docs/decisions.md`?
4. Check the roadmap's Parked list in `docs/roadmap.md`: is any idea due at the current milestone? If so, remind Nadim.

If the person is Khaled and `docs/STATUS.md` has a « Khaled: start here » part, tell him that first.

Then tell Nadim, in plain language and short:
- **Where we are:** milestone and last session's result (2–3 lines).
- **Waiting on the school:** blockers still open.
- **Proposed next task:** one task, why it's next, roughly how big it is. If he gave a task in $ARGUMENTS, use that instead and say how it fits.
- **Anything off:** uncommitted work, drift, failing CI.

If Nadim gave a task in $ARGUMENTS, start it right away (for a feature, use `/feature`). Otherwise end with the proposed next task, so he can start it with one word.
