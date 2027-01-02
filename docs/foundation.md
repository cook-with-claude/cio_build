# Foundation: build plan for `[0]` steps 3 and 4

_Written 2026-12-25, checked again the same day against `main` with PR #60 and #69 merged (`062732b`). For whoever builds `docs/sections.md`, section `[0]`, steps 3 and 4. `docs/architecture.md` stays the reference. **[PROPOSAL]** = our idea, not decided. New French sentences and looks wait for Nadim._

**Short names:** `ARCH` = `docs/architecture.md` on `main`. `SQL-60` = `supabase/migrations/20261224000000_student_reads.sql` (PR #60). `CS` = `docs/counselor-screens.md` (the counselor side's plan). `REV-60` = `docs/reviews/2026-12-25-student-reads.md`. A number after `:` is a line.

**In one sentence:** step 3 lays the pipes between the screens and the database, step 4 puts the front door on.

**Where it stands:** step 3 is built in PR #73 (pull requests 1 to 3 of section 6, in one): `api.js`, the French sentences, the two stores, the clock, the build guard. Where this plan and that code differ, the code is right. Step 4 is built too (`src/state/session.js`, `src/LiveApp.jsx`): what differs from this plan is listed at the end of section 4. **Next:** pull request 5 of section 6 (the 30 days), before any real student signs in. `cio-dev` doesn't have PR #60's migration yet: it is sent there when Nadim asks.

## 1. `src/lib/api.js`: the only file that talks to Supabase

`createApi(client)` returns the calls below. The real client is made in one place; tests pass a fake one. Screens and stores never import Supabase.

### Every call

Every function also answers `not_signed_in`. **S** = every student function also answers `no_profile`, `not_school_account`, `not_a_student`. **C** = every counselor function also answers `not_counselor`. Send **every** parameter, `null` when empty.

**Both sides**

| `api.` | Server | Answer | Other codes |
|---|---|---|---|
| `myRole()` | `my_role()` | `'counselor'` or `'student'` | `no_profile` `not_school_account` |
| `settings()` | table `settings`, one row | `slot_minutes`, `cutoff_time` (`"13:35:00"`), `approval_mode`, `booking_horizon_weeks` | none: no row = no profile |
| `daysOff(from, to)` | `list_days_off(p_from, p_to)` | `[{ date, label }]`, weekdays, 401 days at most | `no_profile` `not_school_account` `bad_request` |

**Student (S)**

| `api.` | Server | Answer | Other codes |
|---|---|---|---|
| `myProfile()` | table `profiles`, own row: `id, full_name, class_name, level, class_year` | that row. Never ask for `email` | none |
| `listClasses()` | `list_classes()` | `[{ name, level }]` | |
| `chooseClass(name)` | `choose_my_class(p_class)` | `{ class_name, level, class_year }` | `class_invalid` `class_already_set` `no_school_year` |
| `bookableSlots()` | `list_bookable_slots()` | `{ now, days: [{ date, reason, label, free_tomorrow }], slots: [{ id, date, start_time, end_time, booking_id }] }` | |
| `myBookings()` | `my_bookings()` | list of bookings, without `late_reason` | |
| `myTimetable()` | table `timetables`, own row | `{ school_year, weeks }` or nothing | none |
| `saveTimetable(weeks, requestId)` | `save_my_timetable(p_weeks, p_request_id)` | nothing | `timetable_invalid` `request_id_required` `bad_request` `no_school_year` |
| `deleteTimetable(requestId)` | `delete_my_timetable(p_request_id)` | nothing | only `not_signed_in` `request_id_required` `bad_request` |
| `book(…)` | `book_slot(p_slot_id, p_topic, p_topic_other, p_long_reason, p_long_reason_other, p_request_id)` | the booking | `request_id_required` `maintenance` `class_unknown` `slot_not_available` `day_closed` `not_school_day` `same_week_closed` `too_far` `terminale_only` `one_booking_limit` `too_many_bookings` `topic_invalid` `other_text_invalid` `long_reason_invalid` `long_not_available` |
| `cancelMine(id, reason)` | `cancel_my_booking(p_booking_id, p_reason)` | the booking | `booking_not_found` `booking_moved` `session_started` `reason_required` |

A **booking** = `id, status, auto_accepted, date, start_time, end_time, topic, topic_other, long_status, cancelled_by, late_reason`. `myBookings()` leaves out `late_reason` and adds `long_reason, long_reason_other`. No `slot_id` for a student: the link is the slot's `booking_id`.

**Counselor (C)**. Screens and rules for each: CS 2 to 4.

| `api.` | Server | Answer | Other codes |
|---|---|---|---|
| `counselorSlots(from)` | `counselor_slots(p_from)` | `[{ id, date, start_time, end_time, kind }]` | |
| `counselorBookings(from)` | `counselor_bookings(p_from)` | bookings, plus `source, student_name, class_name, in_person_name, slot_id, long_reason, long_reason_other, cancelled_at` | |
| `counselorDays(from)` | `counselor_days(p_from)`: **doesn't exist** (gap 1) | `{ now, closed: [{ day, closed_at, list_due_at }] }` | |
| `setCell(…)` | `set_cell(p_date, p_start, p_kind, p_request_id)` | nothing | `bad_request` `day_past` `not_school_day` `bad_slot_time` `cell_has_booking` |
| `openDay(…)` | `open_day(p_date, p_request_id)` | nothing | `bad_request` `day_past` `not_school_day` |
| `closeDay(…)` | `close_day(p_date, p_request_id)` | nothing | `bad_request` `day_past` |
| `copyWeek(…)` | `copy_previous_week(p_week_start, p_batch_id)` | a number | `bad_request` `day_past` |
| `undoCopy(batchId)` | `undo_copy(p_batch_id)` | nothing | `bad_request` |
| `answer(id, answer)` | `answer_request(p_booking_id, p_answer)` | the booking | `bad_request` `booking_not_found` `already_answered` `request_expired` `not_school_day` `not_requested` `long_not_available` `booking_moved` |
| `cancel(id, closeSlot)` | `cancel_booking(p_booking_id, p_close_slot)` | the booking | `bad_request` `booking_not_found` `session_started` `booking_moved` |
| `addMeeting(…)` | `add_in_person_booking(p_date, p_start, p_name, p_topic, p_request_id)` | the booking | `bad_request` `name_invalid` `topic_invalid` `day_past` `session_started` `not_school_day` `bad_slot_time` `slot_not_available` |
| `cancelDay(…)` | `cancel_day(p_date, p_request_id)` | nothing | `bad_request` `day_past` |
| `updateSettings(…)` | `update_settings(p_request_id, p_slot_minutes, p_cutoff_time, p_approval_mode)`; `null` = unchanged | nothing | `bad_request` |

**Sign-in** (section 4): `signIn()`, `signOut()`, `onSession(callback)`, `signInError()`.

Not in `api.js`: `move_booking` (after the pilot), `app_status` (M5, gap 11).

### Three kinds of failure
`api.js` always throws one `ApiError { kind, code }`, never Supabase's own error.

| `kind` | How it is recognised | Meaning |
|---|---|---|
| `refused` | HTTP 400, `code: "P0001"`, and `message` is on our list of codes | The server said no. Nothing was written |
| `signedOut` | HTTP 401, the code `not_signed_in`, or HTTP 403 with `42501` (the database took this account's rights away) | Back to the sign-in screen |
| `noAnswer` | no network, our 15 s limit passed, or HTTP 5xx | **We don't know** if it was written |

Anything else is `refused` with the code `unknown`. PostgREST's status codes: [its error page](https://docs.postgrest.org/en/stable/references/errors.html).

**`not_signed_in` will almost never arrive.** Signed-out visitors have no right to run any function, so Postgres refuses first with `42501` (HTTP 401). Someone handling only `not_signed_in` would show « Une erreur est survenue » instead of the sign-in screen.

### Codes to French sentences
One file, `src/lib/errorMessages.js`: `errorSentence(code, action)`. It looks for `action:code`, then `code`, then the general sentence. So a code that needs two sentences gets a second line, and the rest stay as ARCH:420 wants. Unknown text from the server is never shown. The counselor's sentences: CS 6. The student's, all **[PROPOSAL]**:

| Code | Sentence |
|---|---|
| `slot_not_available` | Ce créneau vient d’être réservé ou n’est plus proposé. Merci d’en choisir un autre. |
| `day_closed` | Les réservations pour ce jour sont closes. |
| `same_week_closed` | Pour la semaine en cours, les réservations sont closes pour aujourd’hui. Vous pourrez réserver demain matin. |
| `too_far` | Ce jour n’est pas encore ouvert à la réservation. |
| `not_school_day` | Il n’y a pas cours ce jour-là. |
| `one_booking_limit` | Vous avez déjà un rendez-vous à venir. |
| `too_many_bookings` | Vous avez fait beaucoup de réservations aujourd’hui. Merci de réessayer demain. |
| `terminale_only` | the text of `terminaleOnlyNotice` (`messages.js`) |
| `class_unknown` | Merci de choisir d’abord votre classe. |
| `class_already_set` | Votre classe est déjà enregistrée. En cas d’erreur, merci de passer au bureau du CIO. |
| `class_invalid` | Cette classe n’est plus dans la liste. Merci de choisir à nouveau. |
| `no_school_year` | La nouvelle année scolaire n’est pas encore ouverte. |
| `long_not_available` | Le créneau suivant n’est plus libre. Vous pouvez réserver la durée normale. |
| `topic_invalid` | Choisissez un sujet pour réserver ce créneau. _(from `topics.js`)_ |
| `other_text_invalid`, `long_reason_invalid` | the sentences of `topics.js`; the screen knows which limit |
| `reason_required` | L’heure limite vient de passer : merci d’indiquer un motif. |
| `session_started` | Ce rendez-vous a déjà commencé : il ne peut plus être annulé. |
| `booking_not_found`, `booking_moved` | Ce rendez-vous a changé. Voici la version à jour. |
| `maintenance` | Les réservations sont momentanément suspendues. Vous pouvez passer au bureau du CIO. |
| `not_a_student`, `not_counselor` | none: ask `my_role()` again and show the right side |
| `no_profile`, `not_school_account` | Merci de vous connecter avec votre compte CPF. |
| `timetable_invalid`, `bad_request`, `request_id_required`, unknown | Une erreur est survenue. Rien n’a été modifié. Merci de réessayer. |
| `noAnswer`, reading | Connexion interrompue. Les informations affichées ne sont peut-être plus à jour. |
| `noAnswer`, acting | as CS 6: « Nous vérifions… », then « merci de vérifier… » |
| `changed_meanwhile` | see `CHANGED_MEANWHILE` in `errorMessages.js` |

**Two sentences:** `not_school_day`, `session_started`, `day_past` (CS 6), and `slot_not_available` (student and counselor).

### Sending again
- **One id per click**, `crypto.randomUUID()`, made by the store when the click happens, kept in memory only. The same click sent again keeps it, with the same values; a new click gets a new one.
- **A refusal is never sent again** by itself. Some sentences end with « Le planning est à jour »: if `stale` is true (the reload failed), the screen must show the « reading » sentence instead of that promise.
- **A lost action ends in one of three ways:** done (what was asked is there: a success), changed meanwhile (`ApiError`, kind `changed`, code `changed_meanwhile`), or unknown (the `noAnswer` is thrown). The sentence for « changed » is a **[PROPOSAL]** that waits for Nadim (`CHANGED_MEANWHILE` in `src/lib/errorMessages.js`).
- **It is sent again only from a current read,** never from an outdated one, and never once a newer action touched the same thing: « Supprimer », lost, must not erase a timetable saved since. For the same reason a newer action waits until the older call on the same thing is over. What is left: a request that lands after its 15 s timeout, and a newer action made in another tab or on another device just before the second try (`docs/reviews/2026-12-28-live-data-second.md`, B3). Only the server could refuse them. **[PROPOSAL]** send the version of the timetable that was on screen (a small migration, Codex checkpoint).
- **Two taps on the same button are one,** unless an opposite tap came between them (close, open, close): the third is thrown as `busy`, never said done.
- **A meeting whose retry comes back « cancelled »** was recorded, then cancelled: thrown as `changed`, never recorded anew by itself.
- **After `noAnswer`:** reload first. Then, **once**, with the same id:
  - safe to send again as is: `book_slot`, `choose_my_class`, `cancel_my_booking`, `answer_request`, `cancel_booking`, `add_in_person_booking`, `copy_previous_week`, `undo_copy`, `cancel_day`;
  - only if what was clicked still looks as before the click: `set_cell`, `open_day`, `close_day`, `update_settings`, and the timetable, saved or removed (ARCH:436, CS 1);
  - **the timetable:** the server ignores a tap it has already done, but can't recognise one lost on its way there (REV-60 B2). So reload first, never reuse an id for another grid (it would answer yes and save nothing), and never keep an unsent tap after the page closes.
- supabase-js never repeats a function call by itself (they are POSTs). It repeats plain table reads up to 3 times, waiting 1, 2 and 4 s ([source, 2.121.0](https://cdn.jsdelivr.net/npm/@supabase/postgrest-js@2.121.0/src/PostgrestBuilder.ts)). Switch that off with `.retry(false)`: the 60 s reload does the job.

### Privacy
- Functions are called by POST, so names, topics and ids travel in the body. Never use the library's `get: true` option. The three table reads put only column names in the address; the database already knows who asks.
- No `console.*` with an error, an answer or a parameter. At most a fixed code. No `debug: true`.
- An `ApiError` never carries the server's `details` or `hint`.

## 2. The two stores

| File | What | Whose, afterwards |
|---|---|---|
| `src/state/useStudentStore.js` + `studentState.js` | the student's state and actions; the conversion, as plain functions with tests | `[A]` |
| `src/state/useCounselorStore.js` + `counselorState.js` | the same for her; conversion table in CS 5 | `[B]` |
| `src/state/useLiveData.js` | loading, refreshing, races, the clock: written once | `[0]` |
| `src/state/useSession.js` | signed in or not, and the role | `[0]` |
| `src/lib/api.js`, `errorMessages.js`, `serverClock.js` | sections 1 and 2 | `[0]`; sentences may be added by either side in a small `[0]` pull request |

Both return `[state, actions]` like the demo store. Actions keep their names, return a Promise, and throw an `ApiError` (kind `refused`, `signedOut`, `noAnswer`, `changed`, or `busy`: the same button with something else while the first runs); the screen turns its code into a sentence with `errorSentence`.

**One store per account:** `useStudentStore(api, account)`, `useCounselorStore(api, weekStart, account)`. `account` is the signed-in user's id, with one `createApi(client, { accessToken })` per account. All are required: without them the hooks and `createApi` throw. A new account gets a new store, even with the same Supabase client.

**Shape added to the demo's:** `status: 'loading' | 'ready' | 'error' | 'signedOut' | 'noAccess'`, `stale: true` when the last reload failed, `now: { date, time }`, `daysOff: { from, to, labels: { [date]: label } }`, `busy: { [action]: true }`. `messages` goes. At `signedOut` and `noAccess` (the account lost its role) the data is dropped at once; the app asks `my_role()` again and makes a new store.

**What `accessToken` does (built, `src/state/session.js`):**
- Answer `null` as soon as the session is over, the role is lost or someone else signs in: a tap still waiting for its token is then not sent.
- **Renew before giving up.** The library decides when to renew with the phone's own clock, so a slow phone can send a token the server already calls expired. On the database's 401, `api.js` asks once for a renewed token and sends again (nothing ran); the store ends only if that fails.

### What loads, and when
- **Student:** profile, settings, bookable slots, bookings, days off, timetable. Changing week loads nothing. Asked at once too when the clock passes a waiting request's cutoff, in case she has just moved the hour.
- **Counselor:** settings, `counselorSlots` and `counselorBookings` from the earlier of today and (Monday on screen − 7 days), days off, `counselorDays` once it exists.
- **When:** at opening, when the tab comes back, after each action (yes, no or no answer), when she changes week, and every 60 s while the tab is visible. The timetable and the student's days off: at opening and when the tab comes back. Her days off and the student's profile: at every reload, so each minute.

### An old answer after a newer one
Each load takes a number. An answer is kept only if:
1. its number is higher than the last one kept;
2. **no action was running, or finished, since it left** (else it may show the time before the click);
3. the same account is still signed in, and for her, the same first day is still wanted.

A load counts as a whole: one part fails, nothing is replaced and `stale` is set. Never half new, half old. An action's own answer isn't written into the state; the reload that follows is.

### Two reads that disagree
Nothing makes two reads show the same instant: PR #60 kept two answers, and leaves this to the store (REV-60 S2, ARCH 8.4). For the student:

| What arrives | Do |
|---|---|
| a time with a `booking_id` that isn't in the bookings | reload once at once; meanwhile that time is unavailable |
| a free time inside their own appointment (50 minutes granted in between) | the same |
| a booking still `pending` on a day that reads `closed` | the same. Shown as is, the card has **no cancel button** (`MyBookingCard.jsx:202-228`) |
| an active booking on a day off (the school has just closed it, which cancels it) | the same |
| an active booking the settings call past the hour, on a day the server still holds open, or an hour that isn't the last load's | the same: she has just moved it |
| the hour passes during the reload | once more, twice at most |
| an active booking with no time in the list | show it with its own date and times |

Still disagreeing after that reload: keep the booking's version, and wait for the next one. Hers: CS 1.

### Conversions the student store must make
- `kind: 'open'` on every slot received. A `same_week` day sends no time, only `free_tomorrow` (REV-60 B1): `studentDayNote` must read it for « Réservable demain », since it counts the day's slots today and there are none any more.
- `slotId` of a booking = the first slot carrying its id. `studentId` = the profile's id.
- A day with the reason `closed` goes into `closedDays` (ARCH 8.4), which needs a closing **moment** the server doesn't send (gap 5).
- `cutoff_time` cut to `"13:35"`.
- Timetable: `true` / `false` / `null` ↔ `busy` / `free` / `unsure`; a missing period becomes `unsure`, lunch is always `free` (REV-60 S6); ignored outside its `school_year`.
- **No Q1/Q2 reference yet:** `slotFits` with no `anchor` crashes (`timetable.js:77-78`). `slotFitsStudent` must answer `undefined` until there is one.

### The server's clock
- Offset = the server's instant − the phone's, measured at each load, halfway between question and answer. Every `now` in the screens = phone + offset, **then** converted to Beirut time, so it stays right while the clocks change. A phone with an out-of-date time zone gets its zone error added to the offset, also measured at each load.
- `now` comes with its offset (`2027-01-11T10:00:00.000+02:00`), so the hour that happens twice a year is clear too: read it with `new Date(now)` (REV-60 S3, settled).
- `now` moves by itself, every 15 s: today `App.jsx` reads it only when something else redraws the page, so a page left open would keep « Disponible » past the cutoff.
- For her: the phone's clock until `counselor_days` exists (gap 1).

### Shared files this needs (`[0]`)
`isSchoolDay` and `dayOffLabel` read the calendar built into the app (`dates.js:63-89`), so « Grève » would never show. They take `state.daysOff` when there is one: `rules.js:229`, `selectors.js:43, 49`, `WeekView.jsx:144`, `StudentView.jsx:98`, `CounselorView.jsx:171`. The other changes to `selectors.js`, `rules.js` and `messages.js`: CS 0-C, plus `upcomingBookingFor`, which must use the booking's own time and stop at its end, not at midnight (ARCH 8.4).

## 3. Demo data, and no accident at build time

`VITE_DATA` is `demo` or `live`. Vite writes such values into the site when it is built ([Vite docs](https://vite.dev/guide/env-and-mode)), so the choice can't change afterwards, and the unused store is left out of the file.

A small function in `vite.config.js`, with tests, **stops the build** when:

| Case | Why |
|---|---|
| `VITE_DATA` is missing or anything else, in `npm run build` | no silent default (`npm run dev`: demo) |
| `demo` on Netlify (`NETLIFY` is always `true` there, [docs](https://docs.netlify.com/build/configure-builds/environment-variables/)) | the real site can never show fake data |
| `live` without an `https://` address, or with a key that doesn't start with `sb_publishable_` | wrong or empty key |
| **any** `VITE_` value containing `sb_secret_`, `eyJ` at its start or after a prefix (`Bearer eyJ…`), or a whole old-style key anywhere | secret key, or an old-style key that can't be told apart by eye ([Supabase, API keys](https://supabase.com/docs/guides/getting-started/api-keys)) |

After a `live` build, CI searches `dist/` for a fake name from `mockData.js`, and for `sb_secret_` followed by a key (the library itself contains the bare prefix). Either one: red.

- **Built differently in PR #73, nothing to do by hand:** Vercel gets `VITE_DATA=demo` from `vercel.json`, and GitHub's check run, which publishes nothing, counts as the demo. On a computer, `npm run build` needs the line in `.env.local`. `live` builds are refused on Netlify until the app is ready (`scripts/data-mode.mjs`).
- Production's address differs from `cio-dev`'s. [PROPOSAL] On Netlify, also refuse the `cio-dev` address: its reference is already public.
- The demo's controls (role switch, clock, level, « Démo » badge) exist only in demo builds. The page's description says « démo, données fictives » (`index.html:7`): it must follow `VITE_DATA` too.

## 4. Sign-in, sign-out, loading, errors

### The flow
1. **« Se connecter avec mon compte CPF »** → `signInWithOAuth({ provider: 'google', options: { redirectTo: location.origin + '/', queryParams: { prompt: 'select_account' } } })`. Disabled once tapped.
2. Google → Supabase → back to the app with `?code=…`.
3. The library swaps the code for a session. The code works **once, for 5 minutes, in the same browser** ([PKCE flow](https://supabase.com/docs/guides/auth/sessions/pkce-flow)).
4. `my_role()` → the student or the counselor side. Nothing of either side is drawn before the answer.
5. A student with no class for this year → the class picker (gap 4).

**Client options:** `flowType: 'pkce'` (**the library's default is `implicit`**, which puts the keys themselves in the address), `detectSessionInUrl: true`, `persistSession: true`, `autoRefreshToken: true`, and the two adapters below.

**Always ask which account** (`select_account`): otherwise, on a shared phone, « Se connecter » can reopen the previous person's account without asking.

### Redirect address
Supabase compares it with the project's list, and goes to the « Site URL » if it doesn't match ([redirect URLs](https://supabase.com/docs/guides/auth/redirect-urls)). Production: one exact address, no `*`. `cio-dev`: localhost and the Vercel previews, with a pattern. We always send the same form, with the final `/`; the runbook must list that form. Don't switch on `appendPkceFlowIdToRedirects`: it adds a parameter, and exact addresses may stop matching (said in the library's source).

### What is left in the address bar
Read in the [library's source, 2.121.0](https://cdn.jsdelivr.net/npm/@supabase/auth-js@2.121.0/src/GoTrueClient.ts):

| Return | The library | We do |
|---|---|---|
| success | removes `code` | nothing |
| the exchange fails (too old, used twice) | leaves `code` | clean, « Merci de réessayer » |
| a code from another browser | ignores it, no error, leaves it | the same |
| a refusal | leaves `error`, `error_code`, `error_description`, after `?` **and** after `#` | keep the code, clean |

So: read the address **before** creating the client, wait for `initialize()`, then `history.replaceState` to `/`. Otherwise a reload shows the old error again.

### A refusal coming back
The hook's code (`google_only`, `not_school_account`, `testers_only`) should arrive as `error_description` (read in the [sign-in server's source, v2.199.0](https://github.com/supabase/auth/blob/v2.199.0/internal/api/external.go); not in the docs, so to try for real). **Compare it with our list and never display it as is:** anyone can write a link with their own text in it.

| What arrives | Sentence [PROPOSAL] |
|---|---|
| `not_school_account`, `google_only` | Ce compte n’est pas un compte CPF. Merci de vous connecter avec l’adresse donnée par l’établissement. |
| `testers_only` | L’application est en cours de test : elle n’est pas encore ouverte à ce compte. |
| `error=access_denied`, nothing known | La connexion a été annulée. |
| anything else (`account_conflict` included: Supabase hides it, ARCH:91) | La connexion n’a pas abouti. Merci de réessayer. Si le problème continue, passez au bureau du CIO. |

With « Interne » on, Google stops outside accounts on **its own page** (`org_internal`) and they don't come back to us. Our sentence is the second lock.

### Built-in browsers
Google refuses them (`disallowed_useragent`, [Google](https://developers.google.com/identity/protocols/oauth2/web-server)), on its own page. `src/lib/inAppBrowser.js` guesses from the browser's name (Android's `; wv)`, Instagram's and Facebook's marks, an iPhone with no `Safari/`), with tests. It is a guess: when in doubt, show the button, with a link to the help below it. The code only works in the browser that started, so the help must make them open the page in Safari or Chrome **before** signing in. The screen itself is `[A]` step 4; `[0]` provides the detection.

### What the browser keeps
- supabase-js writes the session in `localStorage`: a one-hour key, a renewal key, and the account's name and address. The one-hour key contains the name and address too ([its fields](https://supabase.com/docs/guides/auth/jwt-fields)). After a Google sign-in, **Google's own key is written as well**. ARCH:96 says the app must not keep it.
- **`storage` adapter:** before writing, remove `provider_token` and `provider_refresh_token`, and keep only `id` in `user`. Test: after a sign-in and after a renewal, `localStorage` holds neither. The name inside the one-hour key can't be removed.
- Anything able to run a script on our page could read it. So: no outside script, no `dangerouslySetInnerHTML`, and [PROPOSAL] a strict list of allowed sources (« Content-Security-Policy ») with the Netlify site in M5.
- Nothing else is stored: no booking, no timetable. The light/dark choice stays (not personal).

### Signing out
- `signOut({ scope: 'local' })`. **The default is `global`**, which signs out every device ([docs](https://supabase.com/docs/guides/auth/signout)). `local` also works with no network: this device is cleared first, but then the server isn't told.
- Then: forget the state, stop the refresh, refuse late answers, close every window, sign-in screen. Other tabs follow (`SIGNED_OUT`).
- The one-hour key stays valid until it ends, even after signing out (same page). Harmless once erased from the phone.
- **Shared phone or school computer:** Google itself stays signed in; we can't sign out of it. [PROPOSAL] after signing out: « Sur un appareil partagé, pensez aussi à vous déconnecter de votre compte Google. »
- A different account signs in: start from an empty state, always.
- The session ends during an action: sign-in screen, « Votre session a expiré. Merci de vous reconnecter. » After signing in, the reload shows what was really saved. The action isn't sent again.

### 30 days without opening the app (decided 2026-12-22)
- Supabase's own limit is for **paid plans only** ([sessions](https://supabase.com/docs/guides/auth/sessions)), and the pilot runs on the free one. So: our own check, and nobody has the task (gap 2).
- « When was the key last renewed » can't be used: opening the app on day 31 renews it before our check.
- **[PROPOSAL], a small migration.** A private table: session id, last day used. A function `open_app()`, called at opening and when the tab comes back, replaces `my_role()` in the app. Under 30 days: note today, answer the role. Over: delete the session and **answer** `session_expired` (raising an error would undo the deletion). The checks shared by all functions also refuse a session unused for 30 days, or a hand-made request would get around it.
- **On an iPhone it will often be shorter.** Safari erases a site's `localStorage` after 7 days of use without touching that site; only a home-screen app escapes ([WebKit](https://webkit.org/tracking-prevention/)). A student who comes once a month signs in each time. Nothing to fix cheaply; Nadim should know that « 30 days » is a maximum.

### Many students on the school's Wi-Fi
Supabase allows **150 sign-ins and renewals per 5 minutes per internet address, 30 at once** ([limits](https://supabase.com/docs/guides/auth/rate-limits)). The school probably has one address for everyone. And from the library's source, a « too many requests » (429) on a renewal, once the one-hour key has ended, **signs the student out**, who then signs in again and makes it worse.
- `global.fetch` adapter: turn a 429 on `/auth/v1/token` into a network failure, which the library waits out and tries again. With a test.
- Raise the limit in the dashboard ([how](https://supabase.com/docs/guides/auth/rate-limits/change)): a line for the runbook. M5's « whole class at once » test must come from one address.

### Screens (look approved by Nadim, 2026-12-26: `docs/mockups/connexion.html`)
**Signed out:** one large white panel over the photo of the school, on phone and laptop, with the four-colour band, the app's logo and no header. Same colours and font as the app. **Signed in** (the class picker included): the app's usual header and card, without the demo badge.

The photo in the mockup is the 870 × 653 copy from the CPF's website: ask the school for the original, sharper on a laptop. It is served from our own site, compressed, and the panel stays readable while it loads or if it fails.

| Screen | When |
|---|---|
| Sign-in | no session. Logo, one sentence, one button, help link |
| Loading | a session exists, first load. As in the mockup; appears after 300 ms so it doesn't flash |
| Error, nothing loaded | « Impossible de charger vos informations. » + « Réessayer » |
| Reload failed | the page stays, with a discreet line: « Ces informations ne sont peut-être plus à jour. ». No toast every 60 s |
| Signed out during use | sign-in screen with its sentence |
| « Se déconnecter » | hers in Réglages; the student's in the header [PROPOSAL] |

### Built differently (step 4, 2026-12-31)
- **Texts:** the mockup's, approved by Nadim, replace the sentences proposed above. A sign-in cancelled at Google also reads « La connexion n’a pas abouti ».
- **« Se déconnecter »** is in the header on both sides, as in the mockup. The error screens and a long loading have it too, for a shared phone.
- **Where Google's key is removed:** from the server's answer, not only before writing, or the library would still send it to the other tabs.
- **`expires_at`** is worked out again on the phone's clock: a phone one hour fast would otherwise renew its key at every request.
- **The hook's refusal** comes back as `error_description`, after `?` and after `#`, as the source said (tried with the real sign-in server).
- **A return that no sign-in here started** (a written link, a code from another browser, storage blocked): the address is cleaned at once and, if nobody is signed in, the screen says « La connexion n’a pas abouti ».
- **The address is cleaned as soon as the client exists,** before `initialize()` ends: the client has already read the code, and « Réessayer » during a slow exchange would send it a second time.
- **Several tabs:** the storage adapter does more than described above, see `docs/architecture.md` 4.1, « Two tabs of one shared computer ».
- **Signing out** doesn't call the library's `signOut()`: it waits for a renewal still running, then signs out whoever has signed in since. The app erases the storage itself and tells the server with the key it had.
- **Not solved here, for pull request 5:** signing out with an ended key (offline for more than an hour) doesn't end the session on the server, which refuses that key. The renewal key is erased from the phone, but only the 30-day limit will end that session.
- **[PROPOSAL] The « Content-Security-Policy »** (above) before real students sign in, not only at M5's end: the keys are in the browser's storage.
- **For `[A]` and `[B]` step 1:** notifications are cleared at each change of visit. One raised afterwards, by a late answer, must not name anyone.
- **Left out until they have somewhere to go:** the link « La page de Google ne s’ouvre pas ? » and the built-in browser screen (`[A]` step 4; the detection is in `src/lib/inAppBrowser.js`), the class picker (`[A]` step 1), « C’est demandé après 30 jours… » (pull request 5), the maintenance screen (M5).

### The package
`@supabase/supabase-js` 2.121.0 is approved (Nadim, 2026-12-26).
- **Why:** renewing keys, several tabs and the PKCE exchange are easy to get wrong by hand.
- **Version:** 2.121.0, the latest on npm on 2026-12-25, MIT licence, Node 22 or later (we use 24). Pin it **without `^`**: several points above come from reading this version.
- **Size:** its ready-made file is 223 KB, **57 KB once compressed** (measured). Measure our own build before and after in the pull request.

## 5. Testing while nobody can sign in

1. **Names:** a unit test reads every `create function public.` in `supabase/migrations/` and compares names and parameters with the list in `api.js`. A typo turns red without a database.
2. **Codes:** the same for every `raise exception` an app function can reach: each has a sentence. Codes for the runbook only are listed as such.
3. **Conversions, races, clock, errors:** plain functions, fake client, answers copied from `42_counselor` and `45_student_reads`. Races: answers released in a chosen order.
4. **Real calls, in CI [PROPOSAL]:** start the local stack with its API (today CI starts only the database), create « Élève Test 1 » as `50_sign_in.test.sql` does, sign a key with the local stack's own secret, and make each call once through the real library. This is what proves the error shapes of section 1. To check: how the CLI (3.7.0) signs local keys.
5. **Return from Google:** open the app with `?error_description=…`, an old `code`, an unknown text; check the sentence and the cleaned address.
6. **Screens:** a development-only switch shows each state with demo data, compared at 375, 390 and 1280 px, light and dark.
7. **Waits for the Google key, never ticked before:** the whole flow on `cio-dev`, the hook's refusal, two accounts on one phone, iPhone and Android, the built-in browsers (`docs/runbook.md`, « Sign-in », step 4).

## 6. Pull requests, in order

| | Title | Needs | Codex |
|---|---|---|---|
| 1 | `[0]` Demo or live: a build that can't get it wrong | nothing: step 2 is merged (PR #69) | no |
| 2 | `[0]` `api.js`, sentences, tests 1 to 3 | the version OK | no |
| 3 | `[0]` Two stores, the clock, days off from the server | 2. Rewrites ARCH 13.3 | no, unless a rule in `rules.js` changes its result: then #4 |
| 4 | `[0]` Sign-in, sign-out, loading, errors | 3, look approved | **yes, #3** |
| 5 | `[0]` Database: 30 days, `counselor_days` | the single database place | **yes, #3 and #4** |

- 1 to 3 are built (PR #73). 5 can go before 4 if `[C]` leaves the place free. **It must be merged before any real booking can be read.**
- **Why #3 on 4:** `sections.md:34` asks for it only « if it changes who can get in », and strictly it doesn't. But `CLAUDE.md:33` lists sign-in without a condition, and the risky parts are here (keys kept in the browser, signing out, text from the address bar). One review of 4 and 5 together is enough if they are ready at the same time.
- Each one: `code-reviewer`; `security-privacy-auditor` on 2 to 5; `qa-tester` on 3 and 4.
- `[A]` and `[B]` can start after 3, with demo data; they need 4 to be tried for real.

## 7. Missing or contradictory

**Must be built, and nobody has the task**
1. **Her clock and the closed days.** No function gives them (`20261220000000_main_tables.sql:602`; ARCH:792). Same as CS 7, gaps 1 and 2 → pull request 5.
2. **The 30 days.** Decided, « built before any real booking can be read » (`docs/STATUS.md`, « Not to forget »; ARCH:98), but in no step of `docs/sections.md:30-34`. It needs a migration, so it takes the single database place.
3. **A 429 signs students out**, and one school address shares 150 renewals per 5 minutes (`supabase/config.jsonc`, `rate_limit`; nothing in the runbook).
4. **The class picker has no step and no look.** Decided for the pilot (`docs/v1-scope.md:20`), built on the server (`20261222000000_sign_in.sql:681, 713`), absent from `docs/sections.md:30-37`. Without it **no student can book** (`class_unknown`). [PROPOSAL] `[A]` step 1.

**Missing in the answers**
5. **A closed day comes without its moment.** `closedDays` needs `closedAt` and `listAt` (`rules.js:117-131`); `list_bookable_slots` sends only `closed` (SQL-60, `days`). The screens show that moment (`MyBookingCard.jsx:160`). [PROPOSAL] use the usual deadline if it is past, else the server's `now`: enough for the rules, and no sentence should quote it on a closed day.
6. **Is my class still this year's?** The server compares `class_year` with its own current year and only says so when booking (`20261221000000_book_slot.sql:384-387`). The app must work it out from `schoolCalendar.js`, with a test, or the student learns it after filling in the form.
7. **Q1/Q2:** nowhere on the server, and `slotFits` crashes without it (section 2).

**Contradictions**
8. **PKCE or not:** ARCH:79 says PKCE; the library's default is the other flow. One forgotten word puts the keys in the address bar.
9. **« Rule 2 » against `same_week` times: settled in PR #60.** The server sends only `free_tomorrow`, no time (REV-60 B1).
10. **One store or two:** ARCH:782 still says `useLiveStore.js`; `docs/sections.md:33` says one per side. ARCH:789 also gives her window an end the server doesn't have. Pull request 3 rewrites both.
11. **`app_status()`** (ARCH:766) doesn't exist. Until M5, maintenance shows only when a student books.
12. **One sentence per code** (ARCH:420): four codes need two.
13. **When Codex reviews sign-in:** `CLAUDE.md:33` (always) against `docs/sections.md:34` (sometimes).
14. **The package's approval:** ARCH:912 says approved, version to show; treat it as that, not as a new question.
15. **« Signed out after 30 days »** isn't what an iPhone does (7 days, section 4).
16. **`docs/runbook.md`, « Sign-in », step 3.1** doesn't say which exact form of the address to enter, nor that `config.jsonc` (localhost only, `:199-203`) doesn't reach hosted projects at this point.

**Not checked**
- Nothing here was run: library and server behaviour was **read** in their source and docs. `cio-dev` may run another version of the sign-in server than v2.199.0.
- How a hook's refusal really comes back in the address; whether the pilot's plan lets us raise the limit; whether our functions may delete a row of `auth.sessions`; how reliable the built-in browser detection is; whether the school really has one internet address.

## 8. Questions for Nadim
1. ~~`@supabase/supabase-js` 2.121.0, 57 KB: OK to install?~~ **Yes** (2026-12-26).
2. The 30 days: our own check in the database (recommended, free), or wait for Supabase Pro? And is it fine that iPhones may ask after 7 days?
3. The class picker: in `[A]` step 1? Its look?
4. ~~The looks: sign-in, loading, errors, and where « Se déconnecter » goes.~~ **Approved as in the mockup** (2026-12-26).
5. The French sentences of sections 1 and 4.
6. Codex on the sign-in screens: yes (recommended)?
7. To IT: do all the students leave the school through one internet address?
