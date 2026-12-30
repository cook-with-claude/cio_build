# Roadmap

_Last updated: 2026-12-08. Milestones are in order; each ends with a check you can see. The detail of what to build is in `docs/v1-scope.md`._

**North star:** any CPF lycée student books a session with the counselor from their phone in a few taps, she gets zero extra work, and the school owns a tool that runs by itself after June 2027.

## Milestones

| # | Milestone | Done when |
|---|---|---|
| M0 | **Foundations** ✅ **done 2026-12-08** (checked in Khaled's review, part 3) | Demo URL frozen on `demo-final`; `docs/architecture.md` approved by Nadim; CI green; development Supabase project exists. _(The Netlify site moved to M5 on 2026-12-08, then to M1 on 2026-12-17: see M1.)_ |
| M1 | **Sign-in and data** | The Netlify site created with the CPF owner account, without publishing (no credits), and its `….netlify.app` name sent to IT so they create `rdv-beyrouth.cpf.edu.lb` (moved from M5 by Nadim, 2026-12-17: IT needs the name, and production sign-in needs the address); `.env.example` committed; a CPF Google account signs in, anything else is refused by the server; the counselor accounts (a short list, stored before her first sign-in, so she lands on her own screen); tables with row-level security; every rule in `docs/rules.md` enforced by the database, with tests (a student can't read another student's data, can't book past the cutoff, can't hold two bookings…), including a **race test**: many students booking the same slot at the same instant, exactly one wins. _Progress 2026-12-21: `.env.example`, reference data, tables and access rules, time rules, `book_slot` / `cancel_my_booking` with race tests done (Codex #2 and #4 handled); sign-in and roles built 2026-12-22 (Codex #3 handled); next: the counselor functions, then the Netlify site (created 2026-12-25, its name sent to IT)._ |
| M2 | **Student side on real data** | The student screens run on the database and look and behave like `demo-final` on phone and laptop; demo-only controls gone; the « open in Safari or Chrome » screen for apps' built-in browsers; first end-to-end browser tests (`npm run e2e`) run in CI on every pull request |
| M3 | **Counselor side on real data** | She opens/closes slots, protects time, cancels one booking or a whole day (« Annuler les rendez-vous de la journée »), records a meeting she gave in person (« Ajouter un rendez-vous », Nadim 2026-12-08), answers requests (approval mode, 50 minutes included), and sees the « Liste définitive », on her laptop, matching `demo-final`. Moving a booking comes after the pilot (2026-12-08) |
| M4 | **Messages and scheduled jobs** | E-mails sent and received for: confirmation, cancellation by her (one booking, a whole day, a closure), late cancellation, request sent / accepted / refused (approval mode, in the pilot; an unanswered request is accepted at the cutoff, 2026-12-18), 7:00 reminder, Liste définitive at 13:40; year-end deletion job in place. The « déplacé » e-mail comes with moving, after the pilot (2026-12-08) |
| M4b | **Google Calendar (V1)** | Her busy times close slots; each booking appears in her calendar. The app is « Interne » with the needed permissions (IT, 2026-12-17). Not needed for the pilot |
| M5 | **Hardening** (`/ship-check` passes) | Misuse tests, loading and error states, a light load check on the development database (a whole class opening the app at once, about 100 students), no big load-testing setup, security and privacy audit, backups decided, the "app stopped" alarm (dead man's switch), the maintenance switch and the outage plan, production database in Frankfurt (eu-central-1, IT 2026-12-17) |
| M6 | **Pilot (January 2027)** | The counselor uses it for real with a small group of students; the link tested from the Pronote, Moodle, WhatsApp and Instagram apps on iPhone and Android; the pilot's success measures (below) gathered; feedback written down and the blocking items fixed |
| M7 | **Launch** | Live on the CPF subdomain; link and short description in Pronote, Moodle and/or the CPF website; students told |
| M8 | **Handover (by June 2027)** | Guide for the counselor, technical docs, accounts and access transferred or maintenance agreed with the school: including the GitHub organization, the Vercel team and the development Supabase project `cio-dev` (today the builders' own; `cio-dev` is alone in the « CIO CPF » Supabase organization, owned by Nadim), the monitoring alerts, and Node's next upgrade (Node 24 is supported until April 2028) |

**Codex checkpoints** (`docs/codex-review.md`): the design (M0), database and access rules (M1), sign-in and roles (M1), any booking/time-logic change (M1 and whenever it changes), e-mails and scheduled jobs (M4), Google Calendar (M4b), before the pilot (M6), before the launch (M7).

**If January gets tight:** the pilot may start with M1–M3, the pilot's e-mails (confirmation, « annulé », late-cancellation notice and « Liste définitive » to her; see below) and the minimum of M5. **Never cut:** the security and privacy checks of M5 before any real student signs in.

## Minimum pilot (written 2026-12-05, to decide calmly now rather than in a rush in January)
_Working target: **the second half of January 2027** (Nadim, 2026-12-17; replaces Mon 4 Jan, the first day back). The Christmas break goes to M1 and M2. The real date is set with the school; move everything below when it is._

**In the minimum pilot:**
- M1 complete (sign-in, the counselor accounts, tables and access rules, every booking rule on the server, race test), with Codex checkpoints #2, #3 and #4.
- M2 and M3 (both sides on real data, matching `demo-final`), including the « open in your browser » screen.
- E-mails (Nadim, 2026-12-08): the booking confirmation, « annulé » by her (one booking or the whole day, and closures), the late-cancellation notice to her, her « Liste définitive » (rule 4), and the approval-mode e-mails (request sent, accepted, refused; accepted automatically at the cutoff gets the normal confirmation, 2026-12-18). The 7:00 reminder if ready.
- « Annuler les rendez-vous de la journée » for her, and the runbook line for a sudden closure (Nadim, 2026-12-08).
- « Ajouter un rendez-vous » for her: a time she gives a student in person is recorded, so nobody books it online (Nadim, 2026-12-08). Walk-ins stay possible after the launch too.
- From M5, never cut: the security and privacy audit, misuse tests, the alarm, the maintenance switch and the outage plan, a backup restored once, the production database in the approved region. Then Codex checkpoint #7.
- A small group of students (one or two Terminale classes), told that the office still takes walk-ins. **Open to every CPF account** (Nadim, 2026-12-08), as for the launch: the pilot is small because only those students are told about it, not because others are refused.
- **Briefing with her:** when she gives a student a time in person, she records it with « Ajouter un rendez-vous » (a few seconds, the name is optional), or someone may book it online. Same for anything else she commits to outside the app (a parent meeting, a class visit) until Google Calendar (M4b): close that time.

**Not in the pilot (Nadim, 2026-12-08):** moving a booking (« Déplacer »; not finished: a move must first learn whether the new time suits the student, see `v1-scope.md`). **Approval mode is in** (Nadim, 2026-12-08), **and so are 50-minute appointments** (Nadim, 2026-12-26).

**Can wait until after the pilot:** Google Calendar (M4b), the 7:00 reminder if not ready, the timetable import.

**How we'll know the pilot worked (Nadim, 2026-12-08),** gathered by counting bookings and talking to people, with no new tracking (rule 2):
1. how many bookings were made online;
2. zero double bookings and zero broken rules;
3. how much of her time it takes each week (goal: seconds, not minutes);
4. whether she would keep it;
5. short feedback from 3 to 5 students.

**What only the school can unblock** (the pilot can't start without them): where the data may be stored (then the production database), where class and level come from, which CPF address owns the accounts, and the subdomain. _(All four answered by IT on 2026-12-17, `docs/decisions.md`; access to the owner account received 2026-12-21.)_ Christmas break is 19 Dec → 3 Jan: answers that come after about 15 Dec push the pilot into mid-January or later. Say it plainly to the administration when the IT message goes out: each week of delay on these answers is a week off the pilot.

## Parked (not scheduled: bring each back at the milestone shown)
- **Promotion at launch (M7):** QR code on the counselor's desk (« réserver un RDV en ligne »); posters outside the CCC, on the DDP 2nd-floor wall and outside her office; NFC sticker on her desk; NFC cards for her, Nadim and Khaled. _(Nadim, 2026-11-24)_
- **Promo video at launch (M7):** short SaaS-style video of how it's used and its benefits, for the CPF Instagram and website. _(Nadim, 2026-11-11)_
- **A first-time tour for the counselor (M3, once her screens are connected; before the pilot):** the first time she opens the app, a short, smooth guided start, like the first minutes of a video game: what a click does, the tools, the Ctrl + click shortcut for « Temps protégé », and the difference between « Fermer toute la journée » (keeps the appointments) and « Annuler les rendez-vous » (cancels them and tells the students). It must be skippable and easy to find again, so that it adds no work (rule 1). _(Nadim, 2026-12-30)_
- **More comfort, before the pilot, once the screens are connected** _(Nadim, 2026-12-30)_:
  - **For her (M3):** click and drag over several slots to open, close or protect them; Ctrl + Z undoes the last change to her calendar (never an appointment cancelled: the student has been told); **print her week** on one page, following `docs/brand.md` (the counselor said yes, asked by Nadim; a version without student names for the door); a « Raccourcis » section in « Réglages » that lists every shortcut, with the « Temps protégé » key in it.
  - **For students (M2):** « Ajouter à mon agenda » after a confirmed booking: a small calendar file (`.ics`) made on the phone, no new access to their Google account and nothing new stored; the reminder text says nothing about the topic. If the booking is cancelled later, the agenda doesn't change by itself: say so on screen. Light, dark or like the device, in a small menu.
  - **After the pilot:** ← and → to change week, then what she asks for herself once she has used it.
- **« Déplacer », one way to make it work (before the launch):** the administration gives every class's timetable at the start of the year, for example as a PDF, so that the app can tell whether the new time suits the student. An idea, not decided. ⚠️ Today a student's timetable is theirs only and they import it themselves (rule 2, `docs/v1-scope.md`): this needs the school's written approval first, and someone to provide the files each year (rule 1). _(Nadim, 2026-12-30)_
- **Counselor analytics** (after launch), planned with Bklit UI.
- **Counselor announcements** (after launch).
- ~~**Double sessions**~~: decided 2026-12-18 as the longer appointment (`docs/v1-scope.md`, Student side, item 8).
- ~~**Night shift, more than one step a night (M2)**~~: decided 2026-12-24, two a night in two sections (`docs/sections.md`). Was: in M1 every step builds on the previous one, so one pull request a night is right. In M2 the screens are independent: let the night build up to 2–3 small pull requests, each on its own area, none stacked on an unmerged one, stopping at any Codex checkpoint. Change the night shift prompt in `docs/cloud-project.md` and in claude.ai together. _(Nadim, 2026-12-18)_
- **Full counselor system** (long term, after booking is live and used): per-student session notes in the app, then AI that tracks each student's target universities, deadlines and requirements and reminds her. ⚠️ This conflicts with rule 2 (never store session notes) and with what we promised the administration (« aucune note d'entretien »). It needs a new, written approval from the school and a privacy review first. _(Idea from a startup founder, Nadim 2026-11-28)_
- **[PROPOSAL] Poppins font** (used on the CPF website). Breaks rule 8 unless Nadim approves.
- **BUILT (2026-12-20, `.github/workflows/send-to-cio-dev.yml`, `docs/runbook.md`): a « Send to cio-dev » button and a drift check (right after Codex checkpoint #2):** a GitHub Action, started by hand only, that applies the repo's migrations to `cio-dev` (`supabase db push --linked`), since Nadim's PC can't run the Supabase CLI (Smart App Control); and a weekly check that turns red if `cio-dev` differs from the repo (someone changed it in the dashboard). Needs a Supabase access token as a GitHub secret. _(Approved by Nadim for later, 2026-12-19)_ **To widen later:** the check compares `public` and `private` only; the triggers on `auth.users` and `auth.identities` arrived with sign-in (2026-12-22): add a check that all nine are there and switched on (not a comparison of the whole `auth` schema, which Supabase changes by itself; asked again by Codex #3 S12; until then the runbook's step 3 checks by hand and `50_sign_in` in CI), and check the `cron` jobs when they arrive (M4).
- **Supabase CLI: `db advisors` is planned for deprecation** in favour of `supabase issues`. When a CLI update removes it, switch `npm run db:advisors` (CI) to the new command. _(2026-12-19)_
- **The day the school pays for Supabase Pro (production):** the checklist in `docs/supabase-pro-checklist.md`. Claude brings it up as soon as Pro is mentioned. _(Nadim, 2026-12-19)_
- **One Strix penetration test (M5, before the pilot)** (an AI tries to break into the app, like a hacker would), once sign-in and booking work together. Only against the test version with fake data (`cio-dev`), never production. Check the current price first (rule 5) and get Nadim's OK before running it. Not used on pull requests. _(Nadim, 2026-12-27)_
- **End-to-end tests** (`npm run e2e` with Playwright as a dev tool): approved in principle by Nadim (2026-12-03), now scheduled in M2. Show him the exact package and version before installing.
