---
name: wrap-up
description: End a work session on the CIO booking app. Updates STATUS, the session log and the decisions log, checks for drift, and prepares the commit.
disable-model-invocation: true
---

The next session, Nadim's or Khaled's, should start without anyone re-explaining anything.

**Section work not merged yet:** put the report in the pull request's description, and leave `docs/STATUS.md` and `docs/session-log.md` alone (`docs/sections.md`, rule 5). The rest is for a merge session:

1. `docs/session-log.md`: a short entry at the top, from the template at the bottom, with the merged pull requests' reports.
2. `docs/STATUS.md`: rewrite it so it is true now, on one screen: the milestone, each section's state and next step, any Codex checkpoint still without a review, the blockers. Finished work goes to the log, not here.
3. `docs/decisions.md`: only what Nadim, the counselor or the school decided, with the date and what it replaces.
4. `docs/roadmap.md`: milestone progress, and "remind me later" ideas in Parked.
5. Correct anything in `CLAUDE.md`, `docs/rules.md` or `docs/v1-scope.md` that those decisions made false. Your own ideas are [PROPOSAL]s in the summary.
6. Check that no real name, e-mail or secret is in the files changed, then commit, push and open the pull request.

Finish with 3 lines for Nadim: what we did, what's next, what we're waiting for.
