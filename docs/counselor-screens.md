# Counselor screens: build plan for section `[B]`

_Written 2026-12-25 from the code on `main`. For whoever builds `docs/sections.md`, section `[B]`, steps 1 to 4, once `[0]` is finished. `docs/architecture.md` stays the reference. **[PROPOSAL]** = our idea, not decided. All French sentences marked so wait for Nadim._

**Short names used below:** `ARCH` = `docs/architecture.md`. `SQL-1` = `supabase/migrations/20261222100000_counselor_actions.sql`. `SQL-2` = `…20261223000000_counselor_day_and_settings.sql`. `SQL-3` = `…20261223100000_closure.sql`. A number after `:` is a line. Component files are in `src/components/counselor/`.

**In one sentence:** the screens exist (the demo) and the server functions exist; this work plugs one into the other, like changing the engine without repainting the car.

**Out of the pilot:** « Déplacer ». Remove the button and every mention of it: `BookingDetailsDialog.jsx:107-129, 158-170, 215-218`, `UpcomingDialog.jsx:34`, `CounselorView.jsx:126`.

## 0. Before step 1

These are not `[B]`'s own files, so they come first, in their own pull requests.

**A. One small database addition: Claude builds it** (Nadim, 2026-12-26). Three things she needs come from no function (gaps 1 to 3, section 7): the recorded closed days, the server's clock, and the online appointments a closure cancelled, which her e-mail lists and her screen must too. For the first two, one read: `counselor_days(p_from)` → `{ now, closed: [{ day, closed_at, list_due_at }] }`. For the third, `counselor_bookings` or this read must send them: decided in that pull request, and her other screens must not start showing them by accident. It is a new read for her, so a Codex checkpoint (who can read what), and it takes the single database place (`docs/sections.md`, rule 2). Step 1 can start without it; step 3 can't finish without it.

**B. `list_days_off(p_from, p_to)`: done.** Holidays and closures, by name. On `main` since PR #60 (2026-12-25), but not on `cio-dev` yet: it is sent there when Nadim asks.

**C. Shared files to change (`[0]`, `docs/sections.md` rule 6).** _PR #73 (foundation step 3) does what the live app needs here, and builds `src/lib/api.js`, the error sentences and her store (section 5). The demo keeps its old rules until M3. Line numbers below are from before it._

| File | Change | Why |
|---|---|---|
| `src/state/selectors.js:17` `activeBookingForSlot` | a booking can hold two slots. [PROPOSAL] look in `booking.slotIds` when there is one, else `slotId` | the second half of 50 minutes reads « Disponible » (reproduced) |
| `src/state/selectors.js:90` `cutoffSummary` | waiting requests go with the confirmed ones, marked as accepted automatically; no more `declined` | the rule changed (`v1-scope.md:65`) |
| `src/lib/messages.js:176` `summaryMessage` | remove « Demandes refusées automatiquement »; add the mark, meetings in person, and an empty day | same, and `v1-scope.md:72`. The demo's tests of both change with them |
| `src/lib/rules.js:266` `nextSummary` | pick the list from the closed days first, whatever the calendar says, with a test | ARCH:559 |
| `src/lib/rules.js:229`, `selectors.js:43, 49`, `WeekView.jsx:144` | days off come from the server, not from the bundled `schoolCalendar.js` | ARCH:616: a closure day would offer « Ouvrir toute la journée », then be refused |
| `src/lib/topics.js` or a new file | labels of the four reasons for a longer time | they exist only in the database today |
| Where the error sentences live (`src/lib/api.js`, `[0]` step 3) | section 6 below | one place for all sentences |

## 1. Rules for every step

**Every action**
1. Make one id per click with `crypto.randomUUID()`. The same click sent again keeps its id; a new click gets a new one (ARCH:436).
2. Disable the button until the answer comes. Nothing shows as done before the server says yes (ARCH:815).
3. **Yes:** reload slots and bookings, then the toast.
4. **An error code:** show its sentence (section 6), reload, never send again by itself (ARCH:440).
5. **No answer (network):** for a time of the grid, « Ouvrir / Fermer toute la journée », or the settings: reload first, and send again, same id, only if what she clicked still looks as it did before the click (ARCH:436). For an answer, a cancellation, **« Annuler les rendez-vous de la journée »**, a copy, its undo or a meeting in person: always send the same call again, same id. The whole day is then cancelled, an appointment made in between included (Nadim, 2026-12-26). Not once she has changed the same thing herself since: she is then told to look at the grid.

Send **every** parameter, `null` when empty: only `update_settings` and the two reads have default values.

**What is loaded:** `counselor_slots` and `counselor_bookings` with `p_from` = the earlier of today and (Monday on screen − 7 days). They return everything from that day on. Reload at load, on a change of week, when the tab comes back, after each action, and every 60 s while visible (ARCH:789-791).

**Two calls can disagree for a moment.** A booking whose slot isn't in the list must never break the screen: use the booking's own time, `timeOf(booking)`.

**States, on every screen**

| State | What she sees |
|---|---|
| First load | the loading screen of `[0]` step 4, never an empty grid (it would look like « Fermé » everywhere) |
| Reload | the old data stays; nothing jumps |
| Action under way | that button is disabled |
| Refused | toast with the sentence, then fresh data |
| Network lost | what was loaded stays; toast; actions follow point 5 |
| Another device changed it | the last click wins on the grid; elsewhere the error code says so. The 60 s reload catches up |
| Signed out, or account removed | `not_signed_in` / `not_counselor`: back to the sign-in screen |

**Tests, every step:** unit tests of the conversion on real server answers (exact fields: `42_counselor.test.sql`), with fake names only (« Élève Test 1 »); `docs/definition-of-done.md`; compare with `demo-final` at 375, 390 and 1280 px, light and dark. Nobody can sign in on `cio-dev` yet (`docs/STATUS.md`), so trying it for real waits for the Google key.

**PR #67** (merged on 2026-12-26) stops the second click of a double-click for half a second (`doubleClick.js`). Keep it, and still disable buttons. PR #90 covers the rest: a request in the calendar, « Fermer toute la journée », Enter twice on « Annuler », and closing a window with ✕ or by clicking around it (the second click could change the calendar behind).

## 2. Step 1: her grid

**She** picks « Ouvrir aux élèves » or « Temps protégé », clicks times, opens or closes a whole day, copies last week, and can undo the copy. **Ctrl + click (⌘ on a Mac) is « Temps protégé »,** whatever the tool; she can pick another key or none in « Réglages », kept in her browser (`src/lib/protectShortcut.js`; Nadim, 2026-12-30). Keep both when the grid is connected.

| Control | Demo today | Server call | Comes back | Codes |
|---|---|---|---|---|
| A time | `toggleCell(date, time, tool)` | `set_cell(p_date, p_start, p_kind, p_request_id)`; `p_kind` = `'none'` if the time already is what the tool sets, else the tool (`'open'` / `'protected'`) | nothing | `bad_request` `day_past` `not_school_day` `bad_slot_time` `cell_has_booking` |
| « Ouvrir toute la journée » | `openDay(date)` | `open_day(p_date, p_request_id)` | nothing | `bad_request` `day_past` `not_school_day` |
| « Fermer toute la journée » | `closeDay(date)` | `close_day(p_date, p_request_id)` | nothing | `bad_request` `day_past` |
| « Copier la semaine précédente » | `copyPreviousWeek(weekStart, today)` | `copy_previous_week(p_week_start, p_batch_id)`; a Monday | how many copied times are there | `bad_request` `day_past` |
| « Annuler » in its toast | `undoCopy(batchId)` | `undo_copy(p_batch_id)`; the copy's own id | nothing | `bad_request` |

All of them, like every call below, can also answer `not_signed_in` and `not_counselor`.

**To do**
- **Copy: always call the server and show its number.** The demo counts first and stops at 0 (`CounselorView.jsx:105-110`). The server's count can differ: the screen doesn't know which times were opened only by a meeting (`before_meeting`, not sent).
- Offer « Annuler » even when 0 times were copied (ARCH:527).
- Reload the grid after a network error before sending again; a new id for each click, tested (ARCH:436).
- The toast after closing a day: count with the booking's own date, and end with « pour l’annuler » (ARCH:462).
- A closed day must show its name even if protected time is left on it (gap 5).
- 7:45 comes back « Temps protégé » after « Ouvrir toute la journée »: normal (SQL-1:420).

**Test:** open, protect, close; the same click sent twice; a click on a phone while the laptop is out of date; a Friday past its cutoff; a holiday; a closure; a copy into an empty week, a full week, a past week; undo after a student booked a copied time; a week of 30-minute slots with the setting at 25.

**Look:** nothing new, except the closed day with protected time. **Codex:** no.

## 3. Step 2: bookings, requests, cancelling

**She** sees who booked, answers a request in one click, opens a booking for its details, and cancels it.

| Control | Demo today | Server call | Comes back | Codes |
|---|---|---|---|---|
| « Accepter » | `acceptRequest(id, now)` | `answer_request(p_booking_id, 'accept')` | the booking | `bad_request` `booking_not_found` `already_answered` `request_expired` `not_school_day` `booking_moved` |
| « Accepter (50 min) » (new) | none | `answer_request(p_booking_id, 'accept_long')` | the booking | the same, plus `not_requested` `long_not_available` |
| « Refuser » | `refuseRequest(id, now)` | `answer_request(p_booking_id, 'refuse')` | the booking | `bad_request` `booking_not_found` `already_answered` `request_expired` `booking_moved` |
| « Annuler et prévenir l’élève », « Fermer aussi ce créneau » | `counselorCancel(id, closeSlot, now)` | `cancel_booking(p_booking_id, p_close_slot)`; `true` / `false`, never empty | the booking | `bad_request` `booking_not_found` `session_started` `booking_moved` |

The second parameter of `answer_request` is named `p_answer`. `booking_moved` can't happen before « Déplacer » exists.

**To do**
- **Two known bugs, both reproduced on 2026-12-25** (the real components run with the missing data; each stops with a `TypeError`):
  - `BookingDetailsDialog.jsx:42-46`: the window breaks when the booking's slot isn't in the list. Fix: `… ?? slotSnapshot ?? timeOf(booking)`. The demo can't get there; real data can (two calls a moment apart, a meeting the school cancelled).
  - **A meeting given in person has no student.** `student.name` breaks `UpcomingDialog.jsx:57`, `CounselorCell.jsx:70, 80, 84`, `BookingDetailsDialog.jsx:92, 94`, and `who` and `bookingLine` in `messages.js:134, 168`. Fix: the store always gives a `student` (section 5), and the screens skip an empty class.
- **The window will close by itself after an answer.** It lives on `bookings.find(…)` (`CounselorView.jsx:86, 224`), and a refused or cancelled booking is no longer sent (SQL-3:541). So « Demande refusée » / « Rendez-vous annulé » would never show. [PROPOSAL] Close the window and say it in a toast, as the requests list does.
- The message previews go: « Aperçu du rappel », « Voir le message » (`v1-scope.md:25`). They used the student's e-mail, which the server never sends.
- **Hide the buttons once the session has started** (`hasStarted`), not only once the day is over (`BookingDetailsDialog.jsx:46`): the server says `session_started`.
- Past the cutoff a request reads as « Confirmé », marked as accepted automatically. She says no with « Annuler ».
- **The student cancelled first, and she had asked to close the time** (`cancelled_by` isn't `counselor`): reload, and only then tell her whether the time is still open; both times for 50 minutes (ARCH:509).
- **« Refuser » lost on the network, on a confirmed booking whose longer time was waiting:** the second try says `already_answered` although it worked (ARCH:508). Reload; if the longer time is gone and the appointment is there, it is a success.
- Meeting in person: « fermer le créneau » ticked by default (ARCH:530; the demo ticks it for everyone, `:36`). Its button must not say « prévenir l’élève »: no e-mail goes out. [PROPOSAL] « Annuler ce rendez-vous », with « Aucun e-mail ne part : pensez à prévenir l’élève. »
- **A meeting in person the school cancelled** arrives with `status: 'cancelled'`: show it as cancelled (ARCH:551). [PROPOSAL] a line « Annulé (fermeture de l’école) : à prévenir » in « Prochains rendez-vous », kept until that day is over. Only she can tell that student.
- Request with a longer time (`long_status: 'requested'`): the reason, and three buttons. On a booking already confirmed (approval mode off), « Refuser » declines only the extra time (ARCH:458), and that booking must be in the requests list too: today it only takes `pending` (`CounselorView.jsx:90`).
- A 50-minute appointment fills two cells but counts as one « réservé » (`weekCounts` counts slots, `:39-49`).

**Test:** the table of ARCH:497-506; accept on one device, refuse on the other; one minute before, at, and after the cutoff; cancel at the minute the session starts; the student cancels first; double-click and Enter twice; approval mode off with a request still waiting; a meeting with no name and no topic.

**Look, Nadim first:** the 50-minute request and appointment, the « accepté automatiquement » mark, the meeting in person, and the one the school cancelled. **Codex:** no.

## 4. Steps 3 and 4

### Step 3: « Liste définitive », notifications, settings

**She** reads the next list, sees late cancellations with their reason, and changes a setting in one click.

| Control | Demo today | Server call | Comes back | Codes |
|---|---|---|---|---|
| « Liste définitive » | `cutoffSummary(state, now)` | none: worked out from the bookings, the closed days and the days off | – | – |
| « Vos notifications » | `state.notifications` | none: the bookings with a `late_reason` | – | – |
| « Durée d’un créneau » | `updateSettings({ slotMinutes }, now)` | `update_settings(p_request_id, p_slot_minutes)` | nothing | `bad_request` |
| « Heure limite de réservation » | `updateSettings({ cutoffTime }, now)` | `update_settings(p_request_id, p_cutoff_time)` | nothing | `bad_request` |
| « Valider chaque réservation » | `updateSettings({ approvalMode }, now)` | `update_settings(p_request_id, p_approval_mode)` | nothing | `bad_request` |
| « Thème » | `useTheme` | none: stays on the device | – | – |

**To do**
- Send **only the setting she changed**, or an old screen would undo a change made on another device.
- **An earlier hour can close one day at once and accept its waiting requests: say so before saving** (ARCH:531). Only the day after tomorrow is concerned, when the new hour has already passed today (SQL-2:492-499; `closuresBeforeHourChange` in `rules.js:161`). [PROPOSAL] ask only in that case; every other change stays immediate: « Les réservations pour le {jour} seront closes tout de suite, et les demandes en attente pour ce jour seront acceptées. »
- « Durée d’un créneau »: say that a copied week keeps its length (ARCH:525, `v1-scope.md:69`). [PROPOSAL] « S’applique aux semaines pas encore préparées. Une semaine copiée garde la durée de la semaine d’origine. »
- « Valider chaque réservation », when on [PROPOSAL]: « … Sans réponse de votre part à l’heure limite, la demande est acceptée. »
- Remove « Pour la démo, s’applique aussi à la vue élève. » (`SettingsSheet.jsx:150`).
- Her list uses the recorded closing and list times (ARCH:532, 559). A meeting in person is in it, marked « en personne » (ARCH:470).
- Notifications: sort by `cancelled_at` (`MessageList` only reverses the order it gets). [PROPOSAL] show only sessions from today on, or going back to an old week would bring old ones back.
- « Envoyé automatiquement… » (`CounselorShortcuts.jsx:33`) is only true once the e-mails exist (M4).

**Test:** hour moved later after a day closed (it stays closed, same list time); hour moved earlier past the moment; the list on a Thursday, a Saturday, before a break, after the last school day; an empty day; a day closed by the school between the cutoff and the list; a late cancellation; a setting changed on two devices.

**Look, Nadim first:** the question before an earlier hour, the new sentences, the list's text. **Codex:** only for the database addition of section 0.

### Step 4: « Ajouter un rendez-vous », « Annuler les rendez-vous de la journée »

Both are new on screen: **Nadim approves the look before anything is built** (`v1-scope.md:64, 79`).

| Control | Demo today | Server call | Comes back | Codes |
|---|---|---|---|---|
| « Ajouter un rendez-vous » | none | `add_in_person_booking(p_date, p_start, p_name, p_topic, p_request_id)`; name and topic can be `null` | the booking | `bad_request` `name_invalid` `topic_invalid` `day_past` `session_started` `not_school_day` `bad_slot_time` `slot_not_available` |
| « Annuler les rendez-vous de la journée » | none | `cancel_day(p_date, p_request_id)` | nothing | `bad_request` `day_past` |

**« Ajouter un rendez-vous »**
- Any time without an appointment, closed, open or protected, from now on; no student rule applies (ARCH:465-466).
- Name: 40 characters at most, live counter, checked with `trimText` and `isCleanText(text, 40)` (`src/lib/text.js`). Empty is fine: « Rendez-vous en personne ».
- Topic: the whole list of `topics.js` without « Autre ».
- A retry must carry the same name, topic and time, or it is `bad_request` (ARCH:528). So keep the form as sent until the answer. **After a lost connection the fields stay locked and « Réessayer » sends the same id** (`docs/mockups/ajouter-rendez-vous.html`): a new id would say « vient d’être réservé » about her own meeting, or add a second one. If she gives up instead, reload the grid: the meeting may be there. If it was recorded and cancelled since, the action throws `changed_meanwhile`: unlock the fields, and her next click is a new meeting.
- [PROPOSAL] A third choice next to « Ouvrir aux élèves » and « Temps protégé »: she picks it, clicks a time, and a small window opens. Few clicks, and the time is never typed.

**« Annuler les rendez-vous de la journée »**
- It cancels what hasn't started, then closes the free open times. Protected time stays. She can open the day again (SQL-3:101-104).
- It returns nothing, and the cancelled bookings disappear from what she reads. So the confirmation shows, **before** she confirms, how many appointments and the names of the meetings in person, who get no e-mail. Reload just before opening it.
- Nothing can undo it: always a confirmation, and its last button must not sit where the first one was (double-click).
- **Never with real students before the e-mails exist (M4):** they would come for nothing (ARCH:534).

**Test:** a meeting on a closed, open and protected time; on the second half of a 50-minute appointment; on a time a student books at that moment; at a time gone by today; 40 and 41 characters; the same click sent twice; a day cancelled at 8:55 while an 8:40 session goes on; the same click sent twice, with a new booking in between (the new one is cancelled too, if the first try was lost; if it had worked, the second does nothing).

**Codex:** no, if nothing changes on the server.

## 5. From the server's answers to the screens' shape

The store does this, so the screens hardly change. `[B]`'s own store file, once `[0]` step 3 has made it.

**`counselor_slots(p_from)`** (exact fields: SQL-1:275-280)

| Server | Screens | Note |
|---|---|---|
| `id`, `date`, `kind` | the same | `kind`: `'open'` or `'protected'`; no row = closed |
| `start_time`, `end_time` | `start`, `end` | already `"08:40"` |

**`counselor_bookings(p_from)`** (SQL-1:236-247, plus `20261221000000_book_slot.sql:224-241`)

| Server | Screens | Note |
|---|---|---|
| `id`, `date`, `status`, `topic` | the same | `status` is already right past the cutoff. `topic` is empty once refused or cancelled |
| `start_time`, `end_time` | `start`, `end` | `end` is the end of the second slot for 50 minutes |
| `slot_id` | `slotId` | the first slot only; empty once closed. [PROPOSAL] `slotIds`: for an active booking, every slot of that date inside its time |
| `topic_other` | `topicOther` | |
| `auto_accepted` | `autoAccepted` | new; replaces `autoDeclined` |
| `long_status` | `longStatus` | new: empty, `requested`, `granted`, `dropped` |
| `long_reason`, `long_reason_other` | `longReason`, `longReasonOther` | new; empty once declined |
| `cancelled_by` | `cancelledBy` | new: `student`, `counselor`, `school` |
| `late_reason` | `lateReason` | the ids of `LATE_CANCEL_REASONS` |
| `cancelled_at` | `cancelledAt` | a moment like `2027-01-14T07:00:00+00:00`: turn it into Beirut time with `nowInBeirut(new Date(…))` |
| `source` | `source` | new: `online`, `in_person` |
| `student_name`, `class_name`, `in_person_name` | an entry in `students` | below |

Not sent: the student's account, e-mail or level, and when the booking was made. The screens need none of them once the previews are gone.

- **`students`** (ARCH:491): one entry per booking, `{ id: <booking id>, name, className }`, and `studentId` = the booking's id. In person: `name` = `in_person_name`, else « Rendez-vous en personne »; `className` empty.
- **`notifications`**: each booking with a `late_reason` → `{ id, kind: 'lateCancel', bookingId, studentId, slot: timeOf(b), reason, ...lateCancellationNotice(…), sentAt: cancelledAt }`.
- **`settings`**: read straight from the table `public.settings`. `slot_minutes` → `slotMinutes`, `approval_mode` → `approvalMode`, `booking_horizon_weeks` → `bookingHorizonWeeks`, `cutoff_time` → `cutoffTime`, **cut to `"13:35"`**. The database sends `"13:35:00"` (`rules.js:95`); the rules cope, but the list in Réglages would look empty.
- **`closedDays`**: `{ [day]: { closedAt, listAt } }`, both `{ date, time }`. No function gives it yet (gap 1).
- **`messages`**: gone.

**Where the frozen demo and the server differ on purpose** (test each one, ARCH:510)

| | Demo | Server |
|---|---|---|
| Approval mode | off at the start (`mockData.js:47`) | on by default |
| Request unanswered at the cutoff | refused | accepted at the normal length, `auto_accepted` |
| « Ouvrir toute la journée » | opens 7:45 too | 7:45 becomes protected |
| 50 minutes | doesn't exist; the second slot looks free | one booking on two slots |
| Meeting in person | doesn't exist | a booking with no student |
| Cancelled by the school | doesn't exist | only the meetings in person are sent to her |
| Refused, or cancelled in time | stays in the list | no longer sent |
| Cancelling | also after the session has started | `session_started` |

## 6. A French sentence for each code

None of these is in `messages.js`; three reuse words from elsewhere (noted). All **[PROPOSAL]**.

| Code | Sentence |
|---|---|
| `not_signed_in` | Votre session a expiré. Merci de vous reconnecter. |
| `not_counselor` | Ce compte n’a pas accès à cette page. |
| `no_profile`, `not_school_account` (from `my_role` and `list_days_off`) | Merci de vous connecter avec votre compte CPF. |
| `day_past` | Ce jour est passé : il ne peut plus être modifié. |
| `day_past` (copy) | Cette semaine est passée : il n’y a plus rien à y copier. |
| `not_school_day` | Il n’y a pas cours ce jour-là : aucun créneau ne peut y être ouvert. |
| `not_school_day` (answer) | Il n’y a pas cours ce jour-là : cette demande ne peut être que refusée. |
| `bad_slot_time` | Les horaires de cette semaine ont changé. Le planning est à jour, vous pouvez réessayer. |
| `cell_has_booking` | Un rendez-vous est prévu à cette heure. Pour libérer le créneau, annulez d’abord le rendez-vous. |
| `slot_not_available` | Ce créneau vient d’être réservé. Vous pouvez choisir une autre heure. _(ARCH:430 says « réservé en ligne », but it can also be her own other device)_ |
| `booking_not_found` | Ce rendez-vous n’existe plus. Le planning est à jour. |
| `already_answered` | Cette demande a déjà reçu une réponse, ou l’élève l’a annulée. Le planning est à jour. |
| `request_expired` | L’heure limite est passée : la demande a été acceptée automatiquement. Vous pouvez encore annuler le rendez-vous. |
| `long_not_available` | Les 50 minutes ne sont plus possibles : le créneau suivant n’est plus libre. |
| `not_requested` | Les 50 minutes ne sont plus possibles pour ce rendez-vous. Le planning est à jour. _(the reason can be another: she already answered at 25 minutes on another device)_ |
| `session_started` (cancel) | Ce rendez-vous a déjà commencé : il ne peut plus être annulé. |
| `session_started` (add) | Cette heure est déjà passée. Vous pouvez choisir une heure à venir. |
| `name_invalid` | 40 caractères maximum. / Ce texte contient un caractère non accepté. _(both from `topics.js:50-51`; the screen can tell which)_ |
| `topic_invalid` | Merci de choisir un sujet de la liste, ou aucun. |
| `booking_moved` | Ce rendez-vous a changé de jour. Le planning est à jour. |
| `bad_request`, anything unknown | Une erreur est survenue. Rien n’a été modifié. Merci de réessayer. |
| No network | Connexion interrompue. Nous vérifions si votre action a été enregistrée. |
| Still no network | Pas de connexion. Votre action n’a peut-être pas été enregistrée : merci de vérifier le planning une fois la connexion rétablie. |

- « Rien n’a été modifié » is only for an answer from the server; never after a lost reply.
- `day_past`, `not_school_day` and `session_started` need two sentences each, by action. ARCH:420 plans one per code.
- The student cancelled first (not an error) [PROPOSAL]: « L’élève avait déjà annulé ce rendez-vous. », then, once reloaded, « Le créneau est encore ouvert. » if so.

## 7. What is missing or contradictory

Checked in the SQL and the screens on 2026-12-25. **1 to 3 are Claude's pull request (section 0, A). 4 and 5 need a decision; 6 is decided. 7 to 10 are for the builder to know.**

**Missing on the server**
1. **The closed days.** `private.days_closed` (`20261220000000_main_tables.sql:602`) is read by no public function. After she moves the hour, her locks, the closing time in her tooltips and the time of her list can be wrong. → section 0, A.
2. **The server's clock, for her.** ARCH:792 corrects the phone's clock with the server's. Only `list_bookable_slots` sends it (8.4), and only students may call it. → same function.
3. **The list on screen can't show what the school cancelled.** ARCH:604 wants her list to show appointments cancelled by a closure. `counselor_bookings` sends only the meetings in person among them (SQL-3:541-542), not the online ones. The e-mail (M4) will be able to, the screen won't. **Answered (Nadim, 2026-12-26): the screen matches the e-mail exactly.** → section 0, A. Also missing on screen: a request accepted at the cutoff that she then cancels, though Nadim wanted requests kept on the list (`docs/decisions.md`, 2026-12-25; that decision still speaks of the old « declined »). → Settle it with the e-mail's text, since both must say the same.

**Contradictions**
4. **« Before she saves » against « immédiatement ».** ARCH:531 wants a warning before an earlier hour is saved, but Réglages has no save button on purpose (`SettingsSheet.jsx:33, 49`). → a question only when a day would really close (step 3).
5. **A closed day would hardly ever show its name.** « Ouvrir toute la journée » protects 7:45 (SQL-1:420), a closure keeps protected time (SQL-3:50-57), and the grid hides the name as soon as one slot is left (`CounselorView.jsx:171`, `WeekView.jsx:141-148`). So a day she had opened that way shows a normal-looking grid during a strike, not « Grève ». → always show the name; the grid under it if something is left. Look: Nadim.
6. **The longer appointment has no step.** **Answered (Nadim, 2026-12-26): it is in the pilot,** so in step 2 (`docs/sections.md` and `docs/roadmap.md` now say so).
7. **« Fermer aussi ce créneau ».** ARCH:530 says `cancel_booking` leaves the time open unless asked. It has no default: empty is `bad_request` (SQL-2:594). The demo already ticks the box. Nothing to build, only to keep.
8. **One sentence per code** (ARCH:420) doesn't work for three codes (section 6).
9. **The loaded window has an end in ARCH:789** (« that week's end »), but the reads only take a first day. Harmless: more is loaded, nothing is missing.
10. **« Rien à copier »** can be wrong if the screen decides alone (step 1).

**True only from M4:** every sentence saying that a message has left (`CounselorView.jsx:99`, `BookingDetailsDialog.jsx:71, 133, 168, 181`, `CounselorShortcuts.jsx:33`). Fine with fake data; not with a real student. Waiting requests already read as accepted past the cutoff, even without the timed job (`20261221000000_book_slot.sql:181`).

**Small known glitch:** a request she refuses in the last instant before the cutoff could show as accepted until the next reload (PR #60's notes on `counselor_bookings`). Nothing wrong is stored.

**Not checked:** a real call from a browser (nobody can sign in yet), and the look of anything new.

## 8. Questions for Nadim
_Answered on 2026-12-26: 50 minutes is in the pilot, the list matches the e-mail exactly, Claude builds the database addition._
1. The looks: step 2 (50 minutes, in person, cancelled by the school), step 3 (question before an earlier hour), step 4 (both buttons), the name of a closed day (5).
2. The French sentences of section 6.
