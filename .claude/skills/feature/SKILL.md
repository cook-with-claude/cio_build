---
name: feature
description: Build one feature or fix of the CIO booking app end to end - check scope, plan, build in small tested steps, independent review, hand-off to Nadim.
disable-model-invocation: true
argument-hint: "[what to build or fix]"
---

Build this: $ARGUMENTS

Work through these stages in order. Don't skip one; say so if a stage doesn't apply.

## 1. Check the scope
- Find it in `docs/v1-scope.md`. DECIDED or VISION: go on. OPEN, not listed, or listed under "NOT in V1": stop and ask Nadim.
- List the rules from `docs/rules.md` that apply. If the request breaks one or adds work for the counselor, push back and say why.
- If it changes how something looks, compare it with the `demo-final` tag first (rule 8).

## 2. Plan (wait for approval)
Write a short plan in plain language:
- what will change (screens, data, server), and what will not;
- how each rule involved will be enforced on the server (rule 9);
- risks, and anything irreversible (database migrations, data, accounts);
- new libraries or services, if any, with the trade-off (they need Nadim's OK);
- how you'll prove it works (tests, browser checks), and what Nadim will click at the end.

If it touches the database, sign-in, roles, e-mails or stored data, run the `security-privacy-auditor` agent on the plan and fix the plan first. Then **wait for Nadim's OK.**

## 3. Build
- Work on a branch: `feat/<short-name>` or `fix/<short-name>`.
- Small steps. Write or extend the tests for the rules and edge cases first, then the code. Run `npm test` after each step.
- Database changes only as migration files in the repo.
- Commit as you go, with clear English messages.

## 4. Prove it
- Go through `docs/definition-of-done.md` and collect the evidence for each item that applies.
- Run the reviewers on the result, in parallel when you can: `code-reviewer` always; `security-privacy-auditor` if data, sign-in, e-mails or the database are touched; `qa-tester` if any screen changed.
- Check each finding yourself before acting on it. Fix the blocking ones, then re-run that reviewer. If you disagree with a finding, say why.

## 5. Codex checkpoint?
If this work is one of the 8 checkpoints in `docs/codex-review.md` (design, database and access rules, sign-in and roles, booking/cutoff/time logic, e-mails and scheduled jobs, Google Calendar, before pilot, before launch):
- say clearly at the top of your hand-off: **"Codex checkpoint: have Codex review this before we go on."**
- after Nadim's OK to push, give him the branch name and the prompt from `docs/codex-review.md` with its brackets filled in;
- don't merge it or start the next step until the review is in `docs/reviews/` and you've gone through each finding. If Nadim wants to skip it, push back once and say what could slip through.

## 6. Hand off
- Tell Nadim what was built, in 3–5 lines, and exactly what to open and click to see it (one command per code block).
- Show the evidence: test counts, reviewer verdicts, anything not verified.
- **Ask before** `git push`, opening or merging a pull request, or applying a migration to a shared database.
- Note decisions Nadim made along the way for `/wrap-up`.
