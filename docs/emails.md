# The app's e-mails, in French

_Last updated: 2026-12-25. **Every text below is a [PROPOSAL]** until Nadim approves it (`docs/sections.md`, `[C]` step 3). When and why each one leaves: `docs/architecture.md` 9 and 10. Once approved, the texts go into `src/lib/messages.js`, which stays the only place the app reads them from._

## All of them on one screen

| # | E-mail | To | Leaves | Subject | Pilot |
|---|---|---|---|---|---|
| 1 | Request sent | student | at once (approval mode on) | Votre demande de rendez-vous est envoyée | yes |
| 2 | Appointment confirmed | student | at once (approval mode off), or at the cutoff for a request nobody answered | Votre rendez-vous d’orientation est confirmé | yes |
| 3 | Request accepted by her | student | at once | Votre rendez-vous d’orientation est confirmé | yes |
| 4 | Request refused | student | at once | Votre demande de rendez-vous d’orientation | yes |
| 5 | Now 50 minutes | student | at once (appointment already confirmed) | Votre rendez-vous passe à 50 minutes | yes |
| 6 | Stays at 25 minutes | student | at once (appointment already confirmed) | Votre rendez-vous reste à 25 minutes | no (Nadim, 2026-12-26) |
| 7 | Cancelled: one appointment, her whole day, or the school closed | student | at once | Votre rendez-vous d’orientation est annulé | yes |
| 8 | Reminder | student | 7:00 on the day | Rappel : rendez-vous aujourd’hui à {heure} | if ready |
| 9 | « Liste définitive » | counselor | 2 days before, cutoff + 5 min (13:40) | Liste définitive : {date} | yes |
| 10 | Requests waiting | counselor | once a day at most (question 3) | {n} demandes de rendez-vous en attente | yes |
| 11 | Late cancellation | counselor | at once | Annulation tardive : {date} à {heure} | yes |
| 12 | School closed | counselor | at once | Fermeture du CPF : {date} | yes |

"At once" means at the next run of the timed job, about a minute later.

**Not here:** « déplacé » (moving an appointment comes after the pilot).

**Nothing is sent when:**
- a student cancels their own appointment: the screen tells them. She is told only if it is late (e-mail 11);
- a meeting she gave in person is added or cancelled, or comes up that day: the app has no address for that student;
- a longer time can no longer be given, or is still waiting at the cutoff, on an appointment already confirmed: e-mail 2 has already said it stays at 25 minutes;
- a holiday or closure cancels nothing, even if her list for that day has already gone (Nadim, 2026-12-08);
- she herself declines only the longer time, on an appointment already confirmed (question 4);
- a closure is called off: appointments don't come back. Whoever runs that line tells her.

## Rules for the builder
- **Plain text, no image, no tracking.** The only link is the site's address, the same for everyone. If HTML is added later, follow `docs/brand.md` and escape the name and the student's own words.
- **The worker reads the booking again just before sending** and picks the variant from what is true then. If the e-mail no longer applies, it is dropped. Example: a request answered within the minute gets only the answer, not « envoyée » as well.
- **A line whose placeholder is empty disappears,** its label included.
- **Dates and times come from the booking's own copy,** never from the slot, which may be gone.

| Placeholder | What it is | Example |
|---|---|---|
| {élève} | name on the CPF Google account. If the app only has « Compte CPF », write « Bonjour, » alone | Élève Test 1 |
| {classe} | the student's class | Terminale X |
| {date} | `formatLongDate` | lundi 18 janvier |
| {heure}, {fin} | start and end, `formatTime` | 10h05, 10h55 |
| {durée} | end minus start, in minutes. 25 by default; her setting also allows 15, 20, 30 and 45 | 25 |
| {sujet} | `bookingTopic` | Parcoursup, or « Année de césure (autre) » |
| {limite} | when the day closes, computed from her « Heure limite »: 2 calendar days before | samedi 16 janvier à 13h35 |
| {motif} | the late-cancellation reason, from the fixed list | Contrôle ou examen |
| {fermeture} | name of the closure or holiday, from `private.days_off` | Intempéries |
| {n} | a count; the words around it agree (« 1 demande », « 2 demandes ») | 3 |
| {site} | the site's address, a setting (planned: `https://rdv-beyrouth.cpf.edu.lb`) | |

---

# To the student

## 1. Request sent
**Leaves** when a student books with approval mode on. **Doesn't leave** if the request was answered or cancelled in the meantime.

**Subject:** Votre demande de rendez-vous est envoyée

```
Bonjour {élève},

Votre demande de rendez-vous avec la conseillère d’orientation est envoyée : {date} à {heure}, {durée} minutes.
Sujet : {sujet}

Vous recevrez la réponse par e-mail. Sans réponse d’ici au {limite}, votre demande sera acceptée automatiquement.

Un empêchement ? Vous pouvez annuler sans motif jusqu’à cette date : {site}

Bien cordialement,
La conseillère d’orientation

Message automatique : merci de ne pas y répondre.
```

**Variant, 50 minutes asked.** Add after « Sujet »:
```
Vous avez demandé 50 minutes : la conseillère d’orientation décide. Sinon, le rendez-vous durera 25 minutes.
```

**Variant, 50 minutes asked and no longer possible** (`long_status = 'dropped'`: another student took the next time before this e-mail left; approved by Nadim, 2026-12-30). Add after « Sujet »:
```
La durée de 50 minutes n’est plus possible : si votre demande est acceptée, le rendez-vous durera 25 minutes.
```

## 2. Appointment confirmed
**Leaves** when a student books with approval mode off, and at the cutoff for each request still waiting (the normal confirmation, decided 2026-12-18). **Doesn't leave** for a day already gone by, or if the appointment is cancelled at the same moment (only e-mail 7 leaves).

**Subject:** Votre rendez-vous d’orientation est confirmé

```
Bonjour {élève},

Votre rendez-vous avec la conseillère d’orientation est confirmé : {date} à {heure}, {durée} minutes, au bureau du CIO.
Sujet : {sujet}

Un empêchement ? Vous pouvez annuler sans motif jusqu’au {limite}, puis avec un motif jusqu’au début du rendez-vous : {site}

Bien cordialement,
La conseillère d’orientation

Message automatique : merci de ne pas y répondre.
```

**Variant, the day is already closed** (always the case when the cutoff accepted the request). The deadline has passed, so the « empêchement » line becomes:
```
Un empêchement ? Vous pouvez annuler jusqu’au début du rendez-vous, en indiquant un motif : {site}
```

**Variant, 50 minutes asked and still waiting** (approval mode off). Add after « Sujet »:
```
Votre demande de 50 minutes est transmise à la conseillère d’orientation. Sans nouvel e-mail, votre rendez-vous dure 25 minutes.
```

**Variant, 50 minutes asked and not given** (`long_status = 'dropped'`). Add after « Sujet »:
```
La durée de 50 minutes n’a pas pu être accordée : votre rendez-vous dure 25 minutes.
```
This sentence is true whether she said no, the next time was taken, or the cutoff passed.

## 3. Request accepted by her
**Leaves** when she accepts a waiting request, at 25 or 50 minutes. {durée} gives the length she chose.

**Subject:** Votre rendez-vous d’orientation est confirmé

```
Bonjour {élève},

Votre demande est acceptée. Rendez-vous avec la conseillère d’orientation : {date} à {heure}, {durée} minutes, au bureau du CIO.
Sujet : {sujet}

Un empêchement ? Vous pouvez annuler sans motif jusqu’au {limite}, puis avec un motif jusqu’au début du rendez-vous : {site}

Bien cordialement,
La conseillère d’orientation

Message automatique : merci de ne pas y répondre.
```

**Variants:** « day already closed » and « 50 minutes asked and not given », with the same lines as e-mail 2.

## 4. Request refused
**Leaves** when she refuses a waiting request. After the cutoff she can only cancel, so the student gets e-mail 7.

**Subject:** Votre demande de rendez-vous d’orientation

```
Bonjour {élève},

Votre demande de rendez-vous du {date} à {heure} ({durée} minutes) n’a malheureusement pas pu être acceptée.
Sujet : {sujet}

Vous pouvez choisir un autre créneau disponible sur le site, ou passer au bureau du CIO : {site}

Merci de votre compréhension.

Bien cordialement,
La conseillère d’orientation

Message automatique : merci de ne pas y répondre.
```

No variant for 50 minutes: the whole request is refused.

## 5. Now 50 minutes
**Leaves** when she grants 50 minutes on an appointment **already confirmed** at 25. For a request still waiting, e-mail 3 says it.

**Subject:** Votre rendez-vous passe à 50 minutes

```
Bonjour {élève},

Votre rendez-vous du {date} passe à 50 minutes : de {heure} à {fin}, au bureau du CIO.
Sujet : {sujet}

Un empêchement ? Vous pouvez annuler sans motif jusqu’au {limite}, puis avec un motif jusqu’au début du rendez-vous : {site}

Bien cordialement,
La conseillère d’orientation

Message automatique : merci de ne pas y répondre.
```

**Variant:** « day already closed », with the same line as e-mail 2.

## 6. Stays at 25 minutes
**Leaves** when she herself declines the longer time on an appointment already confirmed. **Doesn't leave** when the next time was taken or the cutoff passed. **Not sent** (Nadim, 2026-12-26).

**Subject:** Votre rendez-vous reste à 25 minutes

```
Bonjour {élève},

Votre rendez-vous du {date} à {heure} est maintenu, pour 25 minutes. La durée de 50 minutes n’a pas pu être accordée.
Sujet : {sujet}

Vous n’avez rien à faire. Votre rendez-vous sur le site : {site}

Bien cordialement,
La conseillère d’orientation

Message automatique : merci de ne pas y répondre.
```

## 7. Cancelled
**Leaves** to each student whose appointment or waiting request is cancelled by her or by a closure. The text also suits a request, because the database doesn't keep whether a cancelled booking was still waiting. **Doesn't leave** for a session already started (it is never cancelled) or a meeting given in person, nor if the student has booked the same time again before it left: the new e-mail replaces it (Nadim, 2026-12-30). The same goes for a refusal (e-mail 4).

**Subject:** Votre rendez-vous d’orientation est annulé

**7a. One appointment**
```
Bonjour {élève},

Votre rendez-vous du {date} à {heure} ({durée} minutes) avec la conseillère d’orientation est annulé. Nous en sommes désolés.
Sujet : {sujet}

Vous pouvez choisir un autre créneau disponible sur le site, ou passer au bureau du CIO : {site}

Merci de votre compréhension.

Bien cordialement,
La conseillère d’orientation

Message automatique : merci de ne pas y répondre.
```

**7b. Her whole day.** She may be away, so the text doesn't send the student to the office:
```
Bonjour {élève},

Votre rendez-vous du {date} à {heure} ({durée} minutes) avec la conseillère d’orientation est annulé. Nous en sommes désolés.
Sujet : {sujet}

Vous pouvez choisir un autre créneau disponible sur le site : {site}

Merci de votre compréhension.

Bien cordialement,
La conseillère d’orientation

Message automatique : merci de ne pas y répondre.
```
The booking says only « cancelled by her », so the outbox row must say it was the whole day.

**7c. The school is closed, or the day became a holiday** (`cancelled_by = 'school'`)
```
Bonjour {élève},

Le CPF est fermé le {date} ({fermeture}). Votre rendez-vous de {heure} ({durée} minutes) avec la conseillère d’orientation est donc annulé.
Sujet : {sujet}

Vous pouvez choisir un autre créneau disponible sur le site : {site}

Merci de votre compréhension.

Bien cordialement,
La conseillère d’orientation

Message automatique : merci de ne pas y répondre.
```
When {fermeture} is « Fermeture exceptionnelle » (no reason given), drop the brackets.

## 8. Reminder
**Leaves** from 7:00 on the day, once, for a confirmed online appointment that hasn't started. **Doesn't leave** if it was cancelled before.

**Subject:** Rappel : rendez-vous aujourd’hui à {heure}

```
Bonjour {élève},

Vous avez rendez-vous aujourd’hui, {date}, à {heure} avec la conseillère d’orientation, au bureau du CIO. Durée : {durée} minutes.
Sujet : {sujet}

Un empêchement ? Merci d’annuler avant {heure}, en indiquant un motif : {site}

Bien cordialement,
La conseillère d’orientation

Message automatique : merci de ne pas y répondre.
```

---

# To the counselor

All go to one address, `counselor_notify_email`. No signature: she knows where they come from.

## 9. « Liste définitive »
**Leaves** 5 minutes after a day closes, once, weekends and holidays included, even when the day is empty. **Doesn't leave** for a day closed by the school before its cutoff (e-mail 12 tells her if something was cancelled), nor for a day already gone by.

**Order:** by time, one line per appointment, whatever its length. In-person and automatic ones stay in their place, marked in words. Then late cancellations, then what a closure cancelled. An empty section isn't shown. Appointments she cancelled herself, and refused requests, aren't listed.

**Subject:** Liste définitive : {date}

**9a. A day with appointments** (example)
```
Bonjour,

4 rendez-vous le lundi 18 janvier :

• 8h40 · 25 min · Élève Test 1 · Terminale X · Parcoursup
• 10h05 · 50 min · Élève Test 2 · Terminale Y · UCAS
• 11h00 · 25 min · Élève Test 3 · en personne · Métiers
• 13h35 · 25 min · Élève Test 4 · Première X · SAT · accepté automatiquement

Annulations tardives (1) :
• 9h35 · Élève Test 5 · Terminale X · Malade

Les réservations pour ce jour sont closes. Vous pouvez encore annuler un rendez-vous sur le site ; l’élève qui a réservé en ligne reçoit un e-mail.
{site}
```

| Part of a line | Rule |
|---|---|
| Appointment | • {heure} · {durée} min · {élève} · {classe} · {sujet} |
| Given in person | the name she typed, then « en personne », then the topic if any. No class. Without a name: « Rendez-vous en personne » |
| Accepted at the cutoff | « accepté automatiquement » at the end |
| Late cancellation | • {heure} · {élève} · {classe} · {motif}. No topic: she no longer needs it |
| Cancelled by a closure | • {heure} · {élève} · {classe}. In person: the typed name and « en personne » |

**9b. A day with no appointment**
```
Bonjour,

Aucun rendez-vous le {date}. Les réservations pour ce jour sont closes : vous n’avez rien à faire.
```
If there were late cancellations, that section follows.

**9c. The school closed the day just after its cutoff** (example)
```
Bonjour,

Le CPF est fermé le lundi 18 janvier (Intempéries) : aucun rendez-vous ce jour-là.

Annulés par la fermeture (2) :
• 8h40 · Élève Test 1 · Terminale X
• 11h00 · Élève Test 3 · en personne

Les élèves qui ont réservé en ligne reçoivent un e-mail.
```

**9d. Several days in one list.** Not used today: one list per day is decided (2026-12-02), and after an outage each day still gets its own e-mail. `summaryMessage` can group days, so if that is ever wanted: subject « Liste définitive : {n} jours », then each day under its own title:
```
Bonjour,

Lundi 18 janvier : 1 rendez-vous
• 8h40 · 25 min · Élève Test 1 · Terminale X · Parcoursup

Mardi 19 janvier : aucun rendez-vous

Les réservations pour ces jours sont closes.
```

## 10. Requests waiting
**Leaves** once a day at most, only if something waits for her answer when it is sent. No names: she reads them in the app, next to the buttons. **Order:** the day that closes first comes first.

**Subject:** {n} demandes de rendez-vous en attente

```
Bonjour,

3 demandes attendent votre réponse :

• mercredi 20 janvier : 2 demandes, dont 1 de 50 minutes. Réponse possible jusqu’au lundi 18 janvier à 13h35.
• jeudi 21 janvier : 1 demande. Réponse possible jusqu’au mardi 19 janvier à 13h35.

Sans réponse, chaque rendez-vous est confirmé automatiquement à sa durée normale. Rien n’est donc obligatoire.

Pour répondre : {site}
```

**Variant, one request.** Subject « 1 demande de rendez-vous en attente »; first line « 1 demande attend votre réponse : ».

A longer time asked on an appointment already confirmed counts as one « demande de 50 minutes ». The « Sans réponse » sentence is true for it too: it stays confirmed at 25 minutes.

## 11. Late cancellation
**Leaves** when a student cancels after the cutoff. **Doesn't leave** for a cancellation before it: the time simply reopens.

**Subject:** Annulation tardive : {date} à {heure}

```
Bonjour,

{élève} ({classe}) a annulé son rendez-vous du {date} à {heure}.
Motif : {motif}

Ce temps est libre pour vous : il n’est pas proposé à un autre élève.
```
{motif} is « Malade », « Contrôle ou examen », « Conflit avec un cours » or « Autre ». The last sentence also covers 50 minutes: both times close.

## 12. School closed
**Leaves** after a closure or a new holiday, only if it cancelled something. One e-mail for everything that waits, even for several days or several closures, with the right reason beside each date (Nadim, 2026-12-30).

**Subject:** Fermeture du CPF : {date} (several days: « Fermeture du CPF : {n} jours »)

```
Bonjour,

Le CPF est fermé le {date} ({fermeture}).

{n} rendez-vous pris en ligne sont annulés. Les élèves concernés reçoivent un e-mail.
```

| Situation | Line |
|---|---|
| Meetings given in person cancelled | « {n} rendez-vous donnés en personne sont aussi annulés. L’application n’a pas l’adresse de ces élèves et ne peut pas les prévenir : », then one line each: • {heure} · the typed name, or « Rendez-vous en personne » |
| Only meetings in person cancelled | the same line without « aussi », and no « pris en ligne » line |
| Her list for that day has really left (no `final_list` row for it still `queued`, `claimed` or `failed`), **and was written before the closure**: its text is made when it is sent, so one sent after the closure already shows it. How the sender knows: `docs/jobs-and-emails.md`, step 3 | add « La liste définitive que vous avez reçue pour ce jour n’est plus à jour. » |
| Several days | first line « Le CPF est fermé {n} jours ({fermeture}) : », then one line per day: • {date} : {n} rendez-vous annulés |
| Several closures with different names | first line « Le CPF est fermé {n} jours : », then • {date} ({fermeture}) : {n} rendez-vous annulés |

A new holiday never cancels a meeting in person: the calendar import refuses it, and the day is closed by hand first.

---

# What changes in `src/lib/messages.js`

| E-mail | Function today | Change |
|---|---|---|
| 1, 2 | `confirmationMessage` | new text, length, « day already closed » and 50-minute variants |
| 3, 4, 7a | `acceptedMessage`, `refusedMessage`, `cancelledByCounselorMessage` | new text, topic, length |
| 5, 6, 7b, 7c, 10, 12 | none | to write |
| 8 | `reminderMessage` | length, new subject |
| 9 | `summaryMessage` | length and marks; « Demandes refusées automatiquement » goes; empty and closed days |
| 11 | `lateCancellationNotice` | the name leaves the subject |
| none | `autoDeclinedMessage` | no longer sent (2026-12-18) |

# Questions for Nadim

**Answered on 2026-12-26: the recommended answer to all four.** The texts themselves still wait for his approval.

1. **Can students reply?** The texts say no: « merci de ne pas y répondre ». Otherwise somebody must read that mailbox, which is extra work. **Recommended: keep the line.**
2. **Do we tell students that an unanswered request is accepted automatically** (e-mail 1)? It is true and tells them when they will know. The downside: some may see her answer as a formality. **Recommended: yes.**
3. **When does « demandes en attente » reach her?** **Recommended: 8:00, every day,** and only if something waits. She then has until 13:35 to answer for the day that closes. Weekends count too: Monday's requests are accepted on Saturday at 13:35, and Tuesday's on Sunday. A request made after 8:00 for a day closing at 13:35 is accepted without this e-mail, unless she answers in the app. Same question as Q2 of `docs/jobs-and-emails.md`.
4. **Does e-mail 6 exist?** When she declines the extra time on a confirmed appointment, the student could get this short e-mail, or nothing. **Recommended: nothing.** E-mail 2 has already said « Sans nouvel e-mail, votre rendez-vous dure 25 minutes », and the app shows it. Same question as Q1 of `docs/jobs-and-emails.md`.

# Contradictions found

- **What happens to an unanswered request.** Accepted at the cutoff since 2026-12-18 (`docs/decisions.md:90`). The code still refuses it: `src/lib/messages.js:79` and `:176`, `src/state/selectors.js:85` and `:105`, `src/state/useDemoStore.js:217`. The entry of 2026-12-25 (`docs/decisions.md:14`) still speaks of « a request declined at the cutoff » in her list, a case that disappears with the new rule. This file follows 2026-12-18.
- **Declining only the extra time.** `docs/architecture.md:460` promises one e-mail for each answer; the table at `:619` lists only « passe à 50 minutes ». See question 4.
- **« Texts already written »** (`docs/architecture.md:643`): six are not, see the table above.
- **A student's name in a subject line:** `src/lib/messages.js:139`. Removed here.
- **A deadline already past:** `src/lib/messages.js:46` gives the cancellation deadline in every confirmation, but the one sent at the cutoff leaves when that deadline has just passed. Hence the variant in e-mail 2.
- **One line to her per closure, or per day?** `docs/architecture.md:613` says one line; the mark for it in `supabase/migrations/20261223100000_closure.sql:360` sits inside the loop over the days. Settled by Nadim on 2026-12-30: one e-mail for everything that waits.
- **A closure that cancels nothing, after her list has gone.** `docs/architecture.md:613` sends her a line; `docs/decisions.md:155` sends none. This file follows the decision. Same question as Q3 of `docs/jobs-and-emails.md`.
