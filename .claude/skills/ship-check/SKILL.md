---
name: ship-check
description: Production gate for the CIO booking app. Run before any deploy to production, before the pilot, and before the launch. Gives a GO / NO-GO with evidence.
disable-model-invocation: true
argument-hint: "[what is shipping: e.g. pilot, launch, a feature name]"
---

Gate for: $ARGUMENTS

Real students are minors, and Nadim can't read code. This gate only counts what has evidence. Never tick an item because it "should" pass.

1. **Baseline:** `git status` clean, on the right branch, CI green on the latest commit. Run `npm test`, `npm run lint`, `npm run build` and record the results.
2. **Independent reviews, in parallel:** run `security-privacy-auditor` (full audit, not just the last diff), `qa-tester` (all happy paths, misuse and sizes on the build being shipped), and `code-reviewer` (everything since the last ship).
3. **Checklist:** go through every section of `docs/definition-of-done.md` for the whole app, not just the last feature.
4. **Before real data (pilot and launch):**
   - production database in the region the school approved (`docs/STATUS.md`);
   - backups decided and tested by restoring once;
   - year-end deletion in place;
   - every account owned by a CPF address;
   - e-mails received in a CPF inbox, not spam;
   - the counselor account works;
   - a way to roll back to the previous version: `docs/runbook.md`, « Undo a bad release », rehearsed once by Nadim with the time in `docs/session-log.md`;
   - someone gets told when something breaks (errors, failed e-mails, jobs that didn't run).
5. **Codex:** every checkpoint in `docs/codex-review.md` reached so far has a review in `docs/reviews/` with its findings handled. Then this gate itself is a checkpoint (pilot or launch): after a GO, tell Nadim to run the Codex review before shipping.
6. **School side:** anything promised in `docs/v1-scope.md` or in the documents sent to the administration (see `CLAUDE.local.md`) that isn't done yet.

## Report
A table: item, status (PASS / FAIL / NOT CHECKED), evidence. Then:
- **NO-GO** if there's any FAIL in security, privacy, data or rule 9, or any blocking reviewer finding. List what to fix, in order.
- **GO** otherwise, with the remaining risks stated plainly.

Don't deploy anything yourself. Nadim decides after reading the report.
