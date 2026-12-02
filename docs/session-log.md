# Session log

**How to use it:** at the start of a session, read the newest entry (and `docs/STATUS.md`). At the end, add a new entry at the top using the template at the bottom. Sessions 1–20 (the demo phase) are in `docs/archive/session-log-demo.md`.

---

## 2026-12-02 · Session 21: Claude Code set up for phase 2

**Who:** Nadim + Claude (chat, working in this folder; no app code changed)

**Goal:** bring the project files up to date after the administration's agreement, and set Claude Code up for the real build.

**Done**
- `CLAUDE.md` rewritten for phase 2 (short briefing + docs map). Old version: in git history.
- `docs/v1-scope.md` now describes the live V1: sign-in, e-mails, Google Calendar (read + write), retention, hosting; the "NOT in V1" list updated.
- `docs/rules.md`: student data source OPEN (no list), retention, data location, no Pronote/Moodle integration, rule 5 (school-paid plans possible), new rule 8 (match `demo-final`) and rule 9 (the server enforces every rule).
- New: `docs/STATUS.md`, `docs/roadmap.md`, `docs/decisions.md`, `docs/definition-of-done.md`, `README.md`, `CLAUDE.local.md` (gitignored: real names).
- Archived: the demo-phase log → `docs/archive/session-log-demo.md`; `apple-design-experiment.md` → `docs/archive/`.
- `PRODUCT.md`, `docs/vision.md`, `docs/edt-import-spec.md`: status lines updated.
- Claude Code: `.claude/settings.json` (permissions), 3 reviewer agents (`code-reviewer`, `security-privacy-auditor`, `qa-tester`), 4 routines (`/start`, `/feature`, `/ship-check`, `/wrap-up`), 2 path-scoped rules (`.claude/rules/`).
- **New time rules** written into `docs/rules.md` (rule 4) and `docs/v1-scope.md` with examples: cutoff exactly 2 calendar days before (weekends and holidays included), same-week bookings only before 15:00 (agreed with the counselor), the « Liste définitive » also in the app. Not in the code yet (STATUS task 4).
- **Codex checkpoints:** `docs/codex-review.md` (when, how, prompt to paste), `docs/reviews/`, `AGENTS.md` (Codex's entry point); wired into `CLAUDE.md`, `/feature`, `/wrap-up`, `/ship-check`, the definition of done and the roadmap.
- CI: `.github/workflows/ci.yml` (tests, lint, build on every push and pull request).
- `.gitignore` cleaned (duplicates removed; `CLAUDE.local.md`, `.claude/settings.local.json`, `.netlify` added).

**Decisions:** see `docs/decisions.md`, 2026-12-02.

**Known issues / notes**
- Nothing is committed yet. First task next session: review and commit (see `docs/STATUS.md`).
- The 3 Dependabot branches on GitHub are still unreviewed (`hono`, `@hono/node-server`, npm minor/patch).
- `CLAUDE.local.md` exists only on Nadim's PC. Send it to Khaled privately (not through GitHub).

---

## YYYY-MM-DD · Session N: title

**Who:**

**Goal:**

**Done**
-

**Decisions** (Nadim's, also copied to `docs/decisions.md`)
-

**Known issues / notes**
-
