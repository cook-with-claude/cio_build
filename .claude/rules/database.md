---
paths:
  - "supabase/**"
  - "**/*.sql"
---

# Database rules (Supabase)

- Every change is a new migration file. One that is already on `main` is locked: a hook and CI refuse the change (`scripts/merged-migrations.mjs`). One exception, only on Nadim's word: deleting a calendar file with a wrong day that no project has received (`docs/runbook.md`, « The calendar changes »).
- Row-level security on every table, in the same migration that creates it. Default: no access, then add the narrowest policy that works.
- Students only ever see their own rows. They never see other students' bookings: a booked slot is simply not offered to them.
- Every booking rule (`docs/rules.md`, rule 9) is enforced here, not only in the screens: cutoff, horizon, same-day, holidays, one upcoming booking, level rule, topic list, text limits.
- Store only the fields allowed by `docs/rules.md`, rule 2. Times in `timestamptz`; the school's rules are computed in Asia/Beirut.
- No real data in seeds or fixtures: obviously fake names only ("Élève Test 1").
- Apply a migration to a shared or production database when Nadim asks (no re-asking). Never on your own initiative, and never while a Codex checkpoint on it is pending.
- After a change, run `security-privacy-auditor`.
