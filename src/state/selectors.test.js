import assert from 'node:assert/strict'
import { test } from 'node:test'
import { initialSettings } from '@/data/mockData'
import { summaryMessage } from '@/lib/messages'
import { cutoffSummary, studentById, upcomingAppointments } from './selectors.js'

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
