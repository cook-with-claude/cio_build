# supabase/

The database side of the CIO booking app (Phase 2). Design: `docs/architecture.md`.

| What | Where |
|---|---|
| Local settings for the Supabase stack (sign-in methods, ports, services) | `config.jsonc` |
| Database changes, one file per change, applied in order | `migrations/` |
| The calendar, topics and bell grid, copied from the app's JS files | `migrations/*_reference_data.sql`, written by `npm run gen:reference` (never by hand) |
| Database tests (pgTAP) | `tests/database/*.test.sql` |
| Who may sign in (hook, triggers on Supabase's `auth` tables), roles, classes | `migrations/*_sign_in.sql`; switching it on per project: `docs/runbook.md` |
| Fake data for local and CI databases | `seed.sql` |
| Supabase's security and performance checks (the dashboard's Advisors) on the local database; CI fails on any warning | `npm run db:advisors` |

## Rules
- **An account in `auth.users` is checked and gets its profile by triggers.** A test that needs plain accounts writes them with `set local session_replication_role = replica;` around that one statement (see `20_tables`); `50_sign_in` tests the real path.
- **Every database change is a migration file here.** Never by hand in a dashboard.
- **Migrations reach the hosted projects (`cio-dev`, later production) only when Nadim asks**. For `cio-dev`: the « Send to cio-dev » button on GitHub (`docs/runbook.md`), which runs only from `main`. On your PC, `supabase db push` without `--remote` only touches the local database.
- **Never run `supabase config push` yet.** It would copy this local file's settings to the hosted project, including sign-in return addresses that point at `localhost` (sign-in there would break). The hosted settings are made by hand: `docs/runbook.md`, « Sign-in ».
- **Fake data only.** The repo is public.
- **No secrets in `config.jsonc`.** It reads them from environment variables written as `env(NAME)`; their names are in `.env.example` at the root, except the two for a real Google sign-in on a local stack, `SUPABASE_AUTH_EXTERNAL_GOOGLE_CLIENT_ID` and `SUPABASE_AUTH_EXTERNAL_GOOGLE_SECRET` (nothing else needs them; never with a `VITE_` prefix).

## Reference data (calendar, topics, bell grid)
The database keeps its own copy of the official calendar (`src/data/schoolCalendar.js`), the topic lists (`src/lib/topics.js`) and the bell grid (`src/lib/rules.js`), in the `private` schema. After changing one of those files:

1. `npm run gen:reference`: writes a new `migrations/<timestamp>_reference_data.sql` and rewrites `tests/database/10_reference_data_sync.test.sql`. It refuses a calendar with a missing first day, last day or Toussaint break, overlapping days off, or a bell grid that disagrees with the app.
2. Commit both files. `npm test` (and CI) fails while they are out of date.
3. The migration reaches `cio-dev` or production only when Nadim asks.

**A new day off cancels the appointments already on it, for good** (`private.add_holiday`). Before applying one: `docs/runbook.md`, « The calendar changes ». The import is one statement, all or nothing. It refuses new bells while times are open (`bell_grid_has_slots`), and a shorter school year while appointments are left on the days taken out (`day_off_has_bookings`), dropping a school year while bookings would be left outside every year (`school_year_has_bookings`), and a new day off with a meeting given in person on it (`holiday_has_meetings`). A school year's name must be its two years.

**Tests that name a date of the real calendar** (a holiday that moves can turn them red; check each against the official calendar, then change the date): `src/data/schoolCalendar.test.js` (Fitr, Adha), `test/rule-cases.json` (then `npm run gen:rule-cases`), `11_reference_data`, `41_booking_races` (it opens times from 8 March to 2 April and from 3 to 28 May 2027), `44_closure` (Saint Maron), `48_tick_races` (Wednesday 16 June 2027, next to Achoura).

A sudden closure added later (`source = 'closure'`) is never touched by a new import.

## Run the database tests on your PC
Needs Docker Desktop running. From the repo folder:

1. `npm run db:start`: starts a throw-away Postgres in Docker (first time: a few minutes to download).
2. `npm run test:db`: runs the tests. Success ends with `Result: PASS`.
3. After a new or changed migration: `npm run db:reset` rebuilds the database from `migrations/` and `seed.sql`.
4. `npm run db:stop`: stops it. Stop it before joining school or café Wi-Fi: the local database listens on your network with the local default password (fake data only, but still).

**The race tests** (`41_booking_races`) open extra connections to the same database and, for the length of the file, commit fake rows and a test clock (`private.now_moment()` plus an offset); both are removed at the end, each row by its exact id, and her settings are put back. The slots her actions open have ids of their own: the file first checks that the days where she opens slots or closes a whole day (22, 25 and 28 January, 2–3 February, 2–3 March, 8 March–2 April, 3–28 May 2027) are empty, and that none of its own click ids is in use, and stops without touching anything if they aren't. A second run on the same database at the same time stops at once (a session lock). If a run stopped half-way, the next one stops at once and says so: run `npm run db:reset` (also before any `supabase db diff`, so the test clock never ends up in a migration). It can only commit on a database that accepts the local default password, and it refuses one that holds anything but `.test` accounts.

`46_long_time_races` and `48_tick_races` work the same way. `48_tick_races` asks for a database with no booking and nothing in the outbox or the job's tables, and stops at once otherwise.

CI runs the same tests on every push (job `database` in `.github/workflows/ci.yml`).
