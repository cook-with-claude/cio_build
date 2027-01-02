---
name: feature
description: Build one feature or fix of the CIO booking app end to end - check scope, plan, build in small tested steps, independent review, hand-off to Nadim.
disable-model-invocation: true
argument-hint: "[what to build or fix]"
---

Build this: $ARGUMENTS

1. **Can it start?** Check the six rules in `docs/sections.md` (is the section free, is another database pull request open, are three already open) and find the item in `docs/v1-scope.md`. If a rule says wait, say so and stop. OPEN or not listed: build it only if Nadim ordered it.
2. **Plan**, in plain language, for the pull request's description: what changes and what doesn't, how the server enforces each rule involved, what can't be undone, how you'll prove it, what Nadim will click. If it touches the database, sign-in, e-mails or stored data, run `security-privacy-auditor` on the plan first and fix the plan.
3. **Build** on a branch, in small steps, tests first for the rules and edge cases.
4. **Prove it** with `docs/definition-of-done.md`, then the reviewer agents that apply. Check each finding yourself, fix what blocks, and have that reviewer look again.
5. **Codex checkpoint?** If the work is on the list in `docs/codex-review.md`, say "Codex checkpoint" and run the review yourself, as « How » says there (in the cloud: put the filled-in prompt in the pull request and stop). Don't merge it, or build anything that needs it, until the findings are in `docs/reviews/` and handled.
6. **Hand off:** push the branch and open the pull request, its title starting with the section's tag. Then tell Nadim what was built in 3–5 lines, what to click, the evidence, and anything not verified. A migration reaches a shared database only when Nadim asks.
