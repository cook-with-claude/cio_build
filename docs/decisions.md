# Decisions

_Newest first. Only what Nadim, the counselor or the school decided, with the date and what it replaces. Proposals don't go here. Decisions before 2026-11-15 are recorded inline in `docs/v1-scope.md` and `docs/rules.md` (each marked DECIDED with a date) and in `docs/archive/session-log-demo.md`._

## 2027-01-02: one yes is enough for what is already agreed
- **Building what is already in the agreed plan needs one yes to merge, from Nadim or Khaled,** the database and sign-in included, once the tests, the reviewer agents and the Codex checkpoint are done (Nadim). A second yes on something both already agreed adds a wait, not a check. Replaces « big things need a verdict from both » (2026-12-26).
- **Both still decide** on a big new decision or a change to the plan, on money, on the hard rules, and on anything hard to undo or that touches real students' data. The list: `docs/morning-brief.md`.
- **The other one is told after each merge.** The first ones: PR #79, #91 and #99.

## 2027-01-02: the sign-in screens are less round
- **Version B: corners of about 12 px for the panel and 8 px for its buttons, Google's included** (Nadim, rule 8). Replaces the rounder corners of `docs/mockups/connexion.html`. The rest of the app keeps the corners of `demo-final`.

## 2027-01-01: Claude Code runs the Codex reviews itself
- **From the terminal of the PC, from the prompt to the corrections, the push and the pull request; then Nadim merges** (Nadim; Khaled's way of working). Until the reviews in the cloud are adopted, if they are. Replaces copying the prompt and the answer by hand.
- **High effort, never fast mode** (Nadim). Extra High only for the two reviews of the whole app, before the pilot and before the launch. Replaces Extra High at every checkpoint (2026-12-27).
- How: `docs/codex-review.md`, « How ».

## 2026-12-30: two questions from Codex about the e-mails (PR #79)
- **One e-mail to the counselor for every closure that waits,** with the right reason beside each date, not one per closure (Nadim).
- **A student who books the same time again no longer gets the old « annulé »** if it hasn't left yet: only the e-mail about the new appointment (Nadim). The same for a refusal.
- **The French for a longer time already lost is approved** (Nadim): « La durée de 50 minutes n’est plus possible : si votre demande est acceptée, le rendez-vous durera 25 minutes. »

## 2026-12-30: the counselor's two mockups, and a shortcut
- **« Ajouter un rendez-vous »: version A,** a third choice next to « Temps protégé », then the time in the calendar (Nadim; `docs/mockups/ajouter-rendez-vous.html`).
- **« Annuler les rendez-vous de la journée »: version A,** a link under the day's name (Nadim; `docs/mockups/annuler-journee.html`).
- **Three differences from `demo-final` are kept on her side** (Nadim, rule 8): « Cette semaine » under the week's title; after she cancels an appointment, the window closes and a short message says so; a « Fermer » or « Retour » button in the appointment's window.
- **Boxes and buttons react to the mouse like in the demo,** everywhere (Nadim).
- **« Fermer toute la journée » keeps its name** (Nadim): the tour explains that it keeps the appointments.
- **Ctrl + click on a slot makes it « Temps protégé »,** and she can pick another key in « Réglages » (Nadim). A first-time tour will show it to her (`docs/roadmap.md`, Parked).
- **More for her and for the students, before the pilot** (Nadim), once the screens are connected: click and drag over several slots, Ctrl + Z, printing her week (asked to the counselor by Nadim: she said yes), « Ajouter à mon agenda », and light or dark for the students. The list: `docs/roadmap.md`, Parked.
- **Her « Réglages » get a « Raccourcis » section** listing every shortcut (Nadim); the first-time tour shows them too.

## 2026-12-30: Codex by hand for now, and Supabase Pro before the pilot
- **Codex checkpoints stay done by hand until Khaled's test in the cloud (PR #86) is finished** (Nadim). If the results are good, they move to the cloud; decided then.
- **Until then, a Codex review on GitHub (`@codex review`) never counts for a checkpoint** (Nadim). Khaled tests two cloud ways, the ping and the set time: one is adopted if it works well and really runs the best model at the right effort.
- **Supabase Pro is needed before the pilot** (Nadim), for the backups and so that the project never pauses. IT is working on it. Replaces the pilot on the free plan. The school pays, never the builders.

## 2026-12-27: the model for Codex reviews
- **Wherever the ChatGPT model can be chosen, it is GPT-6.3 Astra, at High effort or more** (Nadim). Where that is possible, and how: `docs/codex-review.md`, « The model ». Replaces « best model » (2026-12-26); Extra High stays for the checkpoints run by hand.

## 2026-12-26: one brief for both, and two verdicts on big things
- **Nadim and Khaled get the same brief at 09:35 (the morning recess), on the whole project,** instead of one each on his own agents (Nadim). Khaled's night shift starts nothing new after 09:00 (was 10:00).
- **Big things need a verdict from both; small ones need one yes, from either,** whoever's agents did the work (Nadim). Both agree: Claude merges. They differ: they talk first. Verdicts are kept on GitHub.
- **After 24 hours without the other's answer, one yes is enough,** except for the database, sign-in, students' data and the hard rules. All of it: `docs/morning-brief.md`. Replaces « each says yes for his own night shift ».

## 2026-12-26: simple work doesn't wait for a review
- **Nadim and Khaled still review each other's work, but whoever made a simple change can merge it himself** (Nadim), after the usual checks. What counts as simple: `docs/sections.md`, « Reviewing and merging ». Loosens « the reviewer merges » (2026-12-24).

## 2026-12-26: two night shifts, and Codex on GitHub
- **Khaled gets his own night shift, at 05:00 Beirut,** for the counselor screens: one step a night, coordinator and threads on Opus 5.6, threads at high effort (Nadim). Nadim's stays at 00:00, with the two other sections.
- **Codex reviews on GitHub, with Khaled's subscription, once a test has worked** (`docs/codex-review.md`). One review; a second only for important or uncertain corrections. Claude makes the corrections, not Codex. Best model at extra-high effort if it can be chosen.
- **Once that works, simple night work merges by itself; the rest waits for a yes from the phone** (list in `docs/codex-review.md`). Each says yes for his own night shift. Replaces, for night work, « the reviewer merges » (2026-12-24).

## 2026-12-26: the look of sign-in, and answers for the next steps
**The look** (`docs/mockups/connexion.html`, approved by Nadim):
- **The signed-out screens are one large white panel over a photo of the school,** on phone and laptop, in the spirit of the school's Moodle. Replaces the small card of the first mockup.
- **The photo is the courtyard, from the « Le campus » page of the CPF's website.** The school agreed to its use (told by Nadim). Nobody is visible on it. It is an exception for these screens only.

**Answers** (Nadim):
- **`@supabase/supabase-js` 2.121.0 can be installed** for sign-in.
- **50-minute appointments are in the pilot.**
- **« Liste définitive » on screen matches the e-mail exactly.**
- **Claude adds the closed days and the server's clock for the counselor's screens,** in a small pull request with its own Codex checkpoint.
- **« Annuler la journée » sent again after a lost connection cancels the whole day,** an appointment made in between included (Codex's question on PR #73).
- **The timed job starts switched off.** The runbook has a line to switch it on, and the alarm treats « off » as a fault in production.
- **The e-mails** (`docs/emails.md`, questions 1 to 4): students can't reply; they are told that an unanswered request is accepted automatically; the counselor's « demandes en attente » leaves at 8:00 every day, only if something waits; no e-mail when only the extra 25 minutes are refused.

## 2026-12-25: the server remembers each timetable tap
- **Each tap on « Enregistrer » or « Supprimer » (the student's timetable) leaves a random id, which button, and when** (Nadim, on PR #60; found by Codex, B2), so a tap sent again never undoes a newer one. Added to the list of stored data (`docs/rules.md`, rule 2), with its limits.

## 2026-12-25: the app's name and logo are provisional
- **The CPF has not validated a name or a logo; both can change to suit the school** (Nadim, told to IT). He proposes **« RDV-CIO »** in place of « Rendez-vous d'orientation ». The app's screens keep the current name until the CPF answers.
- **The production Supabase project and the Netlify site are created now, on the free plans, with the CPF owner account** (Nadim), without waiting for the school's answer on Supabase Pro.

## 2026-12-25: one exception to the lock on merged migrations
- **A calendar file with a wrong day, already on `main` but never sent to any project, may be deleted,** on Nadim's word only (Nadim; found by Khaled's review of PR #63). Its name goes on a short list in `scripts/merged-migrations.mjs`, in the same pull request. Everything else stays locked.
- **« Liste définitive » keeps a request declined at the cutoff, even if the counselor then closes that slot** (Nadim, on PR #65): she still sees that the student had asked.

## 2026-12-24: goals and limits rather than steps
After reading Anthropic's guides for Claude Opus 5.6 (Nadim):
- **Instructions for Claude give the goal, the limits and the proof expected,** and list steps only where the order matters. The night shift's texts are rewritten that way (`docs/cloud-project.md`).
- **The superpowers plugin is off for this project,** on Nadim's PC and in the cloud (there, Nadim turns it off himself: `docs/STATUS.md`). It forbids building before a design is approved; here, Claude writes the plan in the pull request, then goes.
- **A migration already on `main` is locked by a program,** no longer only by a written rule (`scripts/merged-migrations.mjs`, before Claude's edits and in CI).

## 2026-12-24: shorter instructions for Claude
- **`CLAUDE.md` and the routines keep only what protects something or can't be found in the repo** (Nadim). Numbers and lists live in `docs/rules.md` only: copies had gone stale.

## 2026-12-24: three sections side by side
- **After a short foundation, the pilot is built in three sections at the same time:** student screens, counselor screens, jobs and e-mails (Nadim). The six rules that keep them apart are in `docs/sections.md`. Replaces "one step at a time, each waiting for the last merge".
- **A Codex checkpoint blocks its own section and what needs it, not the whole project** (Nadim). Replaces "don't start the next step" of 2026-12-02. Nothing is merged before its findings are handled, as before.
- **The night shift builds up to two steps a night,** in two different sections (Nadim). Replaces one step a night, and stopping whenever an earlier pull request was open.
- **Nadim and Khaled review each other's pull requests, and the reviewer merges** (Nadim). If the other is away, Nadim merges after the same checks. Codex stays at the checkpoints.
- **Khaled takes the counselor screens; Nadim and the night shift take the other two** (Nadim; to confirm with Khaled).

## 2026-12-23: Codex checkpoint #4 answers (the closure line and the calendar import)
Nadim's answers to the questions of `docs/reviews/2026-12-23-closure-line.md`:
- **When a school year gets shorter, the counselor's free times on the days taken out are removed, and don't come back by themselves** (Q2). If the days come back, she opens them again, so nothing becomes bookable without her choosing it. Her protected time stays.
- **The name of a closure comes from a fixed list** (Q3): « Fermeture exceptionnelle », « Grève », « Intempéries ». Students read it, so nobody can type a person's name or a private reason.
- **A second, short Codex pass on the fixes before PR #57 is merged:** they changed much of the code Codex had read.

After that second pass (`docs/reviews/2026-12-23-closure-line-second-pass.md`):
- **The year-end deletion waits 7 days after the last day of school,** so a mistake in the calendar can be corrected before every account and booking is erased. The data stays one week longer.
- **PR #57 is merged once the reviewers and GitHub's checks are green,** with no third Codex pass.

## 2026-12-23: Codex checkpoint #4 answers (the rest of the counselor's actions)
Nadim's answers to the questions of `docs/reviews/2026-12-23-counselor-day-and-settings.md`:
- **« Copier la semaine précédente » into an empty week is an exact copy: it keeps the copied week's slot length** (Q1), even if she has changed « Durée d'un créneau » since. As in the demo. Her settings will say so (M3).
- **When she cancels a meeting given in person and closes its time, a time she had protected before is protected again** (Q2), so « Ouvrir toute la journée » doesn't offer it to students.
- **A holiday moved back to a school day follows the cutoff hour in force** (Q3), like any other day.

## 2026-12-22: Codex checkpoint #4 answers (the counselor's first actions)
Nadim's answers to the questions of `docs/reviews/2026-12-22-counselor-actions.md`:
- **Once a longer appointment can no longer be given, she no longer sees the reason the student gave for it** (Q2). She sees it while the request waits, and once she has given the 50 minutes.
- **When two of her devices change the same time, her last click wins** (Q3). The app doesn't refuse a click because a screen was out of date: that would be extra work for her.

## 2026-12-22: Codex checkpoint #3 answers (sign-in)
Nadim's answers to the questions of `docs/reviews/2026-12-22-sign-in.md`:
- **A sign-in lasts until 30 days without opening the app** (Q2), like Moodle and Pronote, which only ask again after a long time. Someone who uses the app stays signed in. Not built yet: with the sign-in screen (M2), before any real booking can be read. Replaces "a session never ends" (`docs/architecture.md` 4.1, point 5).
- **A student whose class is corrected keeps their appointment** (Q3), even one the right class could not have booked. It is rare, and the counselor can cancel it. No change: the database already does this.
- **The two builders' first names may stay in the public docs** (Q5).

## 2026-12-21: Codex checkpoint #4 answers (`book_slot`)
Nadim's answers to the questions of `docs/reviews/2026-12-21-book-slot.md`:
- **The daily limit counts bookings, not attempts** (Q1): at most 5 successful bookings per student per 24 hours, cancelled ones included; a refused attempt sends no e-mail and isn't counted. Only the wording of the 2026-12-08 entry changes.
- **A second tap with other choices gets the first booking back, as it is** (Q2): its real topic and length are in the answer, and the screen shows what comes back.
- **Accepted: an id of a slot deleted since gets « créneau indisponible »** where a slot still there gets the day's answer (the leftover of B5; the student only has that id from an earlier week view).
- **Emoji that carry a hidden variation selector (❤️, ☺️, ✌️) stay refused in free text** (as `private.is_clean_text` has done since Codex #2), and the screen now says so: « Ce texte contient un caractère non accepté. » (new sentence approved).

## 2026-12-21: Codex reviews offline, from the local folder
- **Codex runs in Local mode on the project folder, with the branch checked out, and its prompt tells it to work offline** (no `gh`, no fetch, no GitHub sign-in; it compares with `origin/main`). Why: the reviewers use Codex accounts that can't sign in to the project's GitHub, and Codex kept asking. Saying no already worked, because it fell back to the copy on the PC, but that copy could be older than the pull request. So Claude Code fetches and checks that the local branch matches the PR's latest commit before each review. Written into `docs/codex-review.md` (Nadim).

## 2026-12-20: Codex checkpoint #4 answers (time rules)
Nadim's answers to Codex's questions on the time rules (`docs/reviews/2026-12-20-time-rules.md`):
- **Moving the cutoff hour earlier, past the moment, closes the day at once; its « Liste définitive » goes 5 minutes later** (Q1). Example: hour 15:00; at 14:00 on Monday she picks 13:35: Wednesday closes at 14:00 and its list is due at 14:05 (not the overdue 13:40). `update_settings` records it in `private.days_closed`; moving the hour back afterwards doesn't reopen it. Completes « a closed day stays closed » (architecture decision 19).
- **Fixed now, before the pilot, in this branch** (S1, S2): 13:35 is in her « Heure limite » list and is the default; the student and counselor help texts describe the new rule (Saturday for Monday, Sunday for Tuesday, weekends and breaks included; the same-week rule).
- **Student day note for the same-week rule: « Réservable demain avant 13h35 »** (her hour), with a clock icon, instead of « Réservations closes », which stays for days past their cutoff (S2; `docs/v1-scope.md` asked for a note).
- **Days after the last listed school year read « Calendrier scolaire non disponible »** (Q2), in the place and look of the holiday labels.

## 2026-12-20: Q1/Q2 weeks set once per school year, for everyone
- **Which weeks are Q1 and which are Q2 is set once per school year, for the whole school** (Nadim), not asked to each student as in the demo. It is the same for every class in Pronote, so students have nothing to answer and can't get it wrong. Stored with the school year (generated from `src/data/schoolCalendar.js`, like the calendar), and Nadim sends it with the new calendar each year. Replaces "ask the student which week it is now" (`docs/edt-import-spec.md`, 2026-10-29). Still to check with the school: whether the alternation continues through holidays and breaks (the demo assumes it does).
- **A week emptied of all its slots counts as not prepared again** (Nadim, "sure", answering Codex #2's question 2): her current slot-length setting applies to it. Cancelled bookings keep their own times.

## 2026-12-20: Codex reports, it doesn't fix
- **Codex reviews and reports only; it doesn't change files or make branches. Under a finding it may add a short suggested fix (a diff)**, which Claude Code checks, then applies, adapts or rejects (Nadim). Why: the fixer would have no second reviewer, some findings need checking or Nadim's decision first, and a second branch on the same migration would conflict. Written into `AGENTS.md` (Code Review Rules) and the prompt in `docs/codex-review.md`. If Nadim sides with Codex against Claude on one finding, he may ask Codex to write that one fix on its own branch, for Claude to review.
- **Codex setup:** `AGENTS.md` holds a Code Review Rules checklist; Supabase's two skills installed for Codex at user level (Nadim's order; Khaled runs the same command, `docs/codex-review.md`).

## 2026-12-19: Khaled's access: Supabase yes, Vercel no
- **Khaled gets `cio-dev` (Supabase, role Developer), not the Vercel team** (Nadim). Vercel only hosts the test previews (the live app is on Netlify), and the free Vercel plan can't add members; Khaled runs the app on his PC (`npm run dev`) and Nadim opens previews. Supabase access is needed because Khaled works on the backend. Replaces "invite Khaled to the Vercel team" (session 27, 2026-12-08).

## 2026-12-18: the proviseur's go, and the counselor's answers to the rules e-mail
Three e-mails on 2026-12-17/18, right after IT's answers (reported by Nadim). Everything below is accepted by Nadim ("record everything"), and applied the same day to `docs/rules.md`, `docs/v1-scope.md`, `docs/architecture.md`, `docs/roadmap.md` and `CLAUDE.md` (Nadim's order). Not yet in the demo code (M1–M3). Codex checkpoints #2 and #4 review the design changes before the first tables.
- **The proviseur gives his formal agreement to start as soon as possible** (reply to all). Replaces the agreement in principle of 2026-12-02.
- **Approval mode: on, and an unanswered request is accepted at the cutoff** (the counselor; she may be too busy to answer, and the student shouldn't lose the slot). **She can still refuse it afterwards.** Replaces "declined automatically at the cutoff" (2026-10-24/26) and its « n'a pas pu être validée à temps » message. Approval mode stays in the pilot (2026-12-08). How "refuse afterwards" works (until when, which e-mail) is to be designed; it is a design change for Codex checkpoints #2 and #4.
- **Weekend lists: yes,** holidays included (the counselor: she uses them to plan her week). Closes the "to confirm" item of 2026-12-02. No change.
- **Cutoff hour: 13:35 instead of 15:00** (the counselor: she leaves around 15:00; 13:35 is the bell that ends the students' pause méridienne; she first said 13:30, then confirmed 13:35). It is the one « Heure limite » setting, so it moves the same-week rule, the 2-day cutoff and her « Liste définitive » (then at 13:40). Not an allowed value today (whole hours only, in the demo and in the schema).
- **Google Calendar: yes, busy/free only** (the counselor, once told the app sees only « occupé » or « libre », never what an event is). She keeps work and personal events in one calendar. Matches the design (`architecture.md` 11); M4b.
- **Cancelling until the session starts (with a reason): yes** (the counselor). No change.
- **App title: « RDV au CIO »** (the counselor). Small screen change (rule 8), approved by Nadim.
- **Booking only 2–3 weeks ahead:** already the rule (today + 14 days). No change; tell her.
- **The 7:45 slot is closed by default, like protected time, and she can still open it** (the counselor: time to arrive, settle in and launch the day's urgent work).
- **Longer appointments: a student can ask for two slots in a row (50 min with 25-min slots), never more** (the counselor). **No new e-mail for her** (the counselor): the request shows in the app and counts in her existing « requests waiting » e-mail. New V1 scope (Nadim). Details (Nadim):
  - only when the next slot is open and free and between the same two bells;
  - **the next slot stays bookable by other students** until she grants the longer time; if another student books it first, the request becomes a normal 25-min one;
  - she answers « 50 min », « 25 min » or « Refuser »;
  - **unanswered at the cutoff → accepted at 25 min** (option a: she gives 50 minutes only to students she chose);
  - **after Codex's review (Nadim, same day):** approval mode is **on by default**; longer appointments only in **weeks of 25-min slots**; with approval mode off, « Refuser » on a confirmed booking declines **only the extra time**; the student gets a short « Votre rendez-vous passe à 50 minutes » e-mail, and the **7:00 reminder states the length**;
  - **friction, honestly** (Nadim): no checkbox, but a discreet link « Besoin d'un rendez-vous plus long ? » to one short screen saying she decides, and a **required reason from a fixed list** (« Plusieurs sujets à aborder », « Dossier de candidature à préparer », « Décision d'orientation importante », « Autre »); with « Autre », **30 characters at most**, under « N'écrivez rien de personnel ». She sees the reason. Rule 2 updated. (Nadim's first idea, a form nobody reads, was dropped: a student could write something serious that nobody sees, and a fake form loses students' trust.)

## 2026-12-17: one source of truth for the three Claudes
- **The repo is the single source of truth** (Nadim). Claude Code (local) is the only one that records decisions and news, through a pull request; the night shift and the chat project read `main`. Details: `docs/cloud-project.md`, "One source of truth".
- **The chat project reads the repo, read-only** (Nadim; replaces "never connected to the repo" of the same day, below). The risk that rule guarded against was real names flowing *into* the public repo; reading from it carries none. The chat still never writes to the repo.

## 2026-12-17: IT's answers to the technical questions
CPF IT answered our e-mail of the same day in writing (reply to all, administration copied); the follow-up points below were agreed the same day (reported by Nadim).
- **The app is registered « Interne » in the CPF Google Workspace,** with only the permissions it needs: `openid`, `email`, `profile`, `calendar.freebusy`, plus **`calendar.events.owned`** (write bookings into her work calendar) and **`gmail.send`** (agreed in the follow-up). Unblocks the CPF-only sign-in, reading her busy times and writing events (M4b).
- **E-mails go out from a CPF mailbox** provided by the school (Gmail API option, `docs/architecture.md` section 10). This settles the e-mail service question (rule 5: no extra cost). The mailbox address goes in `CLAUDE.local.md` only.
- **Data stored on a European, GDPR-compliant server.** The production Supabase project will be in Frankfurt (eu-central-1), like `cio-dev`. Settles the region question.
- **Class and level:** CPF accounts sit in per-level organizational units, updated before each school year, but IT will set up their use only in a later phase. **For the pilot, students pick their class once from a fixed list** (option c, `docs/architecture.md` 4.2), with IT's permission, as Nadim's fallback of 2026-12-08 required. Replaced by the units before the launch if IT has set them up.
- **Subdomain: `rdv-beyrouth.cpf.edu.lb`** (IT's suggestion: generic, so it stays valid if other services use the app later). IT creates it once we send the `….netlify.app` name of the site. Replaces "name still open" (« orientation » was rejected).
- **One CPF account owns every service** (Supabase, Netlify, Google Cloud). Its address is in `CLAUDE.local.md` only (public repo). **Still open:** who holds its password and how the builders get access.
- **Supabase Pro (25 $/month):** not decided; IT is in contact with Supabase. The pilot runs on the free plan.
- **After June 2027:** the builders keep maintaining the app; IT may take over once it is stable. This reopens Q8 (production dashboard for IT only): maintenance may need builder access. To settle with Nadim and the school.
- **The Netlify site moves from M5 to M1** (Nadim): IT needs its `….netlify.app` name to create the subdomain, and production sign-in needs the address. Created without publishing, so no credits. `docs/v1-scope.md` and `docs/roadmap.md` updated to match (Nadim's order).

## 2026-12-17: cloud build project (night shift)
- **A claude.ai Project "CIO build" builds V1 at night** (Nadim): a scheduled task at 00:00 Beirut takes the next unblocked step, builds it test-first, runs the reviewer agents, gets CI green and opens a pull request; it never merges, stops at Codex checkpoints, and stops starting work after 06:30. Setup and exact texts: `docs/cloud-project.md`.
- **The private chat project stays separate and is never connected to the repo** (Nadim), because it holds real names and the repo is public. _(Changed the same day: it reads the repo, read-only; see "one source of truth" above.)_
- **Threads may read the development Supabase project but never write to it** (Nadim kept the Supabase connector on); database changes go only through migration files.

## 2026-12-17: pilot date
- **The pilot targets the second half of January 2027** (Nadim; replaces the working date Mon 4 Jan 2027, the first day back). M1 hasn't started and the school's answers aren't in, so the Christmas break goes to M1 and M2. The real date is still set with the school.

## 2026-12-08: meetings given in person (session 28)
- **« Ajouter un rendez-vous » is in V1 and in the pilot** (Nadim). Walk-ins stay possible after the launch too, so when she gives a student a time face to face, she records it and nobody can book it online. Replaces "she closes the slot herself" (the pilot briefing, from Khaled's review item 11 / R13).
- **The student's name is typed by her, optional, short text** (Nadim): not linked to an account, so no e-mail or reminder. Without a name it shows « Rendez-vous en personne ».
- **Topic optional, from the fixed list** (Nadim).
- **`docs/rules.md` rule 2 lists the typed name**, deleted at year end with the bookings (Nadim).
- **Details confirmed** (Nadim, after PR #23): the name is at most 40 characters; « Autre » isn't in her topic list; she may put a meeting on her protected time; the student rules (cutoff, same-week, horizon, Terminale only, one booking, approval mode) don't apply to her.

## 2026-12-08: the pilot (session 27, later)
- **Approval mode is in the pilot** (Nadim; replaces "not in the pilot unless she wants it"). Its e-mails (request sent, accepted, refused, declined automatically) are pilot e-mails too.
- **The pilot is open to every CPF account,** as for the launch (Nadim; closes Khaled's review item 9, no pilot list).
- **Fallback for the class: option c, for the pilot only, and only with IT's permission** (Nadim). If IT hasn't said by mid-December where the class comes from, students pick their class once (`architecture.md` 4.2), but only if IT agrees; it is replaced by IT's source before the launch. The question goes in the IT message.
- **She is told when requests are waiting: at most one e-mail a day, only when some are waiting** (Nadim; answers the open question on approval mode). The time of day and the wording are shown to Nadim at M4.

## 2026-12-08: Nadim's answers to Khaled's review (session 27, `docs/reviews/2026-12-08-architecture-khaled.md`)
- **Moving a booking (« Déplacer ») is not in the pilot and is marked not finished** (Nadim). She can't see when the student is free, so today a move is blind. Before it is built, decide how a move checks the new time suits the student, using what the pilot shows. In the pilot she can only cancel. It comes back before the launch.
- **The timetable import stays optional** (Nadim, after weighing making it compulsory so moves could be checked).
- **Her e-mails go to one address** of her counselor accounts, stored as a setting by the runbook (Nadim, review item 1). The real address is in `CLAUDE.local.md` only.
- **Bookings are read only through server functions that apply the effective status** (`my_bookings()`, `counselor_bookings()`), never straight from the table (Nadim, item 3).
- **Her addresses are stored before her first sign-in,** so she lands on the counselor screen the first time (Nadim, item 4).
- **Pilot e-mails:** confirmation, « annulé » by her, late-cancellation notice to her; the 7:00 reminder if ready (Nadim, item 7). The « Liste définitive » e-mail too (see below).
- ~~**Approval mode is not in the pilot, unless she wants it in January**~~ (Nadim, item 8; **replaced later the same day: approval mode is in the pilot**, see above). The schema keeps its statuses. Switching it off leaves waiting requests as they are (item 6).
- **« Annuler les rendez-vous de la journée » is added to V1 and the pilot** (Nadim, item 10): one action cancels a day's bookings with the kind e-mail. The same server function handles sudden closures from one runbook line, with no publish, and Q12 (item 2). Its look is approved by Nadim before it is built.
- **Pilot success measures** written in `docs/roadmap.md` (Nadim, item 12).
- **M0 is done; the Netlify site moves to M5** (Nadim).
- **Accepted from the review:** `calendar-sync` is started by the tick (item 5, M4b); "used" defined for the year-end deletion; the Gmail password risk and `cio-dev` on the handover list; the new race tests R8–R12; walk-ins mentioned at the pilot briefing; `.claude/` ignored by the linter; `.env.example` at M1 (Nadim).
- **After Codex's review of these decisions** (`docs/reviews/2026-12-08-architecture-decisions.md`, all 12 findings fixed; Nadim): her **« Liste définitive » e-mail is required in the pilot**, as rule 4 says (replaces "if ready"); when she cancels her day, **sessions already started are never cancelled**; a closure or new holiday that cancels nothing **sends her no e-mail**.
- ~~**Still OPEN: who can sign in during the pilot**~~ (item 9). **Decided later the same day: open to every CPF account**, see above.

## 2026-12-05: quality audit (session 25)
- **Built-in app browsers:** students who open the link inside an app where Google refuses sign-in (Instagram, possibly Pronote, Moodle) see a short screen telling them how to open it in Safari or Chrome (Nadim). Built at M2; wording and look approved by Nadim then.
- **Alarm when the app stops working:** a "dead man's switch" on a free outside service (CPF account, no data in the pings), replacing the GitHub scheduled check idea (Nadim). Exact service picked at M5.
- **Maintenance switch and outage plan** at M5 (Nadim).
- **No privacy notice page** in the app (Nadim).
- **The administration is asked who at CPF handles the declaration under Lebanon's Law 81/2018**, in the on-hold IT/administration message (Nadim).
- **Node 24 everywhere** (CI, Netlify, Vercel), since Node 22 ends in April 2027 (Nadim).
- **`main` must be up to date before merging** a pull request (GitHub "require branches to be up to date") (Nadim).
- **Dependabot's minor and patch updates of 3 Dec merged** (PR #11, tests and build checked) (Nadim).
- **Minimum pilot written down** (`docs/roadmap.md`), with Mon 4 Jan 2027 as a working date until the school sets one (Nadim).
- **`docs/rules.md` rule 9 now says "the counselor accounts"** (Nadim), matching the 2026-12-04 decision.

## 2026-12-05: pipeline safety
- **`main` is protected on GitHub** (Nadim): changes go in only through a pull request whose CI (`check`) is green; no force-push, no deletion; the rule applies to admins too. No approval required, so one builder can still merge alone (the other reviews when he can).
- **The `demo-final` tag is frozen by a GitHub ruleset** (Nadim): it can't be moved or deleted.
- **No CodeRabbit** (Nadim): it would be a third AI reviewer next to Claude's agents and Codex, for little gain. CodeQL (GitHub's free code scanner, on since 2026-12-03) stays.
- **The IT message waits for the administration's answer** to the 2 Dec e-mail and dossiers (Nadim); reminder to the CPE if no answer by 10 Dec.

## 2026-12-04: development database
- **Development Supabase project `cio-dev` created** in Nadim's personal Supabase org, free plan, Frankfurt, fake data only (Nadim). His `goalzone` project paused to stay within the free plan's two active projects.

## 2026-12-04: approvals on the technical design (`docs/architecture.md`, sections 17–18)
- **Choices 1–5 and 17 approved** (Nadim): writes only through database functions; the rules in JS and SQL kept in step by shared examples; the JS files stay the source for the calendar, topics and bell grid; one tick every minute; e-mails through an outbox; student accounts deleted at year end.
- **E-mails are personal** (Nadim): each student e-mail greets the student by name and says what the booking is about and when. No generic same text for everyone.
- **The timetable follows the account** (Nadim, replaces choice 9's "on the device"): saved with the student's account so a timetable imported on a laptop is there on the phone. Only the class / no class grid; only the student can read it, not the counselor; deleted at year end. Allowed by `docs/rules.md` (2026-10-30).
- **A student can book again from the end of their session** (Q10, Nadim).
- **Before they can book, students still see the slots** (Q11, Nadim): Première/Seconde before Toussaint, an account with no known class (should not happen; safety net), and a student who already holds a booking, with their own booking on top.
- **The remaining design choices approved** (Nadim): 8, 10, 12–16, 18–20 as recommended in `docs/architecture.md` section 17, including the limit of 5 bookings per student per 24 hours (successful bookings, cancelled ones included; refused attempts don't count: wording fixed 2026-12-21).
- **Production dashboard: CPF IT only** (Q8, Nadim). The builders work on the development project with fake data.
- **The counselor has several sign-in accounts** (Nadim): her own CPF account and the CIO office's shared addresses, all acting as the one counselor. Real addresses only in `CLAUDE.local.md`. Replaces "exactly one account" (choice 7).
- **Bookings go into her existing work calendar** (Nadim), not a separate « Rendez-vous CIO » calendar (replaces choice 21's proposal). Events are created private, so people she shares with see only « Occupé ». **Both her work and personal calendars are read, free/busy only**, close to immediately (every minute).
- **If her calendar stops syncing, booking stays open** and the maintainers are alerted after 30 minutes (Q13, Nadim).
- **A day that becomes a holiday or a school closure after bookings were confirmed:** those bookings are cancelled automatically, with a kind e-mail to each student and one line to the counselor (Q12, Nadim).

## 2026-12-03: answers on the technical design (`docs/architecture.md`, section 18)
- **Students see only « Disponible »** slots they can book, plus their own booking (Nadim). `PRODUCT.md` aligned.
- **Horizon = today + 14 days**, as in the code (Nadim). The worked-examples table in `docs/v1-scope.md` corrected.
- **The same-week rule follows her « Heure limite de réservation »** setting, 15:00 by default (Nadim). Replaces the fixed "before 15:00" in `CLAUDE.md`; `docs/rules.md` and `docs/v1-scope.md` updated.
- **The old cutoff wording** (« le vendredi pour le lundi et le mardi ») is replaced everywhere (Nadim). The two screen texts change together with the new time logic.
- **Class and level must be right each school year** (a Seconde student is in Première the next September) (Nadim). How: depends on the data source (OPEN, to IT); the design proposes deleting student accounts at year end (choice 17, not yet approved).
- **End of the school year = the last day of the official calendar,** which gets the next year's calendar every year (Nadim).
- **« Liste définitive » is sent even when a day is empty,** with a short, kind « aucun rendez-vous » wording (Nadim).
- **Calendar events show the student's name** (Nadim).
- **The message previews are removed** from the live app (« Aperçu du rappel », « Voir le message »): e-mails are automatic (Nadim).
- **Netlify publishes the live app only on purpose,** never automatically on a merge, to save credits. **All testing goes on Vercel pull-request previews** (fake data). The demo URL stays frozen (Nadim).
- **The demo URL serves the build of the `demo-final` commit itself** (Nadim's order, done 2026-12-03 with `vercel promote`).

## 2026-12-03: demo freeze, QA and stress tests
- **2026-12-03 — No permission prompts:** Claude Code acts on Nadim's direct orders without re-asking; deny rules and Codex checkpoints stay. — Nadim. (The `ask` list in `.claude/settings.json` is removed; `allow` is kept so routine commands like `npm test` never prompt; changes still go through a branch and a pull request.)
- **Demo URL frozen** (Nadim): `vercel.json` turns off Vercel deploys from `main`, so https://cio-cpf.vercel.app keeps serving the demo while V1 is built on `main`. Pull-request previews stay on.
- **Automated QA** (Nadim): end-to-end browser tests (Playwright) in CI from M2, when the screens move to real data. Not before: there is nothing real to test yet, and the `qa-tester` agent already checks screens against the frozen demo.
- **Stress tests** (Nadim): a race test on booking the same slot in M1, and a light load check in M5. No large load-testing setup: CPF's scale (about 100 students per level) doesn't need one.

## 2026-12-02: administration meeting and follow-up
- **Same-week rule (agreed with the counselor):** a day in the current calendar week can only be booked before 15:00; later weeks at any hour. The 2-day cutoff always applies too. Students can always cancel (emergencies).
- **Cutoff = exactly 2 calendar days before at 15:00, weekends and holidays included** (Nadim). Students can book during weekends and breaks; Monday closes Saturday, Tuesday closes Sunday. Replaces "last school day before" (2026-11-05). The « Liste définitive » arrives 2 days before each day, by e-mail **and** in the app. To confirm with the counselor that weekend lists suit her.
- **Codex checkpoints (Nadim):** at 8 important steps, Claude stops and asks for a second-AI review (Codex, by Nadim or Khaled) before going on. `docs/codex-review.md`.
- **Agreement in principle** from the administration for the project. Review documents (presentation file and technical file) sent the same evening.
- **Sign-in open to any CPF Google account; no named student list** (Nadim: a yearly list isn't worth keeping up). Replaces the "allowed list provided by the CPE" plan. Where name, class and level come from: to ask IT (OPEN).
- **Hosting back to Netlify Free** (Vercel's free plan is personal and non-commercial). Replaces Vercel (decided 2026-10-26).
- **CPF subdomain** agreed by CPF IT. The name is open (« orientation » rejected).
- **Backups:** ask the school to pay for Supabase Pro; fallback Supabase on CPF servers; no home-built backup.
- **Data location:** the administration mentioned a Lebanese/European rule (OPEN, to clarify before creating the production database).
- **Pilot in January 2027** instead of a February launch.
- **Google Calendar: read and write** (Nadim). Read her busy times to close them; write each booking into her calendar. Needs CPF IT to mark the app « Interne ». The dossier technique only mentioned reading: tell IT about writing when they reply. Replaces "write only" (2026-11-15) and "not in V1" (2026-10-21).
- **Demo URL frozen** on `demo-final`; `main` becomes the real app (Nadim).
- **Claude Code setup committed to the repo** so Khaled gets the same setup; real names kept in a gitignored `CLAUDE.local.md` (Nadim).
- After June 2027, maintenance or handover: still open with the school.

## 2026-11-26
- Before launch, test the app the way real users misuse it (repeated taps, tapping before load, reloading), with proper loading states, and make it production-ready, security included. Now `docs/definition-of-done.md` and `/ship-check`.

## 2026-11-25
- **No integration with Pronote or Moodle** (bought software). The app stays separate; only a link and a short description placed in Pronote, Moodle and/or the CPF website.

## 2026-11-20
- **Phase 2 starts:** turning the demo into the live V1.

## 2026-11-18
- The CPE agreed to the project and took it to the administration. Students may book during class hours (some have free periods). About 101 Terminale students.

## 2026-11-15
- **UI/UX frozen:** the live version keeps the demo's UI/UX on phone and laptop, minus demo-only parts, unless Nadim proposes changes or the school asks. Tag `demo-final`.
- Write bookings into the counselor's calendar _(superseded 2026-12-02: read and write)_.
- No fixed roles between Nadim and Khaled: both build and review.

## 2026-11-05
- Nadim and Khaled intend to keep maintaining the app after June 2027 (light upkeep), if the school wants. Code reviews with Codex on a branch, checked by Claude Code.
