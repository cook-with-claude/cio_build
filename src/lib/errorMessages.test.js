import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'
import { test } from 'node:test'
import { KNOWN_CODES, errorSentence, noAnswerSentence, saysNothingChanged } from './errorMessages.js'
import { terminaleOnlyNotice } from './messages.js'
import { topicError } from './topics.js'

const GENERAL = 'Une erreur est survenue. Rien n’a été modifié. Merci de réessayer.'

test('student and common sentences (docs/foundation.md, section 1)', () => {
  const expected = {
    slot_not_available: 'Ce créneau vient d’être réservé ou n’est plus proposé. Merci d’en choisir un autre.',
    day_closed: 'Les réservations pour ce jour sont closes.',
    same_week_closed: 'Pour la semaine en cours, les réservations sont closes pour aujourd’hui. Vous pourrez réserver demain matin.',
    too_far: 'Ce jour n’est pas encore ouvert à la réservation.',
    not_school_day: 'Il n’y a pas cours ce jour-là.',
    one_booking_limit: 'Vous avez déjà un rendez-vous à venir.',
    too_many_bookings: 'Vous avez fait beaucoup de réservations aujourd’hui. Merci de réessayer demain.',
    class_unknown: 'Merci de choisir d’abord votre classe.',
    class_already_set: 'Votre classe est déjà enregistrée. En cas d’erreur, merci de passer au bureau du CIO.',
    class_invalid: 'Cette classe n’est plus dans la liste. Merci de choisir à nouveau.',
    no_school_year: 'La nouvelle année scolaire n’est pas encore ouverte.',
    long_not_available: 'Le créneau suivant n’est plus libre. Vous pouvez réserver la durée normale.',
    topic_invalid: topicError(null),
    other_text_invalid: 'Ce texte contient un caractère non accepté.',
    long_reason_invalid: 'Ce texte contient un caractère non accepté.',
    reason_required: 'L’heure limite vient de passer : merci d’indiquer un motif.',
    session_started: 'Ce rendez-vous a déjà commencé : il ne peut plus être annulé.',
    booking_not_found: 'Ce rendez-vous a changé. Voici la version à jour.',
    booking_moved: 'Ce rendez-vous a changé. Voici la version à jour.',
    maintenance: 'Les réservations sont momentanément suspendues. Vous pouvez passer au bureau du CIO.',
    no_profile: 'Merci de vous connecter avec votre compte CPF.',
    not_school_account: 'Merci de vous connecter avec votre compte CPF.',
    timetable_invalid: GENERAL,
    bad_request: GENERAL,
    request_id_required: GENERAL,
    unknown: GENERAL,
  }
  for (const [code, sentence] of Object.entries(expected)) {
    assert.equal(errorSentence(code, 'book'), sentence, code)
  }
})

test('counselor sentences (docs/counselor-screens.md, section 6)', () => {
  const cases = [
    ['setCell', 'not_signed_in', 'Votre session a expiré. Merci de vous reconnecter.'],
    ['setCell', 'not_counselor', 'Ce compte n’a pas accès à cette page.'],
    ['setCell', 'day_past', 'Ce jour est passé : il ne peut plus être modifié.'],
    ['copyWeek', 'day_past', 'Cette semaine est passée : il n’y a plus rien à y copier.'],
    ['setCell', 'not_school_day', 'Il n’y a pas cours ce jour-là : aucun créneau ne peut y être ouvert.'],
    ['openDay', 'not_school_day', 'Il n’y a pas cours ce jour-là : aucun créneau ne peut y être ouvert.'],
    ['addMeeting', 'not_school_day', 'Il n’y a pas cours ce jour-là : aucun créneau ne peut y être ouvert.'],
    ['answer', 'not_school_day', 'Il n’y a pas cours ce jour-là : cette demande ne peut être que refusée.'],
    ['setCell', 'bad_slot_time', 'Les horaires de cette semaine ont changé. Le planning est à jour, vous pouvez réessayer.'],
    ['setCell', 'cell_has_booking', 'Un rendez-vous est prévu à cette heure. Pour libérer le créneau, annulez d’abord le rendez-vous.'],
    ['addMeeting', 'slot_not_available', 'Ce créneau vient d’être réservé. Vous pouvez choisir une autre heure.'],
    ['answer', 'booking_not_found', 'Ce rendez-vous n’existe plus. Le planning est à jour.'],
    ['cancel', 'booking_not_found', 'Ce rendez-vous n’existe plus. Le planning est à jour.'],
    ['answer', 'already_answered', 'Cette demande a déjà reçu une réponse, ou l’élève l’a annulée. Le planning est à jour.'],
    ['answer', 'request_expired', 'L’heure limite est passée : la demande a été acceptée automatiquement. Vous pouvez encore annuler le rendez-vous.'],
    ['answer', 'long_not_available', 'Les 50 minutes ne sont plus possibles : le créneau suivant n’est plus libre.'],
    ['answer', 'not_requested', 'Les 50 minutes ne sont plus possibles pour ce rendez-vous. Le planning est à jour.'],
    ['cancel', 'session_started', 'Ce rendez-vous a déjà commencé : il ne peut plus être annulé.'],
    ['addMeeting', 'session_started', 'Cette heure est déjà passée. Vous pouvez choisir une heure à venir.'],
    ['addMeeting', 'name_invalid', 'Ce texte contient un caractère non accepté.'],
    ['addMeeting', 'topic_invalid', 'Merci de choisir un sujet de la liste, ou aucun.'],
    ['answer', 'booking_moved', 'Ce rendez-vous a changé de jour. Le planning est à jour.'],
    ['cancel', 'booking_moved', 'Ce rendez-vous a changé de jour. Le planning est à jour.'],
  ]
  for (const [action, code, sentence] of cases) {
    assert.equal(errorSentence(code, action), sentence, `${action}:${code}`)
  }
})

test('terminale_only is the notice of messages.js, dated when `now` is known', () => {
  const now = { date: '2026-09-15', time: '10:00' }
  assert.equal(errorSentence('terminale_only', 'book', { now }), terminaleOnlyNotice(now).body)
  // No `now`, or a device clock past the break: the title, never a wrong date.
  const title = 'Réservé aux élèves de Terminale pour le moment'
  assert.equal(errorSentence('terminale_only', 'book'), title)
  assert.equal(errorSentence('terminale_only', 'book', { now: { date: '2027-03-01', time: '10:00' } }), title)
})

test('not_a_student has no sentence: the app asks my_role() again', () => {
  assert.equal(errorSentence('not_a_student', 'book'), null)
  assert.ok(KNOWN_CODES.has('not_a_student'))
})

test('unknown text is never shown', () => {
  for (const code of ['Secret server text', 'constructor', '__proto__', undefined]) {
    assert.equal(errorSentence(code, 'book'), GENERAL)
  }
})

test('the lost-network sentences; « Rien n’a été modifié » is never said after a lost reply', () => {
  assert.equal(noAnswerSentence('reading'), 'Connexion interrompue. Les informations affichées ne sont peut-être plus à jour.')
  assert.equal(noAnswerSentence('checking'), 'Connexion interrompue. Nous vérifions si votre action a été enregistrée.')
  assert.equal(noAnswerSentence('acting'), 'Pas de connexion. Votre action n’a peut-être pas été enregistrée : merci de vérifier le planning une fois la connexion rétablie.')
  // What an action throws is final: nothing is being checked any more.
  assert.equal(errorSentence('no_answer', 'book'), noAnswerSentence('acting'))
})

test('the codes made in the browser', () => {
  assert.equal(
    errorSentence('changed_meanwhile', 'setCell'),
    'Les informations ont changé entre-temps, et votre action n’a peut-être pas été enregistrée. Voici la version à jour.',
  )
  // Nothing was sent.
  for (const code of ['stopped', 'not_ready']) assert.equal(errorSentence(code, 'book'), GENERAL, code)
  // The server can't send them.
  for (const code of ['changed_meanwhile', 'stopped', 'not_ready', 'no_answer']) assert.ok(!KNOWN_CODES.has(code), code)
})

test('saysNothingChanged: the codes whose sentence is « Rien n’a été modifié »', () => {
  for (const code of ['unknown', 'bad_request', 'timetable_invalid', 'request_id_required', undefined]) {
    assert.equal(saysNothingChanged(code), true, code)
  }
  for (const code of ['no_answer', 'changed_meanwhile', 'slot_not_available', 'not_signed_in', 'not_a_student', 'terminale_only']) {
    assert.equal(saysNothingChanged(code), false, code)
  }
})

test('a lost answer to a read says nothing about an action', () => {
  const reads = [
    'myRole', 'settings', 'daysOff', 'myProfile', 'listClasses', 'bookableSlots', 'myBookings',
    'myTimetable', 'counselorSlots', 'counselorBookings',
  ]
  for (const action of reads) assert.equal(errorSentence('no_answer', action), noAnswerSentence('reading'), action)
})

// --- The SQL -------------------------------------------------------------------

const dir = new URL('../../supabase/migrations/', import.meta.url)
const sql = readdirSync(dir)
  .filter((f) => f.endsWith('.sql'))
  .map((f) => readFileSync(new URL(f, dir), 'utf8'))
  .join('\n')

// Codes raised by name, plus those raised through `raise exception '%'` by the
// two helpers the app's functions use.
function raisedCodes() {
  const codes = [...sql.matchAll(/raise exception '([^'%\s]+)'/g)].map((m) => m[1])
  const blocks = [
    ...sql.matchAll(/raise exception '%', case block([\s\S]*?)end;/g),
    ...sql.matchAll(/function private\.account_refusal\(([\s\S]*?)\$\$;/g),
  ]
  for (const [, body] of blocks) {
    codes.push(...[...body.matchAll(/(?:then|else) '([a-z_]+)'/g)].map((m) => m[1]))
  }
  return new Set(codes)
}

// Raised only by sign-in hooks, table guards and the functions run by hand
// (runbook, data import): the app calls none of these.
const NEVER_SENT_TO_THE_APP = [
  // accounts and the counselor list
  'account_conflict', 'account_locked', 'account_not_found', 'counselor_account',
  'counselor_domain', 'counselor_email_locked', 'counselor_email_mismatch',
  'counselor_has_class', 'counselor_user_id_locked', 'email_waiting', 'google_only', 'has_appointment',
  'no_new_address', 'profile_email_mismatch',
  // guards the functions make unreachable
  'bell_grid_has_slots', 'booking_holds_invalid', 'day_off_has_bookings',
  // calendar import and closures
  'holiday_has_meetings', 'label_invalid', 'preview_changed', 'school_year_has_bookings',
]

// The scan above reads only these two forms of `raise exception '%'`.
test('no code is raised in a form the scan cannot read', () => {
  const forms = [...sql.matchAll(/raise exception '%',\s*([^;\n]*)/g)].map((m) => m[1])
  assert.ok(forms.length > 0)
  assert.deepEqual(forms.filter((form) => !['refusal', 'case block'].includes(form)), [])
})

test('every code raised in the migrations has a sentence or cannot reach the app', () => {
  const codes = raisedCodes()
  assert.ok(codes.has('day_closed') && codes.has('not_a_student') && codes.has('bad_request'))
  const missing = [...codes].filter((c) => !KNOWN_CODES.has(c) && !NEVER_SENT_TO_THE_APP.includes(c))
  assert.deepEqual(missing, [])
  assert.deepEqual(NEVER_SENT_TO_THE_APP.filter((c) => !codes.has(c) || KNOWN_CODES.has(c)), [])
})

test('busy: said as it is, not as a failure', () => {
  assert.equal(errorSentence('busy', 'saveTimetable'), 'Une action est déjà en cours. Merci de patienter un instant.')
  assert.equal(saysNothingChanged('busy'), false)
})
