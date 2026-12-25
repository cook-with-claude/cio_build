# V1 scope: the live app
_Last updated: 2026-12-25. Was the scope of the clickable demo until 2026-11-20; the demo is frozen at the git tag `demo-final`._

**Labels**
- **DECIDED**: agreed by Nadim. Build it.
- **VISION**: promised in `vision.md`, still to validate with the counselor. Build it, and keep it easy to change.
- **OPEN**: not decided. Ask Nadim before building. If it's needed for the demo, make it a setting.

## Phase
- **DECIDED (2026-11-20):** phase 2 = turning the demo into the real, live V1 (real sign-in, database, e-mails). The administration agreed in principle on 2026-12-02; the proviseur gave his formal agreement on 2026-12-18.
- **DECIDED (2026-12-02):** a **pilot** with the counselor in **January 2027** (target: the second half of the month; Nadim, 2026-12-17), then the launch (date set by the school). Milestones: `docs/roadmap.md`.
- **DECIDED (2026-11-15):** the live app keeps the demo's UI/UX on phone and laptop exactly (tag `demo-final`), minus the demo-only controls (`rules.md`, rule 8).
- Everything below marked VISION or DECIDED was built in the demo and is now built for real. Where an item says "in the demo, show it on screen", the live app sends it by e-mail (see Messages).

## Sign-in and accounts
- **DECIDED (2026-12-02):** Google sign-in, open to **any CPF Google Workspace account** (the school's domain), checked by the server, not only by the screen. **No named student list** (replaces the "allowed list provided by the CPE" plan in the dossier technique).
- **DECIDED (2026-12-04, Nadim; replaces "exactly one account" of the dossier technique):** a short list of counselor accounts (her own CPF account and the CIO office's shared addresses) all act as the one counselor. No passwords stored. Which accounts is a setting, never written in the code.
- **DECIDED (2026-12-05, Nadim):** when the page is opened inside an app's built-in browser (Instagram, Pronote, Moodle…), where Google refuses sign-in, students see a short screen telling them how to open it in Safari or Chrome. Built at M2; wording and look approved by Nadim.
- **DECIDED (2026-12-05, Nadim):** no separate privacy notice page in the app.
- **Name:** from the Google account. **Class and level, pilot: DECIDED (IT, 2026-12-17):** CPF accounts sit in per-level organizational units (Terminale, Première, Seconde), updated before each school year, but IT will set up their use only in a later phase. Until then, **students pick their class once** from a fixed list (option c, `docs/architecture.md` 4.2), with IT's permission.
- **OPEN (launch):** the class source for the launch (the units, if IT has set them up by then), and how to keep CPF accounts that are not students (teachers, staff) from booking: while students pick their class, a staff account could pick one too. Blocks: the topic list and the Terminale rule depend on the level.
- **DECIDED (2026-12-08, Nadim): the pilot is open to every CPF account,** as for the launch (no pilot list; Khaled's review item 9 proposed a list of volunteers). So the pilot needs the class source too (above). **Fallback (Nadim, 2026-12-08):** students pick their class once (option c), **for the pilot only and only with IT's permission**; replaced by IT's source before the launch. _(IT gave that permission on 2026-12-17.)_
- **DECIDED (2026-12-08, Nadim):** the counselor's addresses are stored before her first sign-in, so she lands on her own screen the first time; and her e-mails go to **one** address of her accounts (the real one only in `CLAUDE.local.md`), not to all of them.
- **DECIDED:** the demo-only controls are not in the live app: the Élève/Conseillère switch, the demo date, the « Niveau de l'élève (démo) » selector, and the « Vos messages » panel. The role comes from who signs in.
- **DECIDED (2026-12-03, Nadim):** the message previews go too (« Aperçu du rappel » on both sides, « Voir le message » after her actions): the e-mails are sent automatically.

## Messages (e-mails)
- **DECIDED (2026-11-05):** students get their messages by **e-mail**; the app keeps no copy of them (rule 2). This covers: booking confirmation, cancel/move by the counselor, the 7:00 reminder, the automatic acceptance at the cutoff (the normal confirmation; was a decline until 2026-12-18).
- The counselor's « Liste définitive » (13:40 by default) and late-cancellation notices reach her by e-mail too.
- **DECIDED (2026-12-08, Nadim): e-mails in the January pilot:** the booking confirmation, « annulé » by her (one booking or her whole day), the late-cancellation notice to her, and her « Liste définitive » (rule 4; made required by Nadim the same day, after Codex's review). The 7:00 reminder joins if ready. With approval mode in the pilot (decided the same day), the request e-mails too: request sent, accepted (by her or automatically at the cutoff), refused. The « déplacé » e-mail comes with moving.
- **DECIDED (IT, 2026-12-17):** e-mails are sent through the **Gmail API from a CPF mailbox** the school provides (`gmail.send` permission only; `docs/architecture.md` section 10). No extra cost (rule 5). The mailbox address lives in `CLAUDE.local.md` only.

## Google Calendar (the counselor's)
- **DECIDED (2026-12-02, Nadim): both directions.** With her agreement, the app (1) **reads** her busy times to close them to booking, and (2) **writes** each booking into her calendar. _(Replaces "not in V1" of 2026-10-21 and "write only" of 2026-11-15.)_
- She still opens her slots herself: her calendar is incomplete (she leaves empty hours for her own work), so it can only close times, never open them.
- **Condition met (IT, 2026-12-17):** the app is « Interne » in the CPF Google Workspace, with `calendar.freebusy` (read her busy times) and `calendar.events.owned` (write events into calendars she owns). Without « Interne », Google access would expire every 7 days, and we told the administration we would not switch the feature on (dossier technique).
- **DECIDED (2026-12-03, Nadim):** each event the app writes shows the student's name.
- Built after the core booking works. Not required for the pilot.

## Data retention
- **DECIDED (dossier technique, 2026-12-02):** bookings, topics, late-cancellation reasons, longer-appointment reasons (2026-12-18) and imported timetables are **deleted at the end of the school year**. Name, class and CPF address are kept for the school year. Deletion must happen by itself (rule 5: zero maintenance).
- **DECIDED (2026-12-03, Nadim):** the end of the school year is the last day of the official calendar (`src/data/schoolCalendar.js`). The deletion runs 7 days after it (Nadim, 2026-12-23). The calendar of the next year (start, end, holidays, breaks) is added every year.
- **DECIDED (2026-12-03, Nadim):** class and level must be right for each school year: a Seconde student is in Première the next September. In the pilot the student picks their class (see Sign-in and accounts), so it is chosen again each year; with IT's units, IT's yearly update carries it.

## Hosting and accounts
- **DECIDED (2026-12-02):** the site moves to **Netlify Free** (Vercel's free plan is for personal, non-commercial use). The demo stays at https://cio-cpf.vercel.app, frozen.
- **DECIDED (2026-12-03, Nadim):**
  - the live app on Netlify is published **only on purpose**, when a new version is really needed, never automatically on each merge (each publish costs Netlify credits);
  - test versions go on **Vercel pull-request previews**, with fake data only;
  - the frozen demo URL is not touched.
- **DECIDED (2026-12-02):** a **CPF subdomain** (agreed by CPF IT). **Name DECIDED (IT, 2026-12-17): `rdv-beyrouth.cpf.edu.lb`**, generic so it stays valid if other services use the app later (« orientation » was rejected). IT creates it once given the Netlify site's `….netlify.app` name.
- **DECIDED (2026-12-02):** database, sign-in and scheduled jobs on **Supabase**. Backups: ask the school to pay for Supabase Pro; fallback: Supabase on CPF servers. No home-built backup. _(2026-12-17: IT is in contact with Supabase about Pro; not decided. The pilot runs on the free plan.)_
- **DECIDED (IT, 2026-12-17):** data on a **European, GDPR-compliant server**: the production Supabase project goes in **Frankfurt (eu-central-1)**, like `cio-dev`. (A Supabase project's region can't be changed later without moving everything.)
- **DECIDED (IT, 2026-12-17):** **one CPF account owns every service** (Supabase, Netlify, Google Cloud); its address is in `CLAUDE.local.md` only. All accounts belong to the CPF, with no bank card. **OPEN:** who holds its password and how the builders get access (asked, no answer yet).
- **DECIDED (2026-12-05, Nadim):** an alarm that e-mails the maintainers when the app stops working (a "dead man's switch", `docs/architecture.md` section 12), on a free outside service picked at M5 on a CPF account.
- **DECIDED (2026-12-05, Nadim):** a maintenance switch (a calm message instead of the booking screens, changed without republishing) and a one-page outage plan in the runbook. Built at M5.

## Counselor side
1. **VISION:** open and close bookable slots **week by week**. **DECIDED (2026-10-24/26): there is no weekly template**, because her workload changes every week. « Copier la semaine précédente » replaces it: a one-off copy of last week into the empty times of the week on screen, which she can undo.
2. **VISION:** block time for her own work ("temps protégé") in one click, with no reason required. Students can never book it.
3. **VISION:** see her bookings: student name, class, and topic. **DECIDED (2026-11-05):** with « Autre », she also sees the student's few words.
4. **VISION:** cancel or move a booking. The student gets an automatic, courteous message (by e-mail).
   - **DECIDED (2026-12-08, Nadim): moving (« Déplacer ») is not in the pilot and is not finished.** She can't see when the student is free (their timetable is theirs only, and many won't import one), so a move today is blind and may cause a no-show. Before it is built, decide how a move learns or checks that the new time suits the student, using what the pilot shows. In the pilot she cancels, with the kind e-mail, and the student books again. It comes back before the launch (it is promised in `vision.md`).
   - **DECIDED (2026-12-08, Nadim): « Annuler les rendez-vous de la journée ».** One action cancels every booking of a day, each student getting the kind e-mail (the morning she is ill: one action, not six). The same server work cancels bookings when the school closes suddenly or a holiday moves (Q12), from one runbook line, with no publish. In the pilot. It is a new screen element: Nadim approves its look before it is built.
5. **VISION:** approval mode (on/off switch). When on, bookings become requests that she accepts or refuses. **On by default** (the counselor asked for it; Nadim, 2026-12-18; was off). **DECIDED (2026-12-08, Nadim): in the pilot.** Switching it off leaves waiting requests as they are: she can still answer them, otherwise the cutoff accepts them. **DECIDED (2026-12-08, Nadim):** when requests are waiting, she gets **at most one e-mail a day** saying so (none when nothing waits); time of day and wording shown to Nadim at M4. **DECIDED (2026-12-18, the counselor; replaces the automatic decline of 2026-10-24/26):** when the cutoff passes, any request still pending for that day is **accepted automatically** (she may be too busy to answer, and the student shouldn't lose the slot). The student gets the normal confirmation. **She can still refuse it afterwards**, with « Annuler » (item 4): the student gets the usual kind « annulé » e-mail. A pending request for a longer appointment (Student side, item 8) is accepted at the normal length.
6. **VISION:** cutoff. **DECIDED (2026-12-02, Nadim):** a day's bookings close at an hour she chooses (setting « Heure limite de réservation », default **13:35**, the counselor 2026-12-18; was 15:00), **exactly 2 calendar days before**, even when that day is a weekend or a holiday: Monday → Saturday, Tuesday → Sunday, Wednesday → Monday, Thursday → Tuesday, Friday → Wednesday. Students can book during weekends and breaks. _(Decided by Nadim, 2026-12-02; was "moved back to the last school day", 2026-11-05.)_
7. **DECIDED (2026-10-24/26):** slot length stays a setting (« Durée d'un créneau »), default 30 min. **Updated 2026-10-30 (Nadim, bell grid; confirmed by her 2026-11-03):** 15/20/25/30/45 min, default 25 min, shown « (par défaut) ».
   - Slots are generated inside each bookable window separately. Leftover time at the end of a window, when the length doesn't divide it evenly, is not a slot.
   - A new length only applies to weeks she hasn't prepared yet. A week that already has slots or bookings keeps its length. The setting says so: « S'applique aux semaines pas encore préparées. » **DECIDED (2026-12-23, Nadim):** « Copier la semaine précédente » is an exact copy, so it keeps the copied week's length, whatever the setting (to add to that sentence at M3).
8. **DECIDED (2026-10-24/26):** her hours. The grid shows 7:30–12:00 and 12:30–15:00 every day. **Updated 2026-10-30 (Nadim, bell grid; confirmed by her 2026-11-03):** the grid follows the school bells, 7:45–15:00, and lunch is 11:55–12:25. Lunch shows as « Pause déjeuner » on her side: not clickable, never bookable.
9. **DECIDED (2026-10-24/26):** « Vos notifications »: she is told immediately when a student cancels after the cutoff, with the reason.
10. **DECIDED (2026-10-24/26):** « Liste définitive » _(was « Résumé de demain »; renamed 2026-11-05 by Nadim)_: a preview of the summary she receives **5 minutes after the cutoff (13:40 by default)**, once requests are settled automatically. _(15:05 decided 2026-10-26, Nadim.)_ **DECIDED (2026-11-05):** it covers every day that has just closed (**updated 2026-12-02:** one list per day, 2 days before it: Monday's on Saturday, Tuesday's on Sunday, Wednesday's on Monday, Thursday's on Tuesday, Friday's on Wednesday; none on Thursday and Friday). For each day: confirmed bookings (time, length, name, class, topic; those accepted automatically are marked so), and late cancellations. Sent to her **by e-mail and shown in the app** (Nadim, 2026-12-02). **DECIDED (2026-12-03, Nadim):** sent even when the day has nothing in it, with a short, kind « aucun rendez-vous » wording.
11. **DECIDED (2026-10-24/26):** open slots that students can't book right now (past the cutoff, or beyond the booking horizon) show a small lock icon and a tooltip saying why.
12. **DECIDED (2026-12-08, Nadim): « Ajouter un rendez-vous » (a meeting given in person).** Walk-ins stay possible for good (Student side, item 6), so when she gives a student a time face to face, she records it in the app. That time is then taken: nobody can book it online. **In the pilot.**
    - **Name:** she may type the student's name, short text (optional; e.g. « Élève Test 1 – TD »). Nothing links it to the student's account: it works even for a student who never opened the app. Without a name, it shows as « Rendez-vous en personne ».
    - **Topic:** optional, picked from the topic list (all levels), without « Autre » (no free text beyond the name).
    - **Where:** any free time on her grid, closed, open or protected, on a school day, from now on. The student rules (cutoff, same-week, horizon, Terminale only, one booking per student, approval mode) don't apply: she decides in person. The bell grid and lunch still do.
    - **What it changes:** the meeting appears in « Prochains rendez-vous », on her grid and in her « Liste définitive » (and, from M4b, in her Google Calendar). No e-mail and no reminder (there is no address). She can cancel it like any booking.
    - Rule 1: it costs her about as much as closing the slot (the briefing's old advice), and she gets the meeting in her list in return. Its look is approved by Nadim before it is built.
13. **DECIDED (2026-12-18, the counselor): the 7:45 slot is closed by default, like protected time,** to give her time to arrive, settle in and launch the day's urgent work. « Ouvrir toute la journée » makes it « Temps protégé » instead of open; she can still open it with one click. « Copier la semaine précédente » copies whatever she had.

## Student side
1. **VISION:** week view. Each day lists only the slots the student can book (« Disponible ») and their own booking; times that can't be booked are simply not listed. A short note explains empty days (« Réservations closes » / « Aucun créneau disponible ») and empty weeks, with a button to the next available slot. Never show her activities or other students' names. _(Changed 2026-10-26, approved by Nadim: previously every slot showed « Disponible » or « Indisponible ».)_ **DECIDED (2026-10-28):** on phones, a small dot under a day in the day picker marks days with a slot the student can book. Holidays show their name instead of slots.
2. **VISION:** book a slot in a few clicks.
3. **DECIDED (2026-11-05):** the topic is **required**, and the list **depends on the student's level**, in this order:
   - **Terminale** (they apply to universities, and have already chosen their spécialités): Parcoursup, UCAS, Common App, AUB, AUB early admission, SAT, Études à l’étranger, Métiers, Autre.
   - **Première** (they don't apply yet, but can talk about universities, majors and careers; many take the SAT): Orientation universitaire, SAT, Études à l’étranger, Choix de spécialités, Métiers, Autre.
   - **Seconde**: Orientation universitaire, Études à l’étranger, Choix de spécialités, Métiers, Autre.

   With « Autre », a short text is required (25 characters max, live counter). **DECIDED (Nadim, 2026-12-21):** no hidden characters; emoji that carry one (❤️, ☺️, ✌️) are refused, with « Ce texte contient un caractère non accepté. » An emoji counts as one character. A clear French error if they try to confirm without a topic.
4. **VISION:** cancel their own booking before the cutoff. **DECIDED (2026-10-24/26), late cancellation:** after the cutoff and until the session starts, the student can still cancel, but must pick a reason from a dropdown with no free text: « Malade », « Contrôle ou examen », « Conflit avec un cours », « Autre ». The slot is not reopened; it becomes closed (her free time). The counselor is notified immediately with the reason.
5. **VISION:** confirmation and a reminder. The goal is to reduce no-shows, which the counselor herself named as a problem. Sent by e-mail. **DECIDED (2026-10-24/26):** the reminder is sent on the morning of the session at 7:00.
6. **VISION:** the app never blocks walk-ins. Coming to the office in person stays possible, during the pilot and after the launch. A time she gives in person is recorded with « Ajouter un rendez-vous » (Counselor side, item 12; Nadim, 2026-12-08), so nobody books it online.
7. **DECIDED (2026-11-03, Nadim), « Bêta »:** timetable matching. **Stays optional** (Nadim, 2026-12-08, after weighing making it compulsory so that moves could be checked). The student imports the PDF from Pronote's own export button (or fills the grid by hand), checks it, and slots that fit their free time get a « Compatible » mark, with a « Seulement les créneaux compatibles » switch. The PDF is read in the browser, never uploaded; only class / no class per period is kept (see `rules.md`, rule 2). Approved by the school 2026-10-30.

8. **DECIDED (2026-12-18, the counselor and Nadim): a longer appointment.** A student can ask for **two slots in a row (50 min with 25-min slots)**, never more.
   - **Some friction, on purpose (Nadim, 2026-12-18),** so only students who really need it ask: no checkbox. Under the booking form, a discreet link « Besoin d'un rendez-vous plus long ? » opens one short, honest screen: « Les rendez-vous longs (50 min) sont réservés aux situations qui le demandent vraiment. La conseillère d'orientation décide ; sinon, votre rendez-vous sera de 25 minutes. » The student must pick a reason from a fixed list: « Plusieurs sujets à aborder », « Dossier de candidature à préparer », « Décision d'orientation importante », « Autre ». With « Autre », a few words, **30 characters at most**, live counter, under « N'écrivez rien de personnel ». **She sees the reason next to the request** (it helps her decide at a glance); nothing in it is fake or unread. Rule 2 lists it; deleted at year end with the booking. Exact French wording and look shown to Nadim before it is built (rule 8).
   - Offered only when the next slot is open and free **and between the same two bells** (e.g. 7:45–8:40, 13:35–14:30): never across a bell, lunch or 15:00. It is still one booking (one upcoming booking per student).
   - **The next slot stays bookable by other students** while she hasn't granted the longer time (Nadim). If another student books it first, the request simply becomes a normal 25-min one.
   - **Only in weeks whose slots are 25 minutes** (Nadim, 2026-12-18), so « 50 min » is always true. In other weeks the link doesn't show.
   - **She decides:** « Accepter (50 min) » (only while the next slot is still free; it then closes), « Accepter (25 min) » or « Refuser ». With approval mode off, the booking is confirmed at 25 min at once and only the longer time waits for her answer; there, « Refuser » declines **only the extra time** and the 25-min appointment stays (Nadim, 2026-12-18).
   - **Once the longer time can't be given** (another student booked the next slot, or she closed, protected or gave it in person), the request becomes a normal 25-min one for good, even if that slot frees up later. She then no longer sees the reason the student gave (Nadim, 2026-12-22).
   - **The student is told the length:** every e-mail states it; when a booking already confirmed at 25 min becomes 50, a short « Votre rendez-vous passe à 50 minutes »; and the 7:00 reminder says « 50 minutes » (Nadim, 2026-12-18).
   - It stays **one** appointment: one booking, one reminder, one line in her list, one calendar event, cancelled whole.
   - **Unanswered at the cutoff → accepted at the normal length** (Nadim, option a): she gives 50 minutes only to students she chose, with zero work if she doesn't.
   - **No new e-mail** (the counselor): the request shows in the app like any other and counts in her existing « requests waiting » e-mail (at most one a day); the student's usual e-mails just say the length.
9. **DECIDED (2026-12-18, the counselor): the app's title is « RDV au CIO ».**

## Booking rules
- **DECIDED:** no same-day bookings.
- **DECIDED (2026-12-02):** same-week rule, agreed with the counselor: a day in the **current calendar week** (Monday–Sunday) can only be booked **before the cutoff hour** (« Heure limite de réservation », 13:35 by default since 2026-12-18 (the counselor); decided by Nadim 2026-12-03) on the day the student books. Days in later weeks can be booked at any hour. The 2-day cutoff always applies on top. On a weekend, the coming week is already a later week, so only the 2-day cutoff applies. Cancelling is never limited by it.
  | When the student books | This week | Next week | Week after |
  |---|---|---|---|
  | Monday 10:00 | Wed, Thu, Fri ✅ (Tue ❌: closed Sunday 13:35) | ✅ | Mon ✅ (horizon) |
  | Monday 21:00 | ❌ (after 13:35) | ✅ | Mon ✅ (horizon) |
  | Tuesday 10:00 | Thu, Fri ✅ | ✅ | Mon, Tue ✅ (horizon) |
  | Friday 21:00 | ❌ | ✅ (Monday closes Saturday 13:35) | ✅ |
  | Saturday 21:00 | — | Tue–Fri ✅ (Monday ❌: closed Saturday 13:35) | ✅ |
  | Sunday 21:00 | — | Wed–Fri ✅ | ✅ |
  | During a break, school back on Monday | — | Tue closes Sunday 13:35, Mon closes Saturday 13:35 | ✅ |

  13:35 is the default « Heure limite » (was 15:00): the cutoff and the same-week rule both follow her setting. "Horizon": students can book up to **today + 14 days**, so from a Monday or a Tuesday only the first days of the week after are open (confirmed by Nadim, 2026-12-03).
  - **Confirmed by the counselor (2026-12-18):** she gets the Monday list on Saturday and the Tuesday list on Sunday (e-mail + app), breaks included; she uses them to plan her week.
  - **DECIDED (Nadim, 2026-12-20, Codex #4):** a day closed for this reason reads « Réservable demain avant 13h35 » (her hour) for students, only when it has a slot they could take tomorrow; « Réservations closes » stays for days past their cutoff. Her lock tooltips (item 11) give this reason too. If she moves the hour earlier past the moment, the day closes when she saves and its list goes 5 minutes later.
- **DECIDED:** times are in Asia/Beirut. **(Updated 2026-10-24/26)** Bookable windows follow the school bells, 7:45–15:00, every school day (Monday–Friday) (bell grid, 2026-10-30). See `rules.md` for her full hours.
- **DECIDED (2026-10-24/26):** automatic messages are signed « La conseillère d'orientation ». « le bureau du CIO » stays when referring to the office.
- **DECIDED (2026-10-28):** one upcoming booking per student.
- **DECIDED (2026-10-28):** booking horizon of 2 weeks ahead, i.e. up to today + 14 days (confirmed by Nadim, 2026-12-03).
- **DECIDED (2026-11-05):** from the start of the school year until the end of the Toussaint break (from the school calendar), only Terminale students can book; then Première and Seconde too. Checked on the day the student books. Première and Seconde students still see the slots, with a kind message. Where the level comes from: see Sign-in and accounts (picked by the student in the pilot; OPEN for the launch).
- **DECIDED (2026-10-28):** school holidays and breaks come from the official CPF calendar, kept in `src/data/schoolCalendar.js` and updated every year. Nothing can be opened or booked on them; she can still close a slot that was set before. Days after the last listed school year read « Calendrier scolaire non disponible » until the next calendar is added (Nadim, 2026-12-20).

## NOT in V1 (don't build, even partially)
- Statistics dashboard for the counselor (planned later, with Bklit UI).
- Counselor announcements.
- Pronote or Moodle integration of any kind (bought software, DECIDED 2026-11-25). The only connection is a link and a short description placed in Pronote, Moodle and/or the CPF website. The PDF the student exports themselves is fine (student side, item 7).
- Session notes or any follow-up of students (rule 2). The long-term "counselor system" idea is parked in `docs/roadmap.md` and needs new approval from the school.
- Anything in the "Parked" list of `docs/roadmap.md`.
