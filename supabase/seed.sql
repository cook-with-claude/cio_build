-- Fake data for the local and CI database only (loaded by `supabase db reset`).
-- The repo is public: never put a real student, staff member, e-mail or class here.
-- Use obviously fake names, e.g. « Élève Test 1 ». Empty until the tables exist.

-- The calendar's migration records the days already closed on the day it runs
-- (private.settle_before_import). On a database built just before a school day,
-- the tests would find days closed that they didn't close: start with none
-- (Codex #4, second pass, S4). Never on a hosted project (no
-- `--include-seed`): closed days could reopen.
delete from private.days_closed;
