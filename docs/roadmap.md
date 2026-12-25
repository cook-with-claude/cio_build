# Roadmap

_Last updated: 2026-12-21 (readiness proposals, not decided yet). Milestones are in order; each ends with a check you can see. The detail of what to build is in `docs/v1-scope.md`._

**North star:** any CPF lycée student books a session with the counselor from their phone in a few taps, she gets zero extra work, and the school owns a tool that runs by itself after June 2027.

## Milestones

| # | Milestone | Done when |
|---|---|---|
| M0 | **Foundations** ✅ **done 2026-12-08** (checked in Khaled's review, part 3) | Demo URL frozen on `demo-final`; `docs/architecture.md` approved by Nadim; CI green; development Supabase project exists. _(The Netlify site moved to M5 on 2026-12-08, then to M1 on 2026-12-17: see M1.)_ |
| M1 | **Sign-in and data** | The Netlify site created with the CPF owner account, without publishing (no credits), and its `….netlify.app` name sent to IT so they create `rdv-beyrouth.cpf.edu.lb` (moved from M5 by Nadim, 2026-12-17: IT needs the name, and production sign-in needs the address); `.env.example` committed; a CPF Google account signs in, anything else is refused by the server; the counselor accounts (a short list, stored before her first sign-in, so she lands on her own screen); tables with row-level security; every rule in `docs/rules.md` enforced by the database, with tests (a student can't read another student's data, can't book past the cutoff, can't hold two bookings…), including a **race test**: many students booking the same slot at the same instant, exactly one wins. _Progress 2026-12-21: `.env.example`, reference data, tables and access rules, time rules, `book_slot` / `cancel_my_booking` with race tests done (Codex #2 and #4 handled); sign-in and roles built 2026-12-22 (Codex #3 handled); next: the counselor functions, then the Netlify site (needs IT's owner account)._ |
| M2 | **Student side on real data** | The student screens run on the database and look and behave like `demo-final` on phone and laptop; demo-only controls gone; the « open in Safari or Chrome » screen for apps' built-in browsers; first end-to-end browser tests (`npm run e2e`) run in CI on every pull request |
| M3 | **Counselor side on real data** | She opens/closes slots, protects time, cancels one booking or a whole day (« Annuler les rendez-vous de la journée »), records a meeting she gave in person (« Ajouter un rendez-vous », Nadim 2026-12-08), answers requests (approval mode), and sees the « Liste définitive », on her laptop, matching `demo-final`. Moving a booking comes after the pilot (2026-12-08) |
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

**Not in the pilot (Nadim, 2026-12-08):** moving a booking (« Déplacer »; not finished: a move must first learn whether the new time suits the student, see `v1-scope.md`). **Approval mode is in** (Nadim, 2026-12-08).

**Can wait until after the pilot:** Google Calendar (M4b), the 7:00 reminder if not ready, the timetable import.

**How we'll know the pilot worked (Nadim, 2026-12-08),** gathered by counting bookings and talking to people, with no new tracking (rule 2):
1. how many bookings were made online;
2. zero double bookings and zero broken rules;
3. how much of her time it takes each week (goal: seconds, not minutes);
4. whether she would keep it;
5. short feedback from 3 to 5 students.

**What only the school can unblock** (the pilot can't start without them): where the data may be stored (then the production database), where class and level come from, which CPF address owns the accounts, and the subdomain. _(All four answered by IT on 2026-12-17, `docs/decisions.md`; still needed: access to the owner account.)_ Christmas break is 19 Dec → 3 Jan: answers that come after about 15 Dec push the pilot into mid-January or later. Say it plainly to the administration when the IT message goes out: each week of delay on these answers is a week off the pilot.

## Readiness before real students: proposals (2026-12-21)
_Every item below is a **[PROPOSAL]**: nothing here is decided or built. Nadim agreed in principle (2026-12-21) to five additions for an app that 300+ students, most of them minors, will use: a human test on real phones, error alerts, a rehearsed rollback, a load test at launch scale, and the school's written privacy OK. (A sixth idea, sharing Codex reviews with Khaled, was dropped: Khaled has no Codex for now (Nadim, 2026-12-21), so the reviews stay with Nadim. `docs/codex-review.md` and `CLAUDE.md` still say "Nadim or Khaled": left as they are, since Khaled may get Codex later.) This section checks each one against what the docs already plan, and turns the gaps into steps. Once Nadim confirms a step, move it into the milestone it names and record the decision in `docs/decisions.md`._

| # | Addition | Already planned | Verdict |
|---|---|---|---|
| 1 | Humans click through it on real phones | M6 tests the link from the Pronote, Moodle, WhatsApp and Instagram apps on iPhone and Android, but only once the pilot is running. The `qa-tester` agent checks every screen in a browser at phone sizes (`docs/definition-of-done.md`, section 6), but a browser at phone size isn't a real phone, and the agent isn't a 15-year-old | **Partly covered** |
| 2 | Error alerts | The "app stopped" alarm (M5, decided 2026-12-05, `docs/architecture.md` 12) catches what happens on the server: a scheduled job failing, an e-mail failing 5 times, the database paused. **It doesn't see errors in the student's browser** (a screen that crashes, a booking call that fails because of a bug), because those never reach the server | **Partly covered** |
| 3 | A rehearsed rollback | `/ship-check` asks for "a way to roll back to the previous version" before the pilot. The maintenance switch and the outage plan (M5) cover "pause while we fix it". The minimum pilot lists "a backup restored once". **No written step-by-step for undoing a bad release, and nothing that says to rehearse it** | **Partly covered** |
| 4 | Load test at launch scale (the pilot itself is only one or two classes) | The M1 race test (about 20 students on one slot) and a "light load check" in M5 of **about 100 students** (Nadim, 2026-12-03: "no large load-testing setup"). Nothing at 300 | **Partly covered** |
| 5 | The school's written privacy OK | The administration agreed in principle on 2026-12-02 (the technical file was sent that evening), and the proviseur gave his formal go on 2026-12-18. IT chose Frankfurt (2026-12-17). **But the data list has grown since the technical file** (longer-appointment reasons, the names she types for in-person meetings, the student's name on her calendar events), and there's no in-app privacy page (decided 2026-12-05). So nobody at the school has signed off on the list as it is today | **Missing** |

None of the five is a feature students see, so none of them changes what V1 does (`docs/v1-scope.md`). Two parts do need Nadim's order under the usual rules, and each step below says which: 2a adds a small server table, and 2b or a load-test tool would add an outside service or library.

### R1. Human test on real phones (item 1)
- **Where:** after M3 (both sides run on real data), before the M5 gate, so its fixes are in before Codex checkpoint #7. It needs both sides on real data, so it can't come before M3 is done: with the Christmas break going to M1 and M2, that is likely mid-January, about a week before the pilot. Book the volunteers in the first school week (from 4 January) so they are ready.
- **What:** Claude writes a one-page test script in French with five short tasks: sign in, pick your class, book a slot, cancel it, and open the link from WhatsApp and from Instagram. Testers do it on **their own phones**, with no help, while someone watches and notes where they get stuck. That person doesn't explain anything, because a student at home has nobody to ask.
- **Who tests:** Khaled plus 3 to 5 volunteer students, with at least two Android phones (one of them old or cheap) and two iPhones. The counselor isn't asked (rule 1). Her side is covered by the pilot briefing.
- **Which accounts:** IT's fictitious CPF test accounts, on a Vercel preview connected to `cio-dev` with fake data. **A student must not sign in with their own CPF account here:** that would put a real minor's name in `cio-dev` ("fake data only, ever"), before the M5 security checks that are never cut. ⚠️ **Depends on IT's 2–3 test accounts** (asked, not answered yet: `docs/architecture.md` 4.1). If they aren't there by early January, this step waits for them. It doesn't fall back on real accounts.
- **Done when:** every tester has done all five tasks, or each place they got stuck is written down; the notes are in `docs/reviews/` (no names, only "tester A, Android"); every blocking item is fixed and checked again by one tester.
- **Who does what:** Claude writes the script and fixes what it finds. Khaled runs the session. Nadim finds the volunteers. IT provides the test accounts.

### R2. Error alerts from the student's browser (item 2)
- **Where:** M5, built together with the "app stopped" alarm.
- **What:** when something unexpected fails in the browser, the app reports it, and the maintainers get told through the alarm they already have. A refusal the server gives on purpose (« Ce créneau vient d'être réservé ») is normal and doesn't count. Two ways to do it, and Nadim picks:
  - **2a. Recommended: no new service.** The app sends only a fixed error code (e.g. `booking_screen_crash`) to one small server function, with no name, no id, no address and no page address. The database keeps only a count per code per hour, and the existing alarm treats a sudden jump as "not healthy". It costs nothing, sends nothing about a student anywhere (rule 2: "nothing about a student in error reports"), and leaves nothing extra to hand over in June 2027. The downside: it tells us *that* something broke and where, but not the technical detail of why, so we have to reproduce it. Needs Nadim's order: it adds a small table and function that `docs/v1-scope.md` doesn't list.
  - **2b. A free error tracker** such as Sentry (free Developer plan: 5,000 errors a month, one user, 30 days kept, checked 2026-12-21 on sentry.io/pricing). It gives the full technical detail. But it's a new outside service (Nadim's order, on the CPF account), it receives the student's browser details by default (address of the device, browser, page), which must be stripped before sending, with session recording off. And the school has to be told about it in R5's data sheet.
- **Done when:** a fake error on a Vercel preview triggers the alarm e-mail within the alarm's delay; the stored row holds only a code, an hour and a count (checked by `security-privacy-auditor`); the outage plan in `docs/runbook.md` says what to do when it fires.
- **Who does what:** Nadim picks 2a or 2b. Claude builds it, and Nadim and Khaled receive the alarm (the alarm's address list, M5).

### R3. A rollback written down and rehearsed (item 3)
- **Where:** M5, before the pilot's `/ship-check`.
- **What:** a "Undo a bad release" section in `docs/runbook.md`, with the clicks, in three parts:
  - **The website (Netlify):** go back to the previous production version in the Netlify dashboard. Netlify's docs say a rollback to a previous production deploy **costs no credits** (checked 2026-12-21, docs.netlify.com, "How credits work"). It's like the "undo" button on a document: the old version comes back as it was.
  - **The database:** a database change can't be "undone" by a button. So any migration that changes or removes something comes with its **reverse migration**, written and tested in the same pull request (on the local database in CI), and kept ready. While it is being applied, the maintenance switch is on.
  - **When in doubt:** maintenance switch on first (one SQL line, no publish), then decide calmly.
- **Rehearsal:** once, before the pilot, on the real Netlify site and before any student uses it: publish version B, roll back to version A, time it. Goal: **under 5 minutes** from "it's broken" to "the old version is back". This costs one extra publish (15 credits out of 300). Write the time in `docs/session-log.md`.
- **Done when:** the runbook section exists, Nadim has rehearsed it once and the time is written down, and `/ship-check`'s "a way to roll back" item points to it.
- **Who does what:** Claude writes the runbook section and the reverse migrations. **Nadim does the rehearsal** (Claude never publishes).
- ⚠️ **A gap the docs don't settle yet: the backup.** The minimum pilot says "a backup restored once" is never cut, and the design says "real student data only on a plan that never pauses: Supabase Pro" (choice 17.12, approved by Nadim 2026-12-04). But the pilot is meant to run on Supabase's **free plan**, which has **no automatic backups** (only Pro and up have daily backups; free projects are told to export their own data, checked 2026-12-21 on supabase.com/docs/guides/platform/backups) and pauses after 7 quiet days. A hand-made export isn't a real answer here: it can't run on Nadim's PC (Smart App Control blocks the Supabase CLI), a cloud thread may not touch a hosted project, and a copy of minors' data is one more thing to protect. **So either the school pays for Pro before the pilot, or Nadim decides what the pilot does without a backup.** That decision is Nadim's, and the school's answer on Pro (STATUS blockers) decides it.

### R4. Load test at 300 students (item 4)
- **Where:** M5, in place of the "about 100 students" light load check (this changes Nadim's 2026-12-03 decision, so he confirms it). Still a script, not a big load-testing setup.
- **What:** simulate **300 students opening the app within one minute** (each loads their week and their booking), with about 50 of them trying to book the same few slots at once. That's the worst moment: right after the link goes out in Pronote at the launch. Only the database is tested. The website's files come from Netlify's network, and loading them 300 times would use up credits for nothing. One real page load is measured on its own, as `docs/architecture.md` 12 already plans.
- **Where it runs:** on `cio-dev` with fake accounts made for the test and deleted afterwards. A cloud thread may not write to `cio-dev`, so it is a run **Nadim starts by hand**, like « Send to cio-dev ». If it becomes a GitHub workflow, the pull request says so in its title.
- **Tool:** a plain Node script first. Any new library (e.g. a load-testing tool) needs Nadim's OK.
- **Done when:** no errors other than the expected « créneau déjà réservé »; exactly one winner per slot; 95% of answers in under 2 seconds (proposed target); no free-plan limit hit (connections, requests); the numbers are written in `docs/session-log.md`.
- **Who does what:** Claude writes the script and reads the results. Nadim starts the run.

### R5. The school's written OK on the data (item 5)
- **Where:** start now, because the school is the slowest step. Send in the first school week (from 4 January), so the answer comes back before the M5 gate. **No real student signs in until this OK is received** (to add to the M6 gate once Nadim confirms).
- **What:** a one-page « Fiche données » in French, following `docs/brand.md`. It says what is stored (the list in rule 2, as it is today), why, who sees what (students: only their own booking; the counselor: her bookings), where (Frankfurt, EU), for how long (deleted at the end of the school year, by itself), which outside services handle it (Supabase, Netlify, Google), what Supabase's sign-in keeps by itself (decided 2026-12-04), and whom to ask to have data deleted. It closes with one question: does the school want parents informed, and how? That's the school's call, not ours.
- **Done when:** the proviseur or the censeure replies in writing with "OK" (an e-mail is enough); the reply is kept privately (names in `CLAUDE.local.md`, never in the repo); the decision is in `docs/decisions.md`; any change the school asks for is made before the pilot. **If the data list changes after the OK, the sheet goes back to the school.**
- **Who does what:** Claude drafts the sheet. Nadim checks it and sends it. The school signs off.

### Where these land in the order
| When | Step |
|---|---|
| Now → first school week | R5 drafted and sent |
| After M3 (likely mid-January) | R1 phone test (needs IT's test accounts) |
| M5 | R2 error alerts, R3 rollback written and rehearsed, R4 load test at 300 |
| M6 gate | R5's written OK received; R1's blocking items fixed; the backup question in R3 answered |

## Parked (not scheduled: bring each back at the milestone shown)
- **Promotion at launch (M7):** QR code on the counselor's desk (« réserver un RDV en ligne »); posters outside the CCC, on the DDP 2nd-floor wall and outside her office; NFC sticker on her desk; NFC cards for her, Nadim and Khaled. _(Nadim, 2026-11-24)_
- **Promo video at launch (M7):** short SaaS-style video of how it's used and its benefits, for the CPF Instagram and website. _(Nadim, 2026-11-11)_
- **Counselor analytics** (after launch), planned with Bklit UI.
- **Counselor announcements** (after launch).
- ~~**Double sessions**~~: decided 2026-12-18 as the longer appointment (`docs/v1-scope.md`, Student side, item 8).
- ~~**Night shift, more than one step a night (M2)**~~: decided 2026-12-24, two a night in two sections (`docs/sections.md`). Was: in M1 every step builds on the previous one, so one pull request a night is right. In M2 the screens are independent: let the night build up to 2–3 small pull requests, each on its own area, none stacked on an unmerged one, stopping at any Codex checkpoint. Change the night shift prompt in `docs/cloud-project.md` and in claude.ai together. _(Nadim, 2026-12-18)_
- **Full counselor system** (long term, after booking is live and used): per-student session notes in the app, then AI that tracks each student's target universities, deadlines and requirements and reminds her. ⚠️ This conflicts with rule 2 (never store session notes) and with what we promised the administration (« aucune note d'entretien »). It needs a new, written approval from the school and a privacy review first. _(Idea from a startup founder, Nadim 2026-11-28)_
- **[PROPOSAL] Poppins font** (used on the CPF website). Breaks rule 8 unless Nadim approves.
- **BUILT (2026-12-20, `.github/workflows/send-to-cio-dev.yml`, `docs/runbook.md`): a « Send to cio-dev » button and a drift check (right after Codex checkpoint #2):** a GitHub Action, started by hand only, that applies the repo's migrations to `cio-dev` (`supabase db push --linked`), since Nadim's PC can't run the Supabase CLI (Smart App Control); and a weekly check that turns red if `cio-dev` differs from the repo (someone changed it in the dashboard). Needs a Supabase access token as a GitHub secret. _(Approved by Nadim for later, 2026-12-19)_ **To widen later:** the check compares `public` and `private` only; the triggers on `auth.users` and `auth.identities` arrived with sign-in (2026-12-22): add a check that all nine are there and switched on (not a comparison of the whole `auth` schema, which Supabase changes by itself; asked again by Codex #3 S12; until then the runbook's step 3 checks by hand and `50_sign_in` in CI), and check the `cron` jobs when they arrive (M4).
- **Supabase CLI: `db advisors` is planned for deprecation** in favour of `supabase issues`. When a CLI update removes it, switch `npm run db:advisors` (CI) to the new command. _(2026-12-19)_
- **The day the school pays for Supabase Pro (production):** the checklist in `docs/supabase-pro-checklist.md`. Claude brings it up as soon as Pro is mentioned. _(Nadim, 2026-12-19)_
- **End-to-end tests** (`npm run e2e` with Playwright as a dev tool): approved in principle by Nadim (2026-12-03), now scheduled in M2. Show him the exact package and version before installing.
