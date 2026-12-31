import assert from 'node:assert/strict'
import { test } from 'node:test'
import { initialSettings } from '@/data/mockData'
import { summaryMessage } from '@/lib/messages'
import {
  activeBookingForSlot,
  copiableSlots,
  cutoffSummary,
  dayHasEmptyCell,
  studentById,
  upcomingAppointments,
  upcomingBookingFor,
} from './selectors.js'

// What the live store will hand over: students and bookings that are not in the
// fake data, and bookings whose slot is gone. Everything must come from `state`.
// 2026-11-16 is a Monday; Wednesday 18 locks that day at 15:00 in these tests.
const MON = '2026-11-16'
const WED = '2026-11-18'
const THU = '2026-11-19'
const afterCutoff = { date: MON, time: '15:30' }

const booking = (id, date, start, end, more) => ({
  id, slotId: null, studentId: 'x-1', date, start, end, topic: 'metiers', topicOther: null, status: 'confirmed', ...more,
})
const makeState = (more) => ({
  students: [
    { id: 'x-1', name: 'Élève Test 41', className: 'Terminale X', level: 'terminale', email: 'eleve.test41@example.com' },
    { id: 'x-2', name: 'Élève Test 42', className: 'Première X', level: 'premiere', email: 'eleve.test42@example.com' },
  ],
  slots: [],
  bookings: [],
  settings: { ...initialSettings, cutoffTime: '15:00' },
  closedDays: {},
  notifications: [],
  ...more,
})

test('a student is looked up in the state, not in the fake data', () => {
  const state = makeState()
  assert.equal(studentById(state, 'x-2').name, 'Élève Test 42')
  assert.equal(studentById(state, 'stu-1'), undefined)
})

test('« Prochains rendez-vous » keeps a booking whose slot she has closed, in time order', () => {
  const state = makeState({
    bookings: [
      booking('b2', THU, '09:05', '09:30', { studentId: 'x-2' }),
      booking('b1', WED, '10:05', '10:30'),
      booking('b0', '2026-11-13', '10:05', '10:30'), // past
    ],
  })
  assert.deepEqual(
    upcomingAppointments(state, MON).map(({ slot, student }) => [slot, student.name]),
    [
      [{ date: WED, start: '10:05', end: '10:30' }, 'Élève Test 41'],
      [{ date: THU, start: '09:05', end: '09:30' }, 'Élève Test 42'],
    ],
  )
})

test('« Liste définitive » keeps every line whose slot is gone, each on its own day', () => {
  const state = makeState({
    bookings: [
      booking('b1', WED, '10:05', '10:30'),
      booking('b2', WED, '08:40', '09:05', { studentId: 'x-2' }),
      booking('b3', WED, '11:00', '11:25', { status: 'refused', autoDeclined: true }),
      booking('b4', WED, '11:25', '11:50', { status: 'cancelled' }), // cancelled in time: not listed
      booking('b5', THU, '10:05', '10:30'), // another day
    ],
    notifications: [
      { id: 'n', kind: 'lateCancel', studentId: 'x-2', slot: { date: WED, start: '13:35', end: '14:00' }, reason: 'malade' },
    ],
  })
  const summary = cutoffSummary(state, afterCutoff)
  assert.deepEqual(summary.days.map((d) => d.date), [WED])
  const [day] = summary.days
  assert.deepEqual(day.confirmed.map((c) => c.booking.id), ['b2', 'b1'])
  assert.deepEqual(day.declined.map((c) => c.booking.id), ['b3'])
  assert.deepEqual(day.lateCancellations.map((l) => l.student.name), ['Élève Test 42'])
  assert.ok(summaryMessage(summary).body.includes('• 10h05 · Élève Test 41 · Terminale X · Métiers'))
})

test('50 minutes: both slots are held by the booking', () => {
  const bookings = [booking('b1', WED, '10:05', '10:55', { slotId: 's1', slotIds: ['s1', 's2'] })]
  assert.equal(activeBookingForSlot(bookings, 's1').id, 'b1')
  assert.equal(activeBookingForSlot(bookings, 's2').id, 'b1')
  assert.equal(activeBookingForSlot(bookings, 's3'), undefined)
})

test('the next appointment shows the booking’s own time, 50 minutes included', () => {
  const state = makeState({
    live: true,
    slots: [{ id: 's1', date: WED, start: '10:05', end: '10:30', kind: 'open' }],
    bookings: [booking('b1', WED, '10:05', '10:55', { slotId: 's1', slotIds: ['s1', 's2'] })],
  })
  assert.deepEqual(upcomingBookingFor(state, 'x-1', { date: MON, time: '09:00' }).slot, {
    date: WED, start: '10:05', end: '10:55',
  })
})

test('the session’s end minute: gone on the live app, kept until midnight in the demo', () => {
  const bookings = [booking('b1', WED, '10:05', '10:30')]
  const live = makeState({ live: true, bookings })
  assert.equal(upcomingBookingFor(live, 'x-1', { date: WED, time: '10:29' }).booking.id, 'b1')
  assert.equal(upcomingBookingFor(live, 'x-1', { date: WED, time: '10:30' }), undefined)
  const demo = makeState({ bookings })
  assert.equal(upcomingBookingFor(demo, 'x-1', { date: WED, time: '10:30' }).booking.id, 'b1')
  assert.equal(upcomingBookingFor(demo, 'x-1', { date: WED, time: '23:59' }).booking.id, 'b1')
  assert.equal(upcomingBookingFor(demo, 'x-1', { date: THU, time: '00:00' }), undefined)
})

test('a day off from the server gets no copy and no « Ouvrir toute la journée »', () => {
  const daysOff = { from: WED, to: WED, labels: { [WED]: 'Grève' } }
  assert.equal(dayHasEmptyCell([], WED, 25), true)
  assert.equal(dayHasEmptyCell([], WED, 25, daysOff), false)
  const lastWeek = [{ id: 's1', date: '2026-11-12', start: '10:05', end: '10:30', kind: 'open' }]
  assert.equal(copiableSlots(lastWeek, MON, MON).length, 1)
  assert.equal(copiableSlots(lastWeek, MON, MON, { from: THU, to: THU, labels: { [THU]: 'Grève' } }).length, 0)
})

test('live « Liste définitive »: waiting requests of a closed day are accepted, nothing is declined', () => {
  const state = makeState({
    live: true,
    bookings: [
      booking('b1', WED, '07:45', '08:10', { status: 'pending' }),
      booking('b0', WED, '08:10', '09:00'),
      booking('b2', WED, '09:05', '09:30', { autoAccepted: true, studentId: 'x-2' }),
      booking('b3', WED, '10:05', '10:30', { source: 'in_person', studentId: 'x-3' }),
      booking('b4', WED, '11:00', '11:25', { source: 'in_person', studentId: 'x-4', topic: null }),
    ],
    notifications: [
      { id: 'n', kind: 'lateCancel', studentId: 'x-2', slot: { date: WED, start: '13:35', end: '14:00' }, reason: 'malade' },
    ],
  })
  state.students.push(
    { id: 'x-3', name: 'Élève Test 43', className: '' },
    { id: 'x-4', name: 'Rendez-vous en personne', className: '' }, // no name typed
  )
  const summary = cutoffSummary(state, afterCutoff)
  assert.ok(!('declined' in summary.days[0]))
  // Word for word docs/emails.md 9a, without the site's address.
  assert.deepEqual(summaryMessage(summary), {
    subject: 'Liste définitive : mercredi 18 novembre',
    body: [
      'Bonjour,',
      '5 rendez-vous le mercredi 18 novembre :',
      '• 7h45 · 25 min · Élève Test 41 · Terminale X · Métiers · accepté automatiquement',
      '• 8h10 · 50 min · Élève Test 41 · Terminale X · Métiers',
      '• 9h05 · 25 min · Élève Test 42 · Première X · Métiers · accepté automatiquement',
      '• 10h05 · 25 min · Élève Test 43 · en personne · Métiers',
      '• 11h00 · 25 min · Rendez-vous en personne',
      'Annulations tardives (1) :',
      '• 13h35 · Élève Test 42 · Première X · Malade',
      'Les réservations pour ce jour sont closes. Vous pouvez encore annuler un rendez-vous sur le site ; l’élève qui a réservé en ligne reçoit un e-mail.',
    ],
  })
  // Before the cutoff, a request is still waiting: not listed as confirmed.
  const before = cutoffSummary(state, { date: MON, time: '10:00' })
  assert.deepEqual(before.days[0].confirmed.map((c) => c.booking.id), ['b0', 'b2', 'b3', 'b4'])
})

test('live « Liste définitive »: an empty day (docs/emails.md 9b), and no empty section', () => {
  const none = [
    'Bonjour,',
    'Aucun rendez-vous le mercredi 18 novembre. Les réservations pour ce jour sont closes : vous n’avez rien à faire.',
  ]
  assert.deepEqual(summaryMessage(cutoffSummary(makeState({ live: true }), afterCutoff)).body, none)
  const notifications = [
    { id: 'n', kind: 'lateCancel', studentId: 'x-1', slot: { date: WED, start: '13:35', end: '14:00' }, reason: 'controle' },
  ]
  assert.deepEqual(summaryMessage(cutoffSummary(makeState({ live: true, notifications }), afterCutoff)).body, [
    ...none,
    'Annulations tardives (1) :',
    '• 13h35 · Élève Test 41 · Terminale X · Contrôle ou examen',
  ])
  const bookings = [booking('b1', WED, '10:05', '10:30')]
  const { body } = summaryMessage(cutoffSummary(makeState({ live: true, bookings }), afterCutoff))
  assert.ok(!body.some((line) => line.startsWith('Annulations')))
})

test('the list keeps its days off from the state, and a closed day keeps its list', () => {
  const daysOff = { from: WED, to: WED, labels: { [WED]: 'Grève' } }
  assert.deepEqual(cutoffSummary(makeState({ daysOff }), afterCutoff).days.map((d) => d.date), [THU])
  const closedDays = { [WED]: { closedAt: { date: MON, time: '15:00' }, listAt: { date: MON, time: '15:05' } } }
  assert.deepEqual(cutoffSummary(makeState({ daysOff, closedDays }), afterCutoff).days.map((d) => d.date), [WED])
})
