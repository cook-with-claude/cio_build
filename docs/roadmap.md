# Roadmap

_Last updated: 2026-12-02. Milestones are in order; each ends with a check you can see. The detail of what to build is in `docs/v1-scope.md`._

**North star:** any CPF lycée student books a session with the counselor from their phone in a few taps, she gets zero extra work, and the school owns a tool that runs by itself after June 2027.

## Milestones

| # | Milestone | Done when |
|---|---|---|
| M0 | **Foundations** | Demo URL frozen on `demo-final`; `docs/architecture.md` approved by Nadim; CI green; development Supabase project and Netlify site exist (CPF-owned once IT says which address) |
| M1 | **Sign-in and data** | A CPF Google account signs in, anything else is refused by the server; one counselor account; tables with row-level security; every rule in `docs/rules.md` enforced by the database, with tests (a student can't read another student's data, can't book past the cutoff, can't hold two bookings…), including a **race test**: many students booking the same slot at the same instant, exactly one wins |
| M2 | **Student side on real data** | The student screens run on the database and look and behave like `demo-final` on phone and laptop; demo-only controls gone; first end-to-end browser tests (`npm run e2e`) run in CI on every pull request |
| M3 | **Counselor side on real data** | She opens/closes slots, protects time, cancels/moves, sees requests and the « Liste définitive », on her laptop, matching `demo-final` |
| M4 | **Messages and scheduled jobs** | E-mails sent and received for: confirmation, cancel/move, 7:00 reminder, auto-decline at the cutoff, Liste définitive at 15:05, late cancellation; year-end deletion job in place |
| M4b | **Google Calendar (V1, needs IT)** | Her busy times close slots; each booking appears in her calendar. Only once CPF IT marks the app « Interne ». Not needed for the pilot |
| M5 | **Hardening** (`/ship-check` passes) | Misuse tests, loading and error states, a light load check on the development database (a whole class opening the app at once, about 100 students), no big load-testing setup, security and privacy audit, backups decided, monitoring, production database in the approved region |
| M6 | **Pilot (January 2027)** | The counselor uses it for real with a small group of students; feedback written down and the blocking items fixed |
| M7 | **Launch** | Live on the CPF subdomain; link and short description in Pronote, Moodle and/or the CPF website; students told |
| M8 | **Handover (by June 2027)** | Guide for the counselor, technical docs, accounts and access transferred or maintenance agreed with the school |

**Codex checkpoints** (`docs/codex-review.md`): the design (M0), database and access rules (M1), sign-in and roles (M1), any booking/time-logic change (M1 and whenever it changes), e-mails and scheduled jobs (M4), Google Calendar (M4b), before the pilot (M6), before the launch (M7).

**If January gets tight:** the pilot may start with M1–M3, the confirmation e-mail and the minimum of M5. **Never cut:** the security and privacy checks of M5 before any real student signs in.

## Parked (not scheduled: bring each back at the milestone shown)
- **Promotion at launch (M7):** QR code on the counselor's desk (« réserver un RDV en ligne »); posters outside the CCC, on the DDP 2nd-floor wall and outside her office; NFC sticker on her desk; NFC cards for her, Nadim and Khaled. _(Nadim, 2026-11-24)_
- **Promo video at launch (M7):** short SaaS-style video of how it's used and its benefits, for the CPF Instagram and website. _(Nadim, 2026-11-11)_
- **Counselor analytics** (after launch), planned with Bklit UI.
- **Counselor announcements** (after launch).
- **Double sessions:** how a student could get a longer session without an approval step that adds work for her. _(Open since 2026-11-02)_
- **Full counselor system** (long term, after booking is live and used): per-student session notes in the app, then AI that tracks each student's target universities, deadlines and requirements and reminds her. ⚠️ This conflicts with rule 2 (never store session notes) and with what we promised the administration (« aucune note d'entretien »). It needs a new, written approval from the school and a privacy review first. _(Idea from a startup founder, Nadim 2026-11-28)_
- **[PROPOSAL] Poppins font** (used on the CPF website). Breaks rule 8 unless Nadim approves.
- **End-to-end tests** (`npm run e2e` with Playwright as a dev tool): approved in principle by Nadim (2026-12-03), now scheduled in M2. Show him the exact package and version before installing.
