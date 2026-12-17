# supabase/

The database side of the CIO booking app (Phase 2). Design: `docs/architecture.md`.

| What | Where |
|---|---|
| Local settings for the Supabase stack (sign-in methods, ports, services) | `config.jsonc` |
| Database changes, one file per change, applied in order | `migrations/` (empty until the first tables) |
| Database tests (pgTAP) | `tests/database/*.test.sql` |
| Fake data for local and CI databases | `seed.sql` |

## Rules
- **Every database change is a migration file here.** Never by hand in a dashboard.
- **Migrations reach the hosted projects (`cio-dev`, later production) only when Nadim asks** (`supabase db push`).
- **Fake data only.** The repo is public.
- **No secrets in `config.jsonc`.** It reads them from environment variables written as `env(NAME)`; their names are in `.env.example` at the root.

## Run the database tests on your PC
Needs Docker Desktop running. From the repo folder:

1. `npm run db:start`: starts a throw-away Postgres in Docker (first time: a few minutes to download).
2. `npm run test:db`: runs the tests. Success ends with `Result: PASS`.
3. After a new or changed migration: `npm run db:reset` rebuilds the database from `migrations/` and `seed.sql`.
4. `npm run db:stop`: stops it.

CI runs the same tests on every push (job `database` in `.github/workflows/ci.yml`).
