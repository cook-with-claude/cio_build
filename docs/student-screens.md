# Student screens: build plan for section `[A]`

_Written 2026-12-25 and checked again the same day against `main` with PR #60 and #69 merged (`062732b`). For whoever builds `docs/sections.md`, section `[A]`, steps 1 to 5, once `[0]` is finished. `docs/architecture.md` stays the reference. **[PROPOSAL]** = our idea, not decided. All French sentences marked so wait for Nadim._

**In one sentence:** the screens exist (the demo) and the server functions exist; this work plugs one into the other, and removes what only the demo needed.

**The common rules are in `docs/counselor-screens.md`, section 1** (open PR #68): one id per click, nothing shown as done before the server says yes, what to do on a refusal or a lost network, the loading states, the tests. This page adds only what differs for students.

**Short names:** `ARCH` = `docs/architecture.md` on `main`. `BOOK` = `supabase/migrations/20261221000000_book_slot.sql`. `READS` = `…/20261224000000_student_reads.sql` (PR #60). `SIGN` = `…/20261222000000_sign_in.sql`. A number after `:` is a line. Component files are in `src/components/student/`. `App.jsx` was split in PR #69: the student side is `StudentSide.jsx`.

## 0. Before step 1

**A. PR #60: merged, with the review handled** (`docs/reviews/2026-12-25-student-reads.md`; ARCH 8.4). What it changes here:

| Finding | What changes here |
|---|---|
| **B1**: times of a day closed until tomorrow were sent | Fixed: they no longer are, and the day carries `free_tomorrow`. `studentDayNote` must read it: `availability.js:76` looks for the times, so the day would read « Aucun créneau disponible » instead of « Réservable demain avant 13h35 » (reproduced) |
| **B2**: a late retry of a timetable save undid a newer one | Fixed: `save_my_timetable` and `delete_my_timetable` take a `p_request_id`, one per tap (step 3) |
| **S1**: a refusal under way at the cutoff can read « Confirmé » | Accepted for one refresh; nothing to build |
| **S2**: the two reads can disagree | The store repairs both cases (section 6) |
| **S3**: `now` was ambiguous one hour a year | Fixed: it comes with its offset. Read it with `new Date(now)` |
| **S6**: a grid with missing periods breaks the editor | The store fills the gaps (step 3) |
| **Q2**: all past appointments come back each time | No screen needs them beyond the current week |

**B. Shared files to change (`[0]`, `docs/sections.md` rule 6).** The first two rows and « days off from the server » are also asked for by `[B]`: one pull request for both.

| File | Change | Why |
|---|---|---|
| `src/state/selectors.js:17` `activeBookingForSlot` | a booking can hold two slots (`slotIds`) | the student's own second half of 50 minutes reads « Disponible », even in « Prochain créneau » (reproduced) |
| `src/lib/rules.js:229`, `WeekView.jsx:144`, `StudentView.jsx:98`, `TimetableImportDialog.jsx:30` | days off come from the server | a strike day reads « Aucun créneau disponible », not « Grève » (reproduced) |
| `src/state/selectors.js:59` `upcomingBookingFor` | use the booking's own times; stop at its `end`, not at midnight | three wrong results (gap 4) |
| `src/lib/rules.js` | one helper: « is this the next 25 minutes, between the same bells? » (twin of `private.is_long_pair`) | the longer appointment; no such helper in JavaScript today |
| Labels of the four reasons for a longer time | with `[B]` | they exist only in the database |
| `src/App.jsx:56` | the live app never calls `declineExpiredRequests` | the rule is now « accepted », and the server does it |
| `src/App.jsx:123`, `index.html:7` | no more « démo ». The title stays « Rendez-vous d’orientation » | the CPF hasn't validated a name; Nadim proposes « RDV-CIO » (`docs/decisions.md`, 2026-12-25) |

**C. « Choisir votre classe » has no step.** Without a class nobody can book (`BOOK:437`). The server side is built (`list_classes`, `choose_my_class`), but no step of `docs/sections.md` has the screen. **[PROPOSAL]** put it at the start of step 1: it is a student screen. Details in section 1.

## 1. Step 1: the week and booking a time

**The student** sees the week with only the times they can book and their own appointment, taps « Disponible », picks a subject, and sends the request.

| Control | Demo today | Server call | Comes back | Codes |
|---|---|---|---|---|
| The week | the state in memory | `my_bookings()` and `list_bookable_slots()`, no parameters, together; `settings` read from its table | see section 6 | `not_signed_in` `no_profile` `not_school_account` `not_a_student` |
| Names of days off | `dayOffLabel` | `list_days_off(p_from, p_to)`, 401 days at most, once per load | `[{ date, label }]` | `not_signed_in` `no_profile` `not_school_account` `bad_request` |
| Change week, « Prochain créneau » | on the device | none: the 14 days are already loaded | – | – |
| « Envoyer la demande » / « Confirmer la réservation » | `bookSlot(slotId, studentId, { topic, topicOther }, now)` | `book_slot(p_slot_id, p_topic, p_topic_other, p_long_reason, p_long_reason_other, p_request_id)` | the booking as it is now | `not_signed_in` `request_id_required` `no_profile` `not_school_account` `not_a_student` `maintenance` `class_unknown` `slot_not_available` `day_closed` `not_school_day` `same_week_closed` `too_far` `terminale_only` `one_booking_limit` `too_many_bookings` `topic_invalid` `other_text_invalid` `long_reason_invalid` `long_not_available` |
| Class list (new) | the demo's level selector | `list_classes()` | `[{ name, level }]` | the same four as the week |
| « Valider » the class (new) | none | `choose_my_class(p_class)` | `{ class_name, level, class_year }` | the same four, plus `class_already_set` `class_invalid` `no_school_year` |

`book_slot` has no default values: send all six parameters, `null` when empty.

**To do: the week**
- Don't draw the week before the first answer. `WeekView.jsx:54` picks the phone's first day once, when it appears: drawn empty, it stays on today or Monday even when the first free time is on Thursday.
- The time used everywhere is the server's, worked out again at each reload. With a phone 20 minutes late, a closed day still shows « Disponible » (reproduced).
- Give each reload a number and ignore an older answer that arrives after a newer one. Otherwise the 60-second reload can bring back the screen from before a booking.
- « Vos messages » goes (`StudentView.jsx:46, 86-88`). Left in, the page breaks: `state.messages` doesn't exist any more (reproduced).

**To do: booking**
- **The result comes from the answer, never from the setting.** `BookingDialog.jsx:49` guesses « demande » or « confirmé » from `approvalMode`. Use the answer's `status`, topic and times. A retry can even bring back a booking cancelled since: say so, don't say « envoyée ».
- **Keep « Vous avez déjà un rendez-vous » away while sending.** The window shows it as soon as a booking exists and `done` isn't set (`:35`). If the store reloads before the window gets its answer, a successful booking flashes « Vous avez déjà un rendez-vous ». Hold the window on « sending » until its own answer.
- **`oneUpcomingBookingPerStudent` isn't in the database's settings.** Without it, the warning never appears and the student fills in the form for nothing (reproduced). The store sets it to `true`.
- While sending: button disabled, and closing the window doesn't lose the result (a toast gives it).
- On a refusal that concerns the subject or the text, keep what was typed. On any other, close, reload, toast.
- « Autre »: the field stops at 25 « units », where one emoji counts for 2 (`:146`), but the rule counts an emoji as 1. So 13 emoji pass the rule but don't fit in the field, and a 13th cut in half is refused (the rule was run; the field itself wasn't tried in a browser). Remove `maxLength` and let the counter and `topicError` do it.
- The « Aperçu du message envoyé à … » (`:95-98`) goes: it claims an e-mail that doesn't exist before M4, and it isn't on the list of previews to remove (gap 9).
- **[PROPOSAL]** with approval mode on, tell the truth about silence: « La conseillère doit accepter votre demande. Sans réponse de sa part à l’heure limite, elle est acceptée automatiquement. »

**To do: the class [PROPOSAL]**
- Shown after sign-in when `level` is empty **or `class_year` isn't the current school year**. Last year's class stays on the profile, looks fine on screen, and every booking is refused (`BOOK:438`).
- One list, sorted by level, then a confirmation: the choice is made **once a year** and only a builder can correct it (`ARCH:105`).
- Without it, the demo's screens say something wrong: an empty subject list in January, « Réservé aux élèves de Terminale » in October (both reproduced).
- They still see the week without a class (Q11, `docs/decisions.md:184`), so it must be possible to close the screen and come back.

**The longer appointment** (`v1-scope.md:96-106`) has no step either (gap 6). If it is in the pilot, it belongs here, as its own pull request:
- The link shows only if the next time is in the list too, isn't the student's own, starts when this one ends, both last 25 minutes, between the same bells.
- Reasons, exact ids: `plusieurs_sujets`, `dossier`, `decision`, `autre`; 30 characters for « Autre », checked with `isCleanText(text, 30)`.
- `long_not_available`: the next time went while they were typing, and **nothing** is booked. Keep the form and offer the normal length: « Réserver 25 minutes ».

**Test:** the table of `v1-scope.md:112-120`; 13:34, 13:35, 13:36; a late phone; a Première before Toussaint; no class; last year's class; a strike day; a week with nothing; double and triple tap; two tabs; two students on one time; the network cut before and after the server answers; the window left open past the cutoff; 25 and 26 characters, an emoji, ❤️.

**Look, Nadim first:** the class screen, the longer appointment. **Codex:** no, if nothing changes on the server.

## 2. Step 2: their booking and cancelling

**The student** sees their next appointment on top, and cancels it: freely before the cutoff, with a reason after it, until it starts.

| Control | Demo today | Server call | Comes back | Codes |
|---|---|---|---|---|
| « Annuler la demande », « Annuler le rendez-vous » (before the cutoff) | `cancelBooking(id, now)` | `cancel_my_booking(p_booking_id, p_reason)` with `null` | the booking | `not_signed_in` `no_profile` `not_school_account` `not_a_student` `booking_not_found` `session_started` `reason_required` `booking_moved` |
| The same, after the cutoff, with « Motif » | `cancelBooking(id, now, reason)` | the same with `malade`, `controle`, `cours` or `autre` | the booking | the same |
| « Aperçu du rappel » | `setShowReminder` | gone (`v1-scope.md:25`) | – | – |

No request id: sending the same cancellation again is safe, it answers with the booking already cancelled (`BOOK:648`).

**To do**
- **Read who cancelled before saying it.** If she cancelled first, the server answers « cancelled », without an error, with `cancelled_by: 'counselor'`. The demo's sentence (`StudentView.jsx:49-56`) would say « Votre rendez-vous a été annulé. La conseillère d’orientation a été prévenue. », which is false. A request she has just refused comes back the same way with `status: 'refused'`.
- « La conseillère d’orientation a été prévenue » only when the answer has a `late_reason`, and only from M4 on: today nobody is told.
- **The hour passes while the window is open:** a free cancellation gets `reason_required`. Reload and open the window with the reasons; not an error message.
- **A request at 13:35 must not become a dead end.** Until the next reload, the card shows « En attente de validation » with **no button at all** (reproduced: `MyBookingCard.jsx:203, 227`). The store reads a request on a closed day as confirmed, as the server does (`BOOK:181`).
- A day the server calls `closed` must be closed on screen. Otherwise, after she moves her hour later, the phone offers a free cancellation and the server asks for a reason (reproduced; how: section 6).
- The confirmation windows close at the first tap (`MyBookingCard.jsx:66, 220`): keep them open, button disabled, until the answer.
- 50 minutes: the card shows the whole time (10:05–10:55). **[PROPOSAL]** a line « Demande de 50 minutes en attente » while `long_status` is `requested`.
- **What became of a request has no place on screen** (gap 5). The demo said it in « Vos messages », which goes.

**Two devices:** cancelled on the laptop, then on the phone → success, the same booking. Cancelled on the laptop, booked again, then an old tap on the phone → the new booking is untouched: it has another id.

**Test:** each kind of cancellation one minute before, at and after the cutoff and the start; a reason chosen, then the network cut; she cancels first; she refuses at the same moment; the school closes the day; a double tap on « Oui, annuler »; booking again a minute after a session ends.

**Look, Nadim first:** how a refused or cancelled appointment is told. **Codex:** no.

## 3. Step 3: the timetable

**The student** imports the PDF or fills in the grid; only class / no class is kept, on their account.

| Control | Demo today | Server call | Comes back | Codes |
|---|---|---|---|---|
| Loading it | `state.timetable` | read their row in `timetables` (`weeks`, `school_year`) | one row or none | – |
| « C’est correct » | `setTimetable(days, anchor)` | `save_my_timetable(p_weeks, p_request_id)` | nothing | `not_signed_in` `no_profile` `not_school_account` `not_a_student` `timetable_invalid` `request_id_required` `bad_request` `no_school_year` |
| « Retirer » | `clearTimetable()` | `delete_my_timetable(p_request_id)` | nothing | `not_signed_in` `request_id_required` `bad_request` |
| « Seulement les créneaux compatibles » | `setOnlyCompatible(value)` | none: stays on the device | – | – |
| « Cette semaine, c’est une semaine Q1 ou Q2 ? », « C’est une semaine Q2 » | `setWeekType(anchor)` | gone: set once a year for the whole school (`docs/decisions.md:77`) | – | – |

**To do**
- **Conversion, both ways, with a test:** `true` = `busy`, `false` = `free`, `null` = `unsure`. Unconverted, every free period counts as class (reproduced). A missing period becomes `unsure`; lunch (12:50) is always `free`. A lunch left `unsure` blocks the student for good: « C’est correct » stays grey and there is no cell to tap (the count is reproduced: `timetable.js:64`).
- **Without Q1/Q2, a saved timetable breaks the page.** `weekTypeOn` reads the week the student named, which no longer exists: `TimetableCard.jsx:61` and every free time stop with a `TypeError` (reproduced). So the « no answer yet » case must exist before anything is loaded.
- Use a saved timetable only for times inside its own `school_year` (`ARCH:578-587`).
- « Seulement les créneaux compatibles » on the device: erase it at sign-out (shared computers).
- **A new id for each tap,** tested: the same id with another grid answers yes and saves nothing. After a lost reply, reload the timetable before sending again with the same id. Never keep an unsent tap after the page closes: its id may be forgotten by then, and an old save would bring back a deleted timetable (ARCH 8.4).
- **[PROPOSAL] « Compatible » without waiting for Q1/Q2:** mark a time only if the student is free then in **both** weeks. It is never wrong, only incomplete, and needs no answer from the school. The switch would hide times that fit one week only: leave it out until then.
- The other way: leave the whole card out of the pilot (`docs/roadmap.md`, « Can wait until after the pilot »). Today's card promises « voir les créneaux où vous n’avez pas cours » (`TimetableCard.jsx:30`), which nothing would do.

**Test:** a grid saved on a laptop, opened on a phone; a grid with missing periods; lunch at `null`; last year's timetable; removed on one device and saved on another; a PDF that can't be read; the PDF never leaves the device (check the network panel).

**Look:** the card without its Q1/Q2 line. **Codex:** no.

## 4. Step 4: « open in Safari or Chrome »

**The student** opens the link inside Instagram or Pronote. Google refuses to sign anyone in there (« Error 403: disallowed_useragent »). Instead of the sign-in button, a short screen says how to open the page elsewhere.

| Control | Demo today | Server call | Comes back |
|---|---|---|---|
| « Copier le lien » (new) | none | none | toast « Lien copié » |
| « Essayer quand même » (new, **[PROPOSAL]**) | none | the sign-in of `[0]` step 4 | – |

- It sits in front of the sign-in screen, so `[0]` step 4 must leave it a place, and a link to it from the sign-in error page (`ARCH:84`).
- One small function `isInAppBrowser(userAgent)` with its tests, in a file of its own. The usual signs, **to check on real phones, not from memory:** `Instagram`, `FBAN`/`FBAV`; Android `; wv)`; on iPhone, no `Safari/` in the name. An app added to the iPhone's home screen may look the same: test it.
- Detection is a guess, in both directions. Hence « Essayer quand même »: a wrong guess must never lock a student out.
- Copying can fail in these browsers: show the address as text that can be selected.
- Someone already signed in there never sees it. The link carries nothing about the student.

**French [PROPOSAL]:** title « Ouvrez cette page dans Safari ou Chrome ». Text: « La connexion avec votre compte CPF ne fonctionne pas ici, car la page est ouverte dans une autre application. Touchez le menu (« … » ou l’icône de partage), puis « Ouvrir dans le navigateur ». Vous pouvez aussi copier le lien et le coller dans Safari ou Chrome. »

**Test:** the function on a list of real browser names, collected at the pilot from Pronote, Moodle, WhatsApp and Instagram, iPhone and Android (`ARCH:85`). **Look:** all of it, Nadim first. **Codex:** no, unless the sign-in itself changes.

## 5. Step 5: first browser tests in CI

**Package, for Nadim to approve before anything is installed:** `@playwright/test` **1.66.1** (the latest on npm on 2026-12-25), free, Apache-2.0, used only for tests, never in the site. It downloads its own browsers in CI (Chromium, and WebKit, close to Safari). Approved in principle on 2026-12-03 (`docs/roadmap.md:64`); check the version again that day.

**Signing in without Google.** A robot can't use Google's page, and our database refuses any password (`SIGN:200-207`). Don't open a side door for the tests. Two levels **[PROPOSAL]**:

| Level | How | Good for |
|---|---|---|
| 1. A pretend server | the browser test intercepts the calls and gives prepared answers | refusals, lost network, slow network, odd answers. Fast, no database |
| 2. The throw-away database of CI | a fake student written as `40_book_slot` does (`:44-60`), and a session made by the test with that local database's own key | the real path, screen to rules |

- Level 2 needs more than CI starts today: `supabase db start` runs only the database, without the part the browser talks to. To check with CLI 3.7.0: the smallest set to start, how it signs sessions, and the time it adds.
- The key exists only on the throw-away stack. The test must refuse to run against anything but `localhost`. No « test mode » in the app's code.
- **The date:** on a real clock, tests would fail during breaks, when nothing can be booked. Fix one day on both sides: `private.now_moment()` as the database tests do, and Playwright's own clock in the page.

**First journeys, in this order**
1. (level 2) Open the week, book, see « Demande envoyée », reload: still there.
2. (level 2) Cancel before the cutoff; the time is free again.
3. (level 2) Two students, one time: one gets it, the other the sentence and a fresh week.
4. (level 2) After the cutoff: the reason is required, then cancelled.
5. (level 1) The answer is lost; the retry carries the **same** `p_request_id`; one booking.
6. (level 1) Triple tap on « Envoyer la demande »: one call.
7. (level 1) Session ended in mid-action: sign-in screen, nothing shown as booked.
8. (level 1) Instagram's browser: the screen of step 4.

At 390 px with WebKit and 1280 px with Chromium. On a failure, keep screenshots: fake names only, the repo is public. Not here: comparing pixels with `demo-final` (`qa-tester` does it).

**Codex:** no, unless something in sign-in changes.

## 6. From the server's answers to the screens' shape

The student's own store file does this (`[0]` step 3).

**`list_bookable_slots()`** (`READS:142-183`)

| Server | Screens | Note |
|---|---|---|
| `now` | `now` = `{ date, time }` | keep the difference with the phone's clock, renewed at each reload |
| `slots[].id`, `date` | the same | |
| `start_time`, `end_time` | `start`, `end` | already `"08:40"` |
| – | `kind: 'open'` | not sent; without it nothing is « Disponible » |
| `slots[].booking_id` | goes into that booking's `slotIds` | the **only** link between a booking and its times: `my_bookings` has no slot id. If no loaded booking has this id, **drop the time**: kept, it reads « Disponible » (reproduced) |
| `days[]` with `reason: 'closed'` | `closedDays[date] = { closedAt }` | `closedAt` must be **in the past**: `{ date: now.date, time: '00:00' }`. Worked out from the new hour, it is ignored and the day reopens (reproduced). Never show it as a date: `lockMoment` would give it back |
| `days[]` with `'holiday'`, and `list_days_off` | days off by date | `label` is the name shown |
| `days[]` with `'same_week'` | `free_tomorrow`, by date | no time is sent for that day. `rules.js` finds that it is closed with the server's `now`; `studentDayNote` needs `free_tomorrow` to choose « Réservable demain avant 13h35 » or « Aucun créneau disponible » |

**`my_bookings()`** (`READS:86-102`, `BOOK:224-241`)

| Server | Screens | Note |
|---|---|---|
| `id`, `date`, `topic` | the same | `topic` is empty once the session is over, refused or cancelled |
| `status` | `status` | `pending` on a closed day → `confirmed` |
| `start_time`, `end_time` | `start`, `end` | the whole time, 50 minutes included |
| – | `studentId` = the student's id | not sent; without it, « Votre rendez-vous » never shows on the week (reproduced) |
| – | `slotIds`, and `slotId` = the first | from `slots[].booking_id` |
| `topic_other` | `topicOther` | |
| `auto_accepted`, `long_status`, `long_reason`, `long_reason_other`, `cancelled_by` | `autoAccepted`, `longStatus`, `longReason`, `longReasonOther`, `cancelledBy` | new. `long_status`: empty, `requested`, `granted`, `dropped` |
| `late_reason` | `lateReason` | only in the answer of `book_slot` and `cancel_my_booking` |

**Read straight from the tables:** `profiles` (`full_name` → `name`, `class_name` → `className`, `level`, `class_year` → `classYear`, `email`); `settings` as for the counselor (`cutoff_time` cut to `"13:35"`), plus `oneUpcomingBookingPerStudent: true`; `timetables` (step 3).

**Two reads that disagree** (they are asked together but answered apart): a time marked with an unknown booking → drop it; a booking whose times aren't in the list → show the card from the booking itself; a free time inside the student's own booking → drop it.

**Where the frozen demo and the server differ on purpose** (test each one)

| | Demo | Server |
|---|---|---|
| Approval mode | off (`mockData.js:47`) | on: the first screen most students see is « Demande envoyée » |
| Request unanswered at the cutoff | refused, message sent | accepted at the normal length, `auto_accepted` |
| 50 minutes | doesn't exist | one booking on two times |
| Days off | fixed list | the list plus sudden closures |
| Level | picked with the demo's selector | comes with the class, once a year |
| Booking again | the next day | from the end of the session (Q10, `ARCH:936`) |
| More than 5 bookings in 24 hours | allowed | `too_many_bookings` |
| A day already closed when her hour moves later | stays closed, known to the screen | stays closed; the screen only gets `closed` |
| Q1/Q2 | asked to the student | set once for the school; no answer yet |

A day of the same week closes at her hour in both.

## 7. A French sentence for each code

All **[PROPOSAL]**, except where a source is given.

| Code | Sentence |
|---|---|
| `not_signed_in` | Votre session a expiré. Merci de vous reconnecter. |
| `no_profile`, `not_school_account` | Merci de vous connecter avec votre compte CPF. |
| `not_a_student` | Ce compte ne peut pas réserver de rendez-vous. |
| `maintenance` | Les réservations sont en pause pour le moment. Vous pouvez passer au bureau du CIO. _(final wording: M5)_ |
| `class_unknown` | Choisissez d’abord votre classe pour pouvoir réserver. |
| `class_already_set` | Votre classe est déjà enregistrée pour cette année. En cas d’erreur, vous pouvez passer au bureau du CIO. |
| `class_invalid` | Cette classe n’est plus dans la liste. Merci d’en choisir une autre. |
| `no_school_year` (class) | Vous pourrez choisir votre classe deux semaines avant la rentrée. |
| `no_school_year` (timetable) | Vous pourrez enregistrer votre emploi du temps deux semaines avant la rentrée. |
| `slot_not_available` | Ce créneau n’est plus disponible. Vous pouvez en choisir un autre. |
| `day_closed` | Les réservations pour ce jour sont closes. Vous pouvez choisir un autre jour. _(first half: `MyBookingCard.jsx:188`)_ |
| `same_week_closed` | Ce jour sera de nouveau réservable demain avant 13h35. _(her hour; after `StudentView.jsx:23`)_ |
| `too_far` | Vous pouvez réserver jusqu’à 2 semaines à l’avance. _(after `MyBookingCard.jsx:88`)_ |
| `not_school_day` | Il n’y a pas cours ce jour-là. Vous pouvez choisir un autre jour. |
| `terminale_only` | the text of `terminaleOnlyNotice` (`messages.js:188`), already in the demo |
| `one_booking_limit` | Vous avez déjà un rendez-vous. Pour en choisir un autre, annulez-le d’abord. _(shortened from `BookingDialog.jsx:70-73`)_ |
| `too_many_bookings` | Vous avez atteint la limite de 5 réservations en 24 heures. Vous pourrez réserver de nouveau plus tard. |
| `topic_invalid` | Choisissez un sujet pour réserver ce créneau. _(`topics.js:45`)_ |
| `other_text_invalid` | Précisez le sujet en quelques mots. / 25 caractères maximum. / Ce texte contient un caractère non accepté. _(`topics.js:49-51`; the screen can tell which)_ |
| `long_reason_invalid` | Choisissez un motif pour demander 50 minutes. / 30 caractères maximum. / Ce texte contient un caractère non accepté. |
| `long_not_available` | Les 50 minutes ne sont plus possibles à cette heure. Vous pouvez réserver 25 minutes. |
| `booking_not_found` | Ce rendez-vous n’existe plus. Vos rendez-vous sont à jour. |
| `session_started` | Ce rendez-vous a déjà commencé : il ne peut plus être annulé. |
| `reason_required` | L’heure limite est passée : choisissez un motif pour annuler. |
| `booking_moved` | Ce rendez-vous a changé de jour. Vos rendez-vous sont à jour. _(can’t happen before « Déplacer »)_ |
| `timetable_invalid`, `request_id_required`, `bad_request`, anything unknown | Une erreur est survenue. Rien n’a été modifié. Merci de réessayer. |
| No network | Connexion interrompue. Nous vérifions si votre action a été enregistrée. |
| Still no network | Pas de connexion. Votre action n’a peut-être pas été enregistrée : merci de vérifier vos rendez-vous une fois la connexion rétablie. |

- **`slot_not_available` must not say « vient d’être réservé »,** as `ARCH:424` suggests. The server gives the same answer for a time taken, closed or protected so that students can't tell which (`ARCH:421`, rule 2).
- `google_only`, `testers_only`, `account_conflict` and `account_locked` belong to the sign-in screen, `[0]` step 4.

**What became of a request (not errors) [PROPOSAL]:**

| Case | Sentence |
|---|---|
| `refused` | La conseillère d’orientation ne peut malheureusement pas vous recevoir le {jour} à {heure}. Vous pouvez choisir un autre créneau. _(from `refusedMessage`)_ |
| cancelled, by `counselor` | Nous sommes désolés : votre rendez-vous du {jour} à {heure} a dû être annulé. Vous pouvez choisir un autre créneau. _(from `cancelledByCounselorMessage`)_ |
| cancelled, by `school` | Le lycée est fermé le {jour} : votre rendez-vous est annulé. Vous pouvez choisir un autre créneau. |
| cancelled, by `student` | nothing: they did it themselves |

## 8. What is missing or contradictory

Read in the code on 2026-12-25. « Reproduced » = run with small scripts kept outside the repo, on the real functions and components of `main`, with invented data in the server's shape. **1 and 5 to 7 need a decision. 2 to 4 are bugs waiting for real data. 8 to 14 are for the builder.**

1. **No step builds « Choisir votre classe ».** `docs/sections.md:33, 37` don't have it, nor does `ARCH:800` in its list of new screens; `v1-scope.md:20` requires it. Without it no student can book. → start of step 1.
2. **The window that says « Vous avez déjà un rendez-vous » won't open.** `BookingDialog.jsx:35` needs a setting the database doesn't have (`20261220000000_main_tables.sql:98-107`). Reproduced. → the store adds it.
3. **A saved timetable without Q1/Q2 breaks the page.** `timetable.js:77` from `TimetableCard.jsx:61` and `availability.js:22`. Reproduced. `ARCH:577` says saving doesn't need to wait: true for the server, false for the screen.
4. **`upcomingBookingFor` is wrong three ways** (`selectors.js:59-64`), all reproduced: an appointment whose time isn't in the list disappears from the card; 10:05–10:55 reads 10:05–10:30; a session ended at 9:05 still blocks at 10:00 what the server allows (`ARCH:936`).
5. **A student isn't told that a request was refused.** « Vos messages » goes (`ARCH:797`), e-mails come at M4, and the card simply disappears. PR #60 sends what is needed; no screen is planned for it. **[PROPOSAL]** one line where « Votre rendez-vous a été annulé. » shows today, until that day is over or they book again.
6. **The longer appointment has no step,** on this side either (the same gap as on the counselor's side, `docs/counselor-screens.md`). Decided (`v1-scope.md:96-106`), built on the server, absent from `docs/sections.md:37` and the minimum pilot.
7. **Rule 2 against PR #60: settled.** A day closed until tomorrow sends `free_tomorrow` and no time (`docs/rules.md`, rule 2; ARCH 8.4).
8. **`long_not_available` against `v1-scope.md:99`.** The scope says that if the next time goes, the request « simply becomes a normal 25-min one ». True once the request exists; at the moment of sending, the server refuses everything (`BOOK:512-518`). → the « Réserver 25 minutes » button.
9. **One preview is missing from the list of those to remove:** `BookingDialog.jsx:95-98` (`v1-scope.md:25` and `ARCH:798` name the others).
10. **« Now » read « once at load » (`ARCH:792`) isn't enough:** a tab stays open for days. → at each reload.
11. **`ARCH:795`, « `availability.js` works unchanged »,** is true only with the repairs of section 6, and `studentDayNote` must change: PR #60 no longer sends the times of a `same_week` day.
12. **Three ways to be signed out, not one.** `not_signed_in` comes from our functions, but Supabase may refuse an expired session or a missing one before they run, with its own codes. `src/lib/api.js` must turn all of them into the same sentence. _(From how Supabase works in general; to check with a real call.)_
13. **The maintenance switch has no reader.** `ARCH` plans `app_status()`; no migration has it. Until M5 the student learns it only from `book_slot`'s `maintenance`.
14. **Old words that mislead:** `MyBookingCard.jsx:161-162` still says pending requests are declined; `ARCH:802` says « Supprimer » for the button « Retirer »; `ARCH:793` says « Fermé » for the note « Réservations closes ».

**True only from M4:** every sentence saying that a message left or that she « a été prévenue » (`StudentView.jsx:53`, `MyBookingCard.jsx:46`, `messages.js:35`). Fine with fake data; not with a real student.

**Not checked:** a real call from a browser (`api.js` doesn't exist and nobody can sign in yet); the database functions were read, not run (no Docker here); how each phone's apps name themselves; starting Supabase's full stack in CI; the look of anything new.

## 9. Questions for Nadim
1. « Choisir votre classe »: at the start of step 1? And its look.
2. How should a refused or cancelled appointment be told on screen (5)?
3. Is the longer appointment in the pilot (6)? Same question as on the counselor's side.
4. The timetable in the pilot: left out, or « Compatible » only when free in both weeks (step 3)? We recommend leaving it out: it is optional, and January is short.
5. ~~Codex B1: the times of a day closed until tomorrow~~: settled in PR #60, only the mark is sent (7).
6. `@playwright/test` 1.66.1 for step 5: yes?
7. The looks: the class, the longer appointment, « ouvrez dans Safari ou Chrome ».
8. The French sentences of sections 4 and 7, and the one about silence (step 1).
