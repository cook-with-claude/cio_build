import assert from 'node:assert/strict'
import { test } from 'node:test'
import { counselorBooking, counselorState } from './counselorState.js'
import { activeBookingForSlot, copiableSlots, cutoffSummary, slotsInCell, upcomingAppointments } from './selectors.js'

// Answers in the exact shape of the database's (42_counselor.test.sql).
// 2027-01-11 is a Monday: Wednesday 13 locks that day at 13:35.
const MON = '2027-01-11'
const WED = '2027-01-13'
const FRI = '2027-01-15'

const slot = (id, date, start_time, end_time, kind = 'open') => ({ id, date, start_time, end_time, kind })

const answer = (id, date, start_time, end_time, more) => ({
  id, source: 'online', student_name: 'Élève Test 10', class_name: 'Terminale B', in_person_name: null,
  slot_id: null, date, start_time, end_time, topic: 'metiers', topic_other: null, status: 'confirmed',
  auto_accepted: false, long_status: null, long_reason: null, long_reason_other: null,
  cancelled_by: null, late_reason: null, cancelled_at: null, ...more,
})
const inPerson = (id, date, start, end, more) =>
  answer(id, date, start, end, { source: 'in_person', student_name: null, class_name: null, topic: null, ...more })
const lateCancel = (id, date, start, end, cancelled_at, more) =>
  answer(id, date, start, end, {
    status: 'cancelled', cancelled_by: 'student', late_reason: 'malade', topic: null, cancelled_at, ...more,
  })

const row = { slot_minutes: 25, cutoff_time: '13:35:00', approval_mode: true, booking_horizon_weeks: 2 }
const raw = (more) => ({
  settings: row,
  slots: [],
  bookings: [],
  daysOff: { from: '2026-11-12', to: '2027-12-17', list: [] },
  ...more,
})

// What a cell of her grid reads: its slot's kind and who holds it.
const cell = (state, date, start) => {
  const [found] = slotsInCell(state.slots, date, start, 25)
  if (!found) return 'closed'
  return activeBookingForSlot(state.bookings, found.id)?.id ?? found.kind
}

test('the state the screens read, from empty lists', () => {
  assert.deepEqual(counselorState(raw()), {
    live: true,
    students: [],
    slots: [],
    bookings: [],
    settings: { slotMinutes: 25, approvalMode: true, bookingHorizonWeeks: 2, cutoffTime: '13:35' },
    closedDays: {},
    daysOff: { from: '2026-11-12', to: '2027-12-17', labels: {} },
    notifications: [],
  })
})

test('days off become labels by date, inside the range that was asked', () => {
  const list = [{ date: '2027-02-08', label: 'Grève' }, { date: '2027-02-09', label: 'Fermeture exceptionnelle' }]
  const { daysOff } = counselorState(raw({ daysOff: { from: MON, to: FRI, list } }))
  assert.deepEqual(daysOff, { from: MON, to: FRI, labels: { '2027-02-08': 'Grève', '2027-02-09': 'Fermeture exceptionnelle' } })
})

test('without a days-off answer, there is no `daysOff`: the bundled calendar decides', () => {
  assert.equal(counselorState(raw({ daysOff: undefined })).daysOff, undefined)
})

test('a slot takes the screens’ names', () => {
  const state = counselorState(raw({ slots: [slot('s1', WED, '08:40', '09:05', 'protected')] }))
  assert.deepEqual(state.slots, [{ id: 's1', date: WED, start: '08:40', end: '09:05', kind: 'protected' }])
})

test('a booking takes the screens’ names, and its student is one entry per booking', () => {
  const sent = answer('b1', FRI, '08:40', '09:05', {
    slot_id: 's1', topic: 'autre', topic_other: 'Mot test', auto_accepted: true,
    long_status: 'requested', long_reason: 'autre', long_reason_other: 'Raison test',
  })
  const slots = [slot('s1', FRI, '08:40', '09:05')]
  const state = counselorState(raw({ slots, bookings: [sent] }))
  const expected = {
    id: 'b1', studentId: 'b1', source: 'online', date: FRI, start: '08:40', end: '09:05', slotId: 's1', slotIds: ['s1'],
    status: 'confirmed', topic: 'autre', topicOther: 'Mot test', autoAccepted: true,
    longStatus: 'requested', longReason: 'autre', longReasonOther: 'Raison test',
    cancelledBy: null, lateReason: null, cancelledAt: null,
  }
  assert.deepEqual(state.bookings, [expected])
  assert.deepEqual(state.students, [{ id: 'b1', name: 'Élève Test 10', className: 'Terminale B' }])
  // An action's answer is converted the same way.
  assert.deepEqual(counselorBooking(sent, state.slots), expected)
})

test('the moment of a cancellation is read in Beirut time', () => {
  const winter = counselorBooking(lateCancel('b1', FRI, '10:05', '10:30', '2027-01-14T07:00:00+00:00'), [])
  assert.deepEqual(winter.cancelledAt, { date: '2027-01-14', time: '09:00' })
  const summer = counselorBooking(lateCancel('b2', '2027-06-04', '10:05', '10:30', '2027-06-02T22:30:00.123456+00:00'), [])
  assert.deepEqual(summer.cancelledAt, { date: '2027-06-03', time: '01:30' })
})

test('50 minutes: `slotIds` holds every slot of that date inside the booking’s time', () => {
  const slots = [
    slot('before', FRI, '10:05', '10:30'), slot('first', FRI, '11:00', '11:25'), slot('second', FRI, '11:25', '11:50'),
    slot('after', FRI, '13:35', '14:00'), slot('other-day', WED, '11:25', '11:50'),
  ]
  const sent = answer('b1', FRI, '11:00', '11:50', { slot_id: 'first', long_status: 'granted', long_reason: 'autre' })
  const state = counselorState(raw({ slots, bookings: [sent] }))
  assert.deepEqual(state.bookings[0].slotIds, ['first', 'second'])
  assert.equal(cell(state, FRI, '11:00'), 'b1')
  assert.equal(upcomingAppointments(state, MON).length, 1)
})

test('50 minutes: the second slot is not shown as free', { todo: 'needs task 3' }, () => {
  const state = counselorState(raw({
    slots: [slot('first', FRI, '11:00', '11:25'), slot('second', FRI, '11:25', '11:50')],
    bookings: [answer('b1', FRI, '11:00', '11:50', { slot_id: 'first', long_status: 'granted' })],
  }))
  assert.equal(cell(state, FRI, '11:25'), 'b1')
})

test('a meeting in person without a name is « Rendez-vous en personne », with no class', () => {
  const state = counselorState(raw({
    slots: [slot('s1', FRI, '11:25', '11:50'), slot('s2', FRI, '13:35', '14:00')],
    bookings: [
      inPerson('b1', FRI, '11:25', '11:50', { slot_id: 's1' }),
      inPerson('b2', FRI, '13:35', '14:00', { slot_id: 's2', in_person_name: 'Élève Test 99' }),
    ],
  }))
  assert.deepEqual(state.students, [
    { id: 'b1', name: 'Rendez-vous en personne', className: '' },
    { id: 'b2', name: 'Élève Test 99', className: '' },
  ])
  assert.deepEqual(upcomingAppointments(state, MON).map((a) => [a.student.name, a.booking.source]), [
    ['Rendez-vous en personne', 'in_person'],
    ['Élève Test 99', 'in_person'],
  ])
  assert.equal(cell(state, FRI, '11:25'), 'b1')
})

test('a meeting the school cancelled stays, as cancelled, and holds nothing', () => {
  const state = counselorState(raw({
    slots: [slot('s1', FRI, '11:25', '11:50')],
    bookings: [inPerson('b1', FRI, '11:25', '11:50', {
      status: 'cancelled', cancelled_by: 'school', cancelled_at: '2027-01-11T08:00:00+00:00',
    })],
  }))
  const [booking] = state.bookings
  assert.equal(booking.status, 'cancelled')
  assert.equal(booking.cancelledBy, 'school')
  assert.deepEqual(booking.slotIds, [])
  assert.equal(cell(state, FRI, '11:25'), 'open')
  assert.deepEqual(upcomingAppointments(state, MON), [])
  assert.deepEqual(state.notifications, [])
})

test('a booking whose slot is gone keeps its own time', () => {
  const state = counselorState(raw({ bookings: [answer('b1', FRI, '10:30', '10:55', { slot_id: 'gone' })] }))
  assert.deepEqual(state.bookings[0].slotIds, [])
  const [appointment] = upcomingAppointments(state, MON)
  assert.deepEqual(appointment.slot, { date: FRI, start: '10:30', end: '10:55' })
  assert.equal(appointment.student.name, 'Élève Test 10')
})

test('each late cancellation is a notice, oldest first by `cancelled_at`', () => {
  const state = counselorState(raw({
    // The server sends them by session time.
    bookings: [
      lateCancel('b1', WED, '08:40', '09:05', '2027-01-11T12:00:00+00:00'),
      lateCancel('b2', FRI, '10:05', '10:30', '2027-01-11T09:00:00+00:00', {
        student_name: 'Élève Test 11', late_reason: 'controle',
      }),
      answer('b3', FRI, '11:00', '11:25'),
    ],
  }))
  assert.deepEqual(state.notifications.map((n) => n.bookingId), ['b2', 'b1'])
  assert.deepEqual(state.notifications[0], {
    id: 'late-b2',
    kind: 'lateCancel',
    bookingId: 'b2',
    studentId: 'b2',
    slot: { date: FRI, start: '10:05', end: '10:30' },
    reason: 'controle',
    subject: 'Annulation tardive : Élève Test 11 (Terminale B)',
    body: [
      'Élève Test 11 (Terminale B) a annulé son rendez-vous du vendredi 15 janvier à 10h05.',
      'Motif : Contrôle ou examen.',
      'Le créneau reste fermé : il n’est pas proposé à un autre élève.',
    ],
    sentAt: { date: MON, time: '11:00' },
  })
})

// --- Where the demo and the server differ on purpose (counselor-screens.md 5)

test('approval mode and the hour are the server’s, the hour cut to minutes', () => {
  const state = counselorState(raw({ settings: { ...row, cutoff_time: '18:00:00', approval_mode: false, slot_minutes: 30 } }))
  assert.deepEqual(state.settings, { slotMinutes: 30, approvalMode: false, bookingHorizonWeeks: 2, cutoffTime: '18:00' })
  assert.equal(counselorState(raw()).settings.approvalMode, true)
})

test('a request unanswered at the cutoff is on the list as confirmed, at its normal length', () => {
  const state = counselorState(raw({
    slots: [slot('s1', WED, '08:40', '09:05')],
    bookings: [answer('b1', WED, '08:40', '09:05', { slot_id: 's1', auto_accepted: true, long_status: 'dropped' })],
  }))
  const { days } = cutoffSummary(state, { date: MON, time: '14:00' })
  assert.equal(days[0].date, WED)
  assert.deepEqual(days[0].confirmed.map((c) => [c.student.name, c.slot.end, c.booking.autoAccepted]), [
    ['Élève Test 10', '09:05', true],
  ])
  assert.ok(!days[0].declined?.length)
})

test('the live list has no « declined » part at all', { todo: 'needs task 3' }, () => {
  const { days } = cutoffSummary(counselorState(raw()), { date: MON, time: '14:00' })
  assert.equal(days[0].declined, undefined)
})

test('the list holds a meeting in person and the day’s late cancellations', () => {
  const state = counselorState(raw({
    bookings: [
      inPerson('b1', WED, '11:25', '11:50'),
      lateCancel('b2', WED, '10:05', '10:30', '2027-01-11T11:40:00+00:00'),
    ],
  }))
  const [day] = cutoffSummary(state, { date: MON, time: '14:00' }).days
  assert.deepEqual(day.confirmed.map((c) => c.student.name), ['Rendez-vous en personne'])
  assert.deepEqual(day.lateCancellations.map((c) => [c.student.name, c.reason]), [['Élève Test 10', 'malade']])
})

test('« Ouvrir toute la journée » leaves 7:45 protected on the server, and the copy keeps it so', () => {
  const state = counselorState(raw({
    slots: [slot('s1', WED, '07:45', '08:10', 'protected'), slot('s2', WED, '08:40', '09:05')],
  }))
  assert.equal(cell(state, WED, '07:45'), 'protected')
  assert.equal(cell(state, WED, '08:40'), 'open')
  assert.deepEqual(copiableSlots(state.slots, '2027-01-18', MON).map((s) => [s.start, s.kind]), [
    ['07:45', 'protected'],
    ['08:40', 'open'],
  ])
})

test('nothing is copied onto a day the server says is off', { todo: 'needs task 3' }, () => {
  const state = counselorState(raw({
    slots: [slot('s1', WED, '08:40', '09:05')],
    daysOff: { from: MON, to: '2027-01-29', list: [{ date: '2027-01-20', label: 'Grève' }] },
  }))
  assert.deepEqual(copiableSlots(state.slots, '2027-01-18', MON, state.daysOff), [])
})
