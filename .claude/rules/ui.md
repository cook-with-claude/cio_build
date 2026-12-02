---
paths:
  - "src/components/**"
  - "src/index.css"
  - "src/App.jsx"
---

# UI rules

- The live app must look and behave like the git tag `demo-final` on phone and laptop (`docs/rules.md`, rule 8). Before changing a screen, compare with it (`git show demo-final:<path>`). Any visible change needs Nadim's OK.
- Interface text in French, polite, « vous » to the counselor; « la conseillère d'orientation », never "the CIO" for her.
- Students see only « Disponible » slots and their own booking (rule 2).
- New states (loading, error, empty, signed out) reuse the existing components, colours and motion. Never let a button be tapped twice while it is working.
- Touch targets ≥ 44 px, inputs ≥ 16 px, contrast ≥ 4.5:1, reduced motion and iPhone safe areas respected.
- Phone layout switches at 768 px (`src/lib/useIsPhone.js`); the feel settings live at the top of `src/index.css`.
- No new UI library. The design skills in `.claude/skills/` (impeccable, web-design-guidelines, mobile-ux-optimizer) are there for reviews and polish.
- After a change, run `qa-tester`.
