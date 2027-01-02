import assert from 'node:assert/strict'
import { test } from 'node:test'
import { dayHasAvailableSlot, nextAvailableSlot, slotFitsStudent, studentCell, studentDayNote } from '@/components/student/availability'
import * as dates from '@/lib/dates'
import { cancellationKind, dayBookingBlock } from '@/lib/rules'
import { countUnsure, PERIODS } from '@/lib/timetable'
import { upcomingBookingFor } from './selectors.js'
import { fromServerWeeks, readsDisagree, settleBookings, studentBooking, studentState, timetableText, toServerWeeks } from './studentState.js'

// Answers in the shape of supabase/tests/database/45_student_reads.test.sql.
// "Today" is Mon 2027-01-11 10:00: Tue 12 closed on Sunday, Wed 13 open until
// 13:35, the last day of the window is Mon 25.
const MON = '2027-01-11'
const TUE = '2027-01-12'
const WED = '2027-01-13'
const THU = '2027-01-14'
const FRI = '2027-01-15'
const NEXT_MON = '2027-01-18'
const morning = { date: MON, time: '10:00' }
const afternoon = { date: MON, time: '14:00' }

const ME = '00000000-0000-4000-8000-0000000000b2'
const profile = {
  id: ME,
  full_name: 'Élève Test 1',
  class_name: 'Terminale B',
  level: 'terminale',
  class_year: '2026-2027',
}
const settingsRow = {
  id: true,
  slot_minutes: 25,
  cutoff_time: '13:35:00',
  approval_mode: true,
  booking_horizon_weeks: 2,
  updated_at: '2027-01-01T00:00:00+00:00',
}

const time = (id, date, start_time, end_time, booking_id = null) => ({ id, date, start_time, end_time, booking_id })
const day = (date, reason = null, label = null, free_tomorrow = false) => ({ date, reason, label, free_tomorrow })
const row = (id, date, start_time, end_time, more) => ({
  id,
  status: 'confirmed',
  auto_accepted: false,
  date,
  start_time,
  end_time,
  topic: 'metiers',
  topic_other: null,
  long_status: null,
  long_reason: null,
  long_reason_other: null,
  cancelled_by: null,
  ...more,
})

const WINDOW = [TUE, WED, THU, FRI, NEXT_MON, '2027-01-19', '2027-01-20', '2027-01-21', '2027-01-22', '2027-01-25']
// Every day of the window; `changes`: { [date]: day(...) }.
const days = (changes = {}) => WINDOW.map((d) => changes[d] ?? day(d, d === TUE ? 'closed' : null))

const raw = ({ slots = [], bookings = [], dayList = days(), off = [], timetable = null } = {}) => ({
  profile,
  settings: settingsRow,
  bookable: { now: `${MON}T10:00:00.000+02:00`, days: dayList, slots },
  bookings,
  daysOff: { from: '2026-11-12', to: '2027-12-17', list: off },
  timetable,
})

// A 50-minute appointment on Thursday: one booking on two times.
const long = () =>
  raw({
    slots: [
      time('s1', THU, '10:05', '10:30', 'b1'),
      time('s2', THU, '10:30', '10:55', 'b1'),
      time('s3', FRI, '08:40', '09:05'),
    ],
    bookings: [
      row('b1', THU, '10:05', '10:55', { topic: 'autre', topic_other: 'Essai', long_status: 'granted', long_reason: 'dossier' }),
    ],
  })

const grid = (value) =>
  Object.fromEntries(
    ['Q1', 'Q2'].map((w) => [
      w,
      Object.fromEntries([1, 2, 3, 4, 5].map((d) => [d, Object.fromEntries(PERIODS.map((p) => [p.start, value]))])),
    ]),
  )

// --- The fields -----------------------------------------------------------

test('the student, the settings and what only the live stores have', () => {
  const state = studentState(raw(), morning)
  assert.equal(state.live, true)
  assert.deepEqual(state.students, [
    {
      id: ME,
      name: 'Élève Test 1',
      className: 'Terminale B',
      level: 'terminale',
      classYear: '2026-2027',
    },
  ])
  assert.deepEqual(state.settings, {
    slotMinutes: 25,
    cutoffTime: '13:35',
    approvalMode: true,
    bookingHorizonWeeks: 2,
    oneUpcomingBookingPerStudent: true,
  })
  assert.deepEqual(state.notifications, [])
  assert.equal(state.timetable, null)
})

test('a time is an open slot; a booking gets its times, its student and camelCase names', () => {
  const state = studentState(long(), morning)
  assert.deepEqual(state.slots[2], { id: 's3', date: FRI, start: '08:40', end: '09:05', kind: 'open' })
  assert.equal(state.slots.length, 3)
  assert.deepEqual(state.bookings, [
    {
      id: 'b1',
      studentId: ME,
      slotId: 's1',
      slotIds: ['s1', 's2'],
      date: THU,
      start: '10:05',
      end: '10:55',
      status: 'confirmed',
      autoAccepted: false,
      topic: 'autre',
      topicOther: 'Essai',
      longStatus: 'granted',
      longReason: 'dossier',
      longReasonOther: null,
      cancelledBy: null,
      lateReason: null,
    },
  ])
})

test('the single answer of book_slot or cancel_my_booking is converted the same way', () => {
  const answer = {
    id: 'b9',
    status: 'cancelled',
    auto_accepted: false,
    date: WED,
    start_time: '09:05',
    end_time: '09:30',
    // Over, so the server no longer says what it was about, nor why (rule 2).
    topic: null,
    topic_other: null,
    long_status: null,
    cancelled_by: 'student',
    late_reason: null,
  }
  const booking = studentBooking(answer, ME)
  assert.deepEqual([booking.topic, booking.lateReason], [null, null])
  assert.equal(booking.cancelledBy, 'student')
  assert.equal(booking.studentId, ME)
  assert.equal(booking.start, '09:05')
  assert.equal(booking.longReason, null)
  assert.deepEqual([booking.slotId, booking.slotIds], [null, []])
  assert.equal(studentBooking(answer, ME, ['s4']).slotId, 's4')
})

test('a closed day is recorded as closed since this morning, whatever her hour', () => {
  const state = studentState(raw(), afternoon)
  const at = { date: MON, time: '00:00' }
  assert.deepEqual(state.closedDays, { [TUE]: { closedAt: at, listAt: at } })
})

test('holidays: the list, then what the fresher times say about their own days', () => {
  const state = studentState(
    raw({
      off: [
        { date: '2027-01-06', label: 'Noël arménien' },
        { date: FRI, label: 'Grève' }, // called off since
      ],
      dayList: days({ [THU]: day(THU, 'holiday', 'Grève') }), // added since
    }),
    morning,
  )
  assert.deepEqual(state.daysOff, {
    from: '2026-11-12',
    to: '2027-12-17',
    labels: { '2027-01-06': 'Noël arménien', [THU]: 'Grève' },
  })
})

test('free_tomorrow is kept by date', () => {
  const dayList = days({ [WED]: day(WED, 'same_week', null, true), [THU]: day(THU, 'same_week') })
  assert.deepEqual(studentState(raw({ dayList }), afternoon).freeTomorrow, { [WED]: true })
})

// --- Two reads that disagree ----------------------------------------------

test('reads that agree', () => {
  assert.equal(readsDisagree(raw()), false)
  assert.equal(readsDisagree(long()), false)
  // An active booking with no time in the list is not a reason to reload.
  assert.equal(readsDisagree(raw({ bookings: [row('b1', THU, '10:05', '10:30')] })), false)
})

test('a time held by a booking that was not read: reload, and the time is dropped', () => {
  const answers = raw({ slots: [time('s1', THU, '10:05', '10:30', 'b1')] })
  assert.equal(readsDisagree(answers), true)
  assert.deepEqual(studentState(answers, morning).slots, [])
})

test('a time held by a booking read as cancelled is dropped too', () => {
  const answers = raw({
    slots: [time('s1', THU, '10:05', '10:30', 'b1')],
    bookings: [row('b1', THU, '10:05', '10:30', { status: 'cancelled', cancelled_by: 'student' })],
  })
  assert.equal(readsDisagree(answers), true)
  assert.deepEqual(studentState(answers, morning).slots, [])
})

test('a free time inside their own appointment: reload, and the time is dropped', () => {
  const answers = raw({
    slots: [time('s1', THU, '10:05', '10:30', 'b1'), time('s2', THU, '10:30', '10:55'), time('s3', THU, '10:55', '11:20')],
    bookings: [row('b1', THU, '10:05', '10:55')],
  })
  assert.equal(readsDisagree(answers), true)
  assert.deepEqual(studentState(answers, morning).slots.map((s) => s.id), ['s1', 's3'])
})

test('a cancelled appointment does not hide the free time it held', () => {
  const answers = raw({
    slots: [time('s1', THU, '10:05', '10:30')],
    bookings: [row('b1', THU, '10:05', '10:30', { status: 'cancelled', cancelled_by: 'student' })],
  })
  assert.equal(readsDisagree(answers), false)
  assert.equal(studentState(answers, morning).slots.length, 1)
})

test('a request still pending on a closed day: reload, and it is shown accepted', () => {
  const answers = raw({
    bookings: [row('b1', TUE, '08:40', '09:05', { status: 'pending' }), row('b2', THU, '08:40', '09:05', { status: 'pending' })],
  })
  assert.equal(readsDisagree(answers), true)
  assert.deepEqual(studentState(answers, morning).bookings.map((b) => b.status), ['confirmed', 'pending'])
})

// A request of 08:40, just granted 50 minutes: one read is older than the other.
const half = row('b1', THU, '08:40', '09:05', { long_status: 'requested', long_reason: 'dossier' })
const whole = row('b1', THU, '08:40', '09:30', { long_status: 'granted', long_reason: 'dossier' })

test('50 minutes granted, the booking read first: reload, and only its own time is kept', () => {
  const answers = raw({
    slots: [time('s1', THU, '08:40', '09:05', 'b1'), time('s2', THU, '09:05', '09:30', 'b1')],
    bookings: [half],
  })
  assert.equal(readsDisagree(answers), true)
  const state = studentState(answers, morning)
  assert.deepEqual(state.slots.map((s) => s.id), ['s1'])
  assert.deepEqual(state.bookings[0].slotIds, ['s1'])
  assert.equal(state.bookings[0].end, '09:05')
  assert.equal(readsDisagree({ ...answers, bookings: [whole] }), false)
})

test('50 minutes granted, the times read first: reload, whether or not the second time is listed', () => {
  const first = time('s1', THU, '08:40', '09:05', 'b1')
  for (const slots of [[first], [first, time('s2', THU, '09:05', '09:30')]]) {
    const answers = raw({ slots, bookings: [whole] })
    assert.equal(readsDisagree(answers), true)
    const state = studentState(answers, morning)
    assert.deepEqual(state.slots.map((s) => s.id), ['s1'])
    assert.deepEqual(state.bookings[0].slotIds, ['s1'])
    assert.equal(studentCell(state, ME, morning, THU, '08:40').status, 'mine-confirmed')
  }
})

// --- Past the cutoff --------------------------------------------------------

test('settleBookings answers like the server once the day has closed', () => {
  const state = studentState(
    raw({
      bookings: [
        row('b1', WED, '08:40', '09:05', { status: 'pending', long_status: 'requested', long_reason: 'dossier' }),
        row('b2', THU, '08:40', '09:05', { status: 'pending' }),
        row('b3', WED, '09:05', '09:30', { status: 'refused' }),
      ],
    }),
    morning,
  )
  assert.equal(settleBookings(state, { date: MON, time: '13:34' }), state)
  const after = settleBookings(state, { date: MON, time: '13:35' })
  const [accepted, waiting, refused] = after.bookings
  assert.deepEqual(accepted, {
    ...state.bookings[0], status: 'confirmed', autoAccepted: true, longStatus: 'dropped', longReason: null,
  })
  assert.equal(waiting, state.bookings[1])
  assert.equal(refused, state.bookings[2])
  assert.equal(settleBookings(after, { date: MON, time: '13:36' }), after)
})

test('a longer time she never answered is dropped on an accepted booking too', () => {
  const state = studentState(raw({ bookings: [row('b1', WED, '08:40', '09:05', { long_status: 'requested' })] }), morning)
  const [booking] = settleBookings(state, afternoon).bookings
  assert.deepEqual([booking.status, booking.autoAccepted, booking.longStatus], ['confirmed', false, 'dropped'])
})

test('a day recorded closed stays closed when she moves the hour later: the request reads accepted', () => {
  const answers = raw({ bookings: [row('b1', WED, '08:40', '09:05', { status: 'pending' })] })
  answers.settings = { ...answers.settings, cutoff_time: '20:00:00' }
  answers.bookable = { ...answers.bookable, days: [{ date: WED, reason: 'closed', label: null, free_tomorrow: false }] }
  assert.equal(studentState(answers, afternoon).bookings[0].status, 'confirmed')
})

// --- Timetable ------------------------------------------------------------

test('the grid: true is busy, false is free, null is unsure, and back', () => {
  const weeks = grid(true)
  weeks.Q1[1]['08:40'] = false
  weeks.Q2[5]['14:30'] = null
  const days = fromServerWeeks(weeks)
  assert.equal(days.Q1[1]['07:45'], 'busy')
  assert.equal(days.Q1[1]['08:40'], 'free')
  assert.equal(days.Q2[5]['14:30'], 'unsure')
  assert.equal(days.Q1[1]['12:50'], 'free') // lunch
  const back = toServerWeeks(days)
  assert.equal(back.Q1[1]['08:40'], false)
  assert.equal(back.Q2[5]['14:30'], null)
  assert.equal(back.Q1[1]['07:45'], true)
  assert.equal(back.Q1[1]['12:50'], false)
})

test('a sparse grid: missing periods are unsure, lunch is free', () => {
  const sparse = Object.fromEntries(
    ['Q1', 'Q2'].map((w) => [w, Object.fromEntries([1, 2, 3, 4, 5].map((d) => [d, { '08:40': false }]))]),
  )
  const days = fromServerWeeks(sparse)
  assert.equal(days.Q1[3]['08:40'], 'free')
  assert.equal(days.Q1[3]['10:05'], 'unsure')
  assert.equal(days.Q2[3]['12:50'], 'free')
  // All 8 periods of all 5 days are sent back.
  assert.equal(Object.keys(toServerWeeks(days).Q2[4]).length, PERIODS.length)
})

test('an all-null grid: every period but lunch is left to check', () => {
  const days = fromServerWeeks(grid(null))
  assert.equal(countUnsure(days), 2 * 5 * (PERIODS.length - 1))
})

test('timetableText: the order of the keys does not count, the year and the cells do', () => {
  const reversed = (value) =>
    value && typeof value === 'object'
      ? Object.fromEntries(Object.entries(value).reverse().map(([k, v]) => [k, reversed(v)]))
      : value
  const row = { school_year: '2026-2027', weeks: grid(false) }
  const same = { weeks: reversed(row.weeks), school_year: '2026-2027' }
  assert.notEqual(JSON.stringify(same), JSON.stringify(row))
  assert.equal(timetableText(same), timetableText(row))
  assert.notEqual(timetableText({ ...row, school_year: '2025-2026' }), timetableText(row))
  assert.notEqual(timetableText({ ...row, weeks: grid(null) }), timetableText(row))
  assert.equal(timetableText(null), null)
})

const saved = (school_year) => ({ school_year, weeks: grid(false) })

test('a timetable of this school year, with no Q1/Q2 week yet', () => {
  const { timetable } = studentState(raw({ timetable: saved('2026-2027') }), morning)
  assert.deepEqual(timetable, { days: fromServerWeeks(grid(false)), anchor: null, onlyCompatible: false })
})

test('a timetable of another school year is ignored', () => {
  assert.equal(studentState(raw({ timetable: saved('2025-2026') }), morning).timetable, null)
  // After the last listed year, no year is current.
  assert.equal(studentState(raw({ timetable: saved('2026-2027') }), { date: '2027-07-05', time: '10:00' }).timetable, null)
})

// --- Through the screens' own helpers -------------------------------------

test('day dots and « Prochain créneau »', () => {
  const state = studentState(
    raw({ slots: [time('s2', FRI, '08:40', '09:05'), time('s1', WED, '09:05', '09:30')] }),
    morning,
  )
  assert.equal(dayHasAvailableSlot(state, ME, morning, WED), true)
  assert.equal(dayHasAvailableSlot(state, ME, morning, THU), false)
  assert.equal(nextAvailableSlot(state, morning).id, 's1')
  assert.equal(studentCell(state, ME, morning, FRI, '08:40').status, 'available')
})

// Wednesday closed at 13:35, then she moved her hour to 20:00: by the new hour
// alone it would still be open on Monday afternoon.
const movedLater = (bookings = []) => ({
  ...raw({ bookings, dayList: days({ [WED]: day(WED, 'closed') }) }),
  settings: { ...settingsRow, cutoff_time: '20:00:00' },
})

test('the note of a closed day, even after she moved her hour later', () => {
  const state = studentState(movedLater(), afternoon)
  assert.equal(studentDayNote(state, ME, afternoon, WED), 'closed')
})

test('a same-week day with nothing free tomorrow reads like any empty day', () => {
  const state = studentState(raw({ dayList: days({ [THU]: day(THU, 'same_week') }) }), afternoon)
  assert.equal(studentDayNote(state, ME, afternoon, THU), 'none-available')
})

test('a same-week day with a time free tomorrow says so', () => {
  const state = studentState(raw({ dayList: days({ [THU]: day(THU, 'same_week', null, true) }) }), afternoon)
  assert.equal(studentDayNote(state, ME, afternoon, THU), 'same-week')
})

test('a strike day, absent from the bundled calendar, is a day off called « Grève »', () => {
  const state = studentState(raw({ dayList: days({ [THU]: day(THU, 'holiday', 'Grève') }) }), morning)
  assert.equal(dates.dayOffLabelWith(THU, state.daysOff), 'Grève')
  assert.equal(dayBookingBlock(THU, morning, state.settings, state.closedDays, state.daysOff), 'not-school-day')
})

test('both halves of 50 minutes read as theirs', () => {
  const state = studentState(long(), morning)
  assert.equal(studentCell(state, ME, morning, THU, '10:05').status, 'mine-confirmed')
  assert.equal(studentCell(state, ME, morning, THU, '10:30').status, 'mine-confirmed')
  assert.equal(nextAvailableSlot(state, morning).id, 's3')
})

test('an appointment whose time is not in the list still has its card', () => {
  const state = studentState(raw({ bookings: [row('b1', THU, '10:05', '10:30')] }), morning)
  assert.equal(upcomingBookingFor(state, ME, morning).booking.id, 'b1')
})

test('after she moved the hour later, cancelling on a closed day still asks for a reason', () => {
  const state = studentState(movedLater([row('b1', WED, '08:40', '09:05')]), afternoon)
  assert.equal(cancellationKind(state.bookings[0], afternoon, state.settings, state.closedDays), 'late')
  assert.equal(cancellationKind(state.bookings[0], afternoon, state.settings), 'free') // without the record
})

test('a saved timetable without a Q1/Q2 week marks nothing and breaks nothing', () => {
  const state = studentState(raw({ slots: [time('s1', WED, '09:05', '09:30')], timetable: saved('2026-2027') }), morning)
  assert.equal(slotFitsStudent(state, state.slots[0]), undefined)
  assert.equal(studentCell(state, ME, morning, WED, '09:05').status, 'available')
})
