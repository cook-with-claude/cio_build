// The French sentence for each code the server can answer (student:
// docs/foundation.md section 1; counselor: docs/counselor-screens.md section 6).
// Text sent by the server is never shown.

import { terminaleOnlyNotice } from './messages.js'
import { levelBookingBlock } from './rules.js'
import { BAD_TEXT_MESSAGE, topicError } from './topics.js'

const GENERAL = 'Une erreur est survenue. Rien n’a été modifié. Merci de réessayer.'
const SIGN_IN = 'Merci de vous connecter avec votre compte CPF.'
const CHANGED = 'Ce rendez-vous a changé. Voici la version à jour.'
const GONE = 'Ce rendez-vous n’existe plus. Le planning est à jour.'
const MOVED = 'Ce rendez-vous a changé de jour. Le planning est à jour.'
const NO_SCHOOL_CELL = 'Il n’y a pas cours ce jour-là : aucun créneau ne peut y être ouvert.'

// Keys are `code`, or `action:code` (action = the api.js method) where one
// action needs other words. A function gets `now`; null = show nothing.
const SENTENCES = {
  not_signed_in: 'Votre session a expiré. Merci de vous reconnecter.',
  not_counselor: 'Ce compte n’a pas accès à cette page.',
  // No sentence: the app asks my_role() again and shows the right side.
  not_a_student: null,
  no_profile: SIGN_IN,
  not_school_account: SIGN_IN,

  slot_not_available: 'Ce créneau vient d’être réservé ou n’est plus proposé. Merci d’en choisir un autre.',
  'addMeeting:slot_not_available': 'Ce créneau vient d’être réservé. Vous pouvez choisir une autre heure.',
  day_closed: 'Les réservations pour ce jour sont closes.',
  same_week_closed: 'Pour la semaine en cours, les réservations sont closes pour aujourd’hui. Vous pourrez réserver demain matin.',
  too_far: 'Ce jour n’est pas encore ouvert à la réservation.',
  not_school_day: 'Il n’y a pas cours ce jour-là.',
  'setCell:not_school_day': NO_SCHOOL_CELL,
  'openDay:not_school_day': NO_SCHOOL_CELL,
  'addMeeting:not_school_day': NO_SCHOOL_CELL,
  'answer:not_school_day': 'Il n’y a pas cours ce jour-là : cette demande ne peut être que refusée.',
  one_booking_limit: 'Vous avez déjà un rendez-vous à venir.',
  too_many_bookings: 'Vous avez fait beaucoup de réservations aujourd’hui. Merci de réessayer demain.',
  // Dated only if the device agrees the break isn't over; else the title.
  terminale_only: (now) =>
    now && levelBookingBlock('seconde', now)
      ? terminaleOnlyNotice(now).body
      : 'Réservé aux élèves de Terminale pour le moment',
  class_unknown: 'Merci de choisir d’abord votre classe.',
  class_already_set: 'Votre classe est déjà enregistrée. En cas d’erreur, merci de passer au bureau du CIO.',
  class_invalid: 'Cette classe n’est plus dans la liste. Merci de choisir à nouveau.',
  no_school_year: 'La nouvelle année scolaire n’est pas encore ouverte.',
  long_not_available: 'Le créneau suivant n’est plus libre. Vous pouvez réserver la durée normale.',
  'answer:long_not_available': 'Les 50 minutes ne sont plus possibles : le créneau suivant n’est plus libre.',
  topic_invalid: topicError(null),
  'addMeeting:topic_invalid': 'Merci de choisir un sujet de la liste, ou aucun.',
  // The screen checks lengths itself before sending (topics.js): what is left
  // for the server to refuse is the characters.
  other_text_invalid: BAD_TEXT_MESSAGE,
  long_reason_invalid: BAD_TEXT_MESSAGE,
  name_invalid: BAD_TEXT_MESSAGE,
  reason_required: 'L’heure limite vient de passer : merci d’indiquer un motif.',
  session_started: 'Ce rendez-vous a déjà commencé : il ne peut plus être annulé.',
  'addMeeting:session_started': 'Cette heure est déjà passée. Vous pouvez choisir une heure à venir.',
  booking_not_found: CHANGED,
  'answer:booking_not_found': GONE,
  'cancel:booking_not_found': GONE,
  booking_moved: CHANGED,
  'answer:booking_moved': MOVED,
  'cancel:booking_moved': MOVED,
  maintenance: 'Les réservations sont momentanément suspendues. Vous pouvez passer au bureau du CIO.',

  day_past: 'Ce jour est passé : il ne peut plus être modifié.',
  'copyWeek:day_past': 'Cette semaine est passée : il n’y a plus rien à y copier.',
  bad_slot_time: 'Les horaires de cette semaine ont changé. Le planning est à jour, vous pouvez réessayer.',
  cell_has_booking: 'Un rendez-vous est prévu à cette heure. Pour libérer le créneau, annulez d’abord le rendez-vous.',
  already_answered: 'Cette demande a déjà reçu une réponse, ou l’élève l’a annulée. Le planning est à jour.',
  request_expired: 'L’heure limite est passée : la demande a été acceptée automatiquement. Vous pouvez encore annuler le rendez-vous.',
  not_requested: 'Les 50 minutes ne sont plus possibles pour ce rendez-vous. Le planning est à jour.',

  timetable_invalid: GENERAL,
  bad_request: GENERAL,
  request_id_required: GENERAL,
}

// The codes api.js accepts from the server.
export const KNOWN_CODES = new Set(Object.keys(SENTENCES).filter((key) => !key.includes(':')))

const NO_ANSWER = {
  reading: 'Connexion interrompue. Les informations affichées ne sont peut-être plus à jour.',
  checking: 'Connexion interrompue. Nous vérifions si votre action a été enregistrée.',
  acting: 'Pas de connexion. Votre action n’a peut-être pas été enregistrée : merci de vérifier le planning une fois la connexion rétablie.',
}

// After a lost reply, the reload shows something else than what was asked.
// [PROPOSAL] The wording waits for Nadim.
const CHANGED_MEANWHILE =
  'Les informations ont changé entre-temps, et votre action n’a peut-être pas été enregistrée. Voici la version à jour.'

// The same button again, with something else, while the first is on its way.
// [PROPOSAL] too.
const BUSY = 'Une action est déjà en cours. Merci de patienter un instant.'

// The api.js methods that only read.
const READS = [
  'myRole', 'settings', 'daysOff', 'myProfile', 'listClasses', 'bookableSlots', 'myBookings',
  'myTimetable', 'counselorSlots', 'counselorBookings',
]

// moment: 'reading', 'checking' (after a lost reply, while the store looks) or
// 'acting' (still lost: what an action throws in the end).
export const noAnswerSentence = (moment) => NO_ANSWER[moment]

export function errorSentence(code, action, { now } = {}) {
  // Never « Rien n’a été modifié » after a lost reply.
  if (code === 'no_answer') return NO_ANSWER[READS.includes(action) ? 'reading' : 'acting']
  if (code === 'changed_meanwhile') return CHANGED_MEANWHILE
  if (code === 'busy') return BUSY
  const key = [`${action}:${code}`, code].find((k) => Object.hasOwn(SENTENCES, k))
  const sentence = key === undefined ? GENERAL : SENTENCES[key]
  return typeof sentence === 'function' ? sentence(now) : sentence
}

// Would this code's sentence say « Rien n’a été modifié »?
export const saysNothingChanged = (code) => errorSentence(code) === GENERAL
