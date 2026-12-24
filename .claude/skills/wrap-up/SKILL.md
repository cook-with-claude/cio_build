---
name: wrap-up
description: End a work session on the CIO booking app. Updates STATUS, the session log and the decisions log, checks for drift, and prepares the commit.
disable-model-invocation: true
---

End of session. The goal: the next session (yours or Khaled's) starts without anyone re-explaining anything.

**Section work that isn't merged yet** (`docs/sections.md`, rule 5): put the report in the pull request's description, skip steps 2 and 4, and leave `docs/STATUS.md` and `docs/session-log.md` alone. In a merge session, copy the merged pull requests' plans and reports into them.

1. **What happened:** go through this conversation and `git log` / `git diff` since the session started. List what was built, what was decided (by Nadim, the counselor or the school), what broke, what's left.
2. **`docs/session-log.md`:** add an entry at the top using the template at the bottom of the file. Short and factual. Name the files touched.
3. **`docs/decisions.md`:** add only real decisions, with the date and who made them, and what they replace. Your own proposals don't go here.
4. **`docs/STATUS.md`:** rewrite it so it's true now: milestone, next tasks in order (the first one ready to start), blockers. Keep it to one screen. Update the date.
5. **`docs/roadmap.md`:** mark milestone progress; add any "remind me later" idea to Parked, with its date and the milestone where it should come back.
6. **Drift check:** does anything in `CLAUDE.md`, `docs/v1-scope.md` or `docs/rules.md` no longer match what was decided or built? Update them to match what Nadim decided this session. Changes that are only your own idea: list them as [PROPOSAL] in the final summary, without editing or waiting.
7. **Codex checkpoints:** list any checkpoint reached this session that still has no review in `docs/reviews/`, and put it at the top of STATUS's next tasks.
8. **Public-repo check:** no real names, emails, school data or secrets in the files changed this session.
9. **Commit:** commit the docs on the current feature branch (or a `docs/…` branch if on `main`) with one clear message, push, and merge once CI is green.

Finish with 3 lines for Nadim: what we did, what's next, what we're waiting for.
