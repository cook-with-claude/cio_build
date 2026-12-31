// A fake sign-in and a fake server, to look at the real screens without a Google
// key (ecrans-connexion.html). Fake data only; never in a live build.

import { ApiError } from '@/lib/api'
import { addDays, nowInBeirut } from '@/lib/dates'

const soon = (value, ms = 700) => new Promise((resolve) => setTimeout(resolve, ms, value))
const lost = () => soon(null).then(() => Promise.reject(new ApiError('noAnswer', 'no_answer')))

const PROFILES = {
  student: { id: 'eleve-1', full_name: 'Élève Test 1', class_name: 'Terminale T', level: 'terminale', class_year: '2026-2027' },
  counselor: { id: 'cio-1', full_name: 'CIO Test', class_name: null, level: null, class_year: null },
}
const SETTINGS = { slot_minutes: 25, cutoff_time: '13:35:00', approval_mode: true, booking_horizon_weeks: 2 }

function fakeApi(role, answers) {
  const { date, time } = nowInBeirut()
  const lists = ['daysOff', 'myBookings', 'counselorSlots', 'counselorBookings']
  return {
    ...Object.fromEntries(lists.map((name) => [name, () => soon([])])),
    myRole: () => soon(role),
    myProfile: () => soon(PROFILES[role]),
    settings: () => soon(SETTINGS),
    myTimetable: () => soon(null),
    bookableSlots: () =>
      soon({
        now: `${date}T${time}:00.000+02:00`,
        days: [{ date: addDays(date, 7), reason: null, label: null, free_tomorrow: false }],
        slots: [],
      }),
    ...answers,
  }
}

// `screen`: one of SCREENS.
export const SCREENS = [
  ['connexion', 'Connexion', { reason: null }],
  ['vers-google', 'Départ vers Google', { reason: null, busy: true }],
  ['quitte', 'Après la déconnexion', { reason: 'left' }],
  ['expiree', 'Connexion terminée', { reason: 'expired' }],
  ['refuse', 'Refusé : pas un compte du CPF', { reason: 'notSchool' }],
  ['testeurs', 'Pas encore ouvert (testeurs)', { reason: 'testers' }],
  ['echec', 'Connexion non aboutie', { reason: 'failed' }],
  ['hors-ligne', 'Pas d’Internet', { reason: 'offline' }],
  ['chargement', 'Chargement (long après 8 secondes)', { role: 'student', answers: { myRole: () => new Promise(() => {}) } }],
  ['erreur', 'Erreur du serveur', { role: 'student', answers: { myRole: lost } }],
  ['eleve', 'Connecté : élève', { role: 'student' }],
  ['conseillere', 'Connecté : conseillère', { role: 'counselor' }],
  ['perime', 'Connecté : informations pas à jour', { role: 'student', goesStale: true }],
]

export function createFakeSession(screen) {
  const [, , { reason, busy = false, role, answers, goesStale }] = SCREENS.find(([id]) => id === screen)
  let state = role
    ? { status: 'signedIn', account: PROFILES[role].id, visit: 1 }
    : { status: 'signedOut', reason, busy }
  const listeners = new Set()
  const set = (next) => {
    state = next
    listeners.forEach((listener) => listener())
  }
  let settingsAsked = 0
  const stale = {
    settings() {
      settingsAsked += 1
      if (settingsAsked > 1) return lost()
      // The app reloads when the page is shown again: no need to wait a minute.
      setTimeout(() => document.dispatchEvent(new Event('visibilitychange')), 2000)
      return soon(SETTINGS)
    },
  }
  return {
    subscribe(listener) {
      listeners.add(listener)
      return () => listeners.delete(listener)
    },
    getSnapshot: () => state,
    async start() {},
    async signIn() {
      set({ status: 'signedOut', reason: null, busy: true })
      await soon(null, 1500)
      set({ status: 'signedIn', account: 'eleve-1', visit: 2 })
    },
    dismiss: () => set({ status: 'signedOut', reason: null, busy: false }),
    end: async (why) => set({ status: 'signedOut', reason: why, busy: false }),
    apiFor: () => fakeApi(role ?? 'student', { ...(goesStale && stale), ...answers }),
  }
}
