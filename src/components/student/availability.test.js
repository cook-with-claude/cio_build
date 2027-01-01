import assert from 'node:assert/strict'
import { test } from 'node:test'
import { initialSettings } from '@/data/mockData'
import { blankTimetable, setCell } from '@/lib/timetable'
import {
  dayHasAvailableSlot,
  nextAvailableSlot,
  studentCell,
  slotFitsStudent,
  studentDayNote,
  studentWeekNote,
  weekHasNoAvailableSlot,
} from './availability.js'

// 2026-11-16 is a Monday. Bookings close 2 days before, at the cutoff hour
// (15h00 in the demo settings), and a day of this week only before that hour
// (same-week rule): on Tuesday morning, Wednesday is closed and Thursday is
// the first day still open.
const MON = '2026-11-16'
const TUE = '2026-11-17'
const WED = '2026-11-18'
const THU = '2026-11-19'
const ME = 'stu-1'
const tuesdayMorning = { date: TUE, time: '10:00' }
const mondayEvening = { date: MON, time: '21:30' }
const mondayMorning = { date: MON, time: '10:00' }

const slot = (id, date, start, end, kind = 'open') => ({ id, date, start, end, kind })
// 15:00, one of the hours she can pick (the default, 13:35, is tested in rules.test.js).
const settings = { ...initialSettings, cutoffTime: '15:00' }
const makeState = ({ slots = [], bookings = [] } = {}) => ({ slots, bookings, settings, messages: [] })

test('an open, free, unlocked slot shows as available', () => {
  const state = makeState({ slots: [slot('a', THU, '09:00', '09:30')] })
  assert.equal(studentCell(state, ME, tuesdayMorning, THU, '09:00').status, 'available')
})

test('an open slot after the cutoff shows as unavailable', () => {
  const state = makeState({ slots: [slot('a', WED, '09:00', '09:30')] })
  assert.equal(studentCell(state, ME, tuesdayMorning, WED, '09:00').status, 'unavailable')
})

test("someone else's booking and protected time look the same: unavailable", () => {
  const state = makeState({
    slots: [slot('a', THU, '09:00', '09:30'), slot('p', THU, '09:30', '10:00', 'protected')],
    bookings: [{ id: 'b', slotId: 'a', studentId: 'stu-2', status: 'confirmed' }],
  })
  assert.equal(studentCell(state, ME, tuesdayMorning, THU, '09:00').status, 'unavailable')
  assert.equal(studentCell(state, ME, tuesdayMorning, THU, '09:30').status, 'unavailable')
})

test('the day note says why a day has nothing to book', () => {
  const state = makeState({ slots: [slot('a', WED, '09:00', '09:30')] })
  assert.equal(studentDayNote(state, ME, tuesdayMorning, WED), 'closed')
  assert.equal(studentDayNote(state, ME, tuesdayMorning, THU), 'none-available')
  assert.equal(studentDayNote(state, ME, mondayMorning, WED), null)
})

test('same-week rule: after the cutoff hour, the rest of this week is bookable again tomorrow', () => {
  const state = makeState({ slots: [slot('a', THU, '09:00', '09:30'), slot('n', '2026-11-23', '09:00', '09:30')] })
  assert.equal(studentCell(state, ME, mondayEvening, THU, '09:00').status, 'unavailable')
  assert.equal(studentDayNote(state, ME, mondayEvening, THU), 'same-week')
  // « Réservable demain avant … » is true: Tuesday morning, Thursday is open again.
  assert.equal(studentCell(state, ME, { date: TUE, time: '00:00' }, THU, '09:00').status, 'available')
  // Wednesday locks on Monday itself: closed for good, not « same-week ».
  assert.equal(studentDayNote(state, ME, mondayEvening, WED), 'closed')
  assert.equal(studentCell(state, ME, { date: MON, time: '14:59' }, THU, '09:00').status, 'available')
  // Next week stays bookable at any hour.
  assert.equal(studentCell(state, ME, mondayEvening, '2026-11-23', '09:00').status, 'available')
  assert.equal(nextAvailableSlot(state, mondayEvening).id, 'n')
})

test('a locked day says "closed" even without any slot (nothing leaks)', () => {
  assert.equal(studentDayNote(makeState(), ME, tuesdayMorning, WED), 'closed')
})

test('no day note on a day holding my own booking', () => {
  const state = makeState({
    slots: [slot('a', THU, '09:00', '09:30')],
    bookings: [{ id: 'b', slotId: 'a', studentId: ME, status: 'confirmed' }],
  })
  assert.equal(studentDayNote(state, ME, tuesdayMorning, THU), null)
})

test('the week note appears only when nothing in the week can be booked', () => {
  const empty = makeState({ slots: [slot('a', WED, '09:00', '09:30')] })
  assert.equal(weekHasNoAvailableSlot(empty, ME, tuesdayMorning, MON), true)
  assert.equal(weekHasNoAvailableSlot(empty, ME, mondayMorning, MON), false)
})

test('the next available slot skips locked, booked and protected ones', () => {
  const state = makeState({
    slots: [
      slot('locked', WED, '09:00', '09:30'),
      slot('taken', THU, '08:00', '08:30'),
      slot('prot', THU, '08:30', '09:00', 'protected'),
      slot('later', '2026-11-24', '10:00', '10:30'),
      slot('next', THU, '14:00', '14:30'),
    ],
    bookings: [{ id: 'b', slotId: 'taken', studentId: 'stu-2', status: 'confirmed' }],
  })
  assert.equal(nextAvailableSlot(state, tuesdayMorning).id, 'next')
})

test('no next available slot when nothing can be booked', () => {
  const state = makeState({ slots: [slot('far', '2026-12-15', '09:00', '09:30')] }) // beyond 2 weeks
  assert.equal(nextAvailableSlot(state, tuesdayMorning), undefined)
})

test('the phone day picker dot marks only days with a slot the student can book', () => {
  const state = makeState({
    slots: [slot('a', THU, '09:00', '09:30'), slot('p', WED, '09:00', '09:30', 'protected'), slot('late', WED, '10:00', '10:30')],
  })
  assert.equal(dayHasAvailableSlot(state, ME, tuesdayMorning, THU), true)
  assert.equal(dayHasAvailableSlot(state, ME, tuesdayMorning, WED), false) // protected, and Wednesday is locked
})

// --- Timetable experiment (docs/edt-import-spec.md) -------------------------

// Free all Thursday 8:40–9:35 (+ the recess until 10:05), busy otherwise; this week is Q1.
const thursdayMorningFree = (onlyCompatible = false) => ({
  days: setCell(setCell(blankTimetable(), 'Q1', 4, '08:40', 'free'), 'Q2', 4, '08:40', 'free'),
  anchor: { weekStart: MON, type: 'Q1' },
  onlyCompatible,
})
const twoThursdaySlots = () => [slot('fit', THU, '09:00', '09:30'), slot('clash', THU, '11:00', '11:30')]

test('without a timetable, available cells say nothing about fitting', () => {
  const state = makeState({ slots: twoThursdaySlots() })
  assert.equal(studentCell(state, ME, tuesdayMorning, THU, '09:00').fits, undefined)
})

test('with a timetable, available cells say whether the slot fits the student’s free time', () => {
  const state = { ...makeState({ slots: twoThursdaySlots() }), timetable: thursdayMorningFree() }
  assert.equal(studentCell(state, ME, tuesdayMorning, THU, '09:00').fits, true)
  const clash = studentCell(state, ME, tuesdayMorning, THU, '11:00')
  assert.equal(clash.status, 'available') // still listed while the switch is off
  assert.equal(clash.fits, false)
})

test('« Seulement les créneaux compatibles » hides slots that clash with a class', () => {
  const state = { ...makeState({ slots: twoThursdaySlots() }), timetable: thursdayMorningFree(true) }
  assert.equal(studentCell(state, ME, tuesdayMorning, THU, '09:00').status, 'available')
  assert.equal(studentCell(state, ME, tuesdayMorning, THU, '11:00').status, 'unavailable')
})

test('with the switch on, a day whose slots all clash says so', () => {
  const state = {
    ...makeState({ slots: [slot('clash', THU, '11:00', '11:30')] }),
    timetable: thursdayMorningFree(true),
  }
  assert.equal(studentDayNote(state, ME, tuesdayMorning, THU), 'none-compatible')
  assert.equal(dayHasAvailableSlot(state, ME, tuesdayMorning, THU), false)
  assert.equal(nextAvailableSlot(state, tuesdayMorning), undefined)
  assert.equal(weekHasNoAvailableSlot(state, ME, tuesdayMorning, MON), true)
})

test('the week note says « compatible » only when the switch hides slots', () => {
  const clash = { ...makeState({ slots: [slot('clash', THU, '11:00', '11:30')] }), timetable: thursdayMorningFree(true) }
  assert.equal(studentWeekNote(clash, ME, tuesdayMorning, MON), 'none-compatible')

  // Switch on, but nothing open at all that week: nothing is hidden.
  const empty = { ...makeState(), timetable: thursdayMorningFree(true) }
  assert.equal(studentWeekNote(empty, ME, tuesdayMorning, MON), 'none-available')

  // Something to book: no note.
  const fit = { ...makeState({ slots: [slot('fit', THU, '09:00', '09:30')] }), timetable: thursdayMorningFree(true) }
  assert.equal(studentWeekNote(fit, ME, tuesdayMorning, MON), null)
})

test('a day recorded as closed stays closed for students after she moves the hour later (Codex #4 B1)', () => {
  const closedDays = { [WED]: { closedAt: { date: MON, time: '15:00' }, listAt: { date: MON, time: '15:05' } } }
  const state = { ...makeState({ slots: [slot('a', WED, '09:00', '09:30')] }), settings: { ...settings, cutoffTime: '18:00' } }
  const now = { date: MON, time: '16:00' }
  assert.equal(studentCell(state, ME, now, WED, '09:00').status, 'available', 'without the record, it would reopen')
  const recorded = { ...state, closedDays }
  assert.equal(studentCell(recorded, ME, now, WED, '09:00').status, 'unavailable')
  assert.equal(studentDayNote(recorded, ME, now, WED), 'closed')
  assert.equal(nextAvailableSlot(recorded, now), undefined)
})

test('the same-week note only shows on a day with a slot to take tomorrow (QA)', () => {
  const mine = { id: 'b', slotId: 'a', studentId: 'stu-2', status: 'confirmed' }
  const noSlot = makeState({ slots: [slot('n', '2026-11-23', '09:00', '09:30')] })
  const taken = makeState({ slots: [slot('a', THU, '09:00', '09:30')], bookings: [mine] })
  const protectedOnly = makeState({ slots: [slot('p', THU, '09:00', '09:30', 'protected')] })
  for (const state of [noSlot, taken, protectedOnly]) {
    assert.equal(studentDayNote(state, ME, mondayEvening, THU), 'none-available')
  }
  const free = makeState({ slots: [slot('a', THU, '09:00', '09:30')] })
  assert.equal(studentDayNote(free, ME, mondayEvening, THU), 'same-week')
})

test('with « Seulement les créneaux compatibles », the same-week note needs a slot that fits (code review)', () => {
  // Free only 08:40–09:35 on Thursdays: an 11:00 slot clashes, a 09:00 one fits.
  const clash = { ...makeState({ slots: [slot('c', THU, '11:00', '11:30')] }), timetable: thursdayMorningFree(true) }
  assert.equal(studentDayNote(clash, ME, mondayEvening, THU), 'none-compatible')
  const shown = { ...clash, timetable: thursdayMorningFree(false) }
  assert.equal(studentDayNote(shown, ME, mondayEvening, THU), 'same-week')
  const fit = { ...makeState({ slots: [slot('f', THU, '09:00', '09:30')] }), timetable: thursdayMorningFree(true) }
  assert.equal(studentDayNote(fit, ME, mondayEvening, THU), 'same-week')
})

// --- The live store’s data ---------------------------------------------------

test('a strike day from the server offers nothing', () => {
  const state = makeState({ slots: [slot('a', THU, '09:00', '09:30')] })
  const strike = { ...state, daysOff: { from: THU, to: THU, labels: { [THU]: 'Grève' } } }
  assert.equal(studentCell(strike, ME, tuesdayMorning, THU, '09:00').status, 'unavailable')
  assert.equal(nextAvailableSlot(strike, tuesdayMorning), undefined)
})

test('the second half of their 50 minutes is theirs, not « Disponible »', () => {
  const state = makeState({
    slots: [slot('a', THU, '10:05', '10:30'), slot('b', THU, '10:30', '10:55')],
    bookings: [{ id: 'bk', slotId: 'a', slotIds: ['a', 'b'], studentId: ME, status: 'confirmed' }],
  })
  assert.equal(studentCell(state, ME, tuesdayMorning, THU, '10:30').status, 'mine-confirmed')
  assert.equal(nextAvailableSlot(state, tuesdayMorning), undefined)
})

test('a timetable without a named week marks and hides nothing', () => {
  const timetable = { ...thursdayMorningFree(true), anchor: undefined }
  const state = { ...makeState({ slots: [slot('c', THU, '11:00', '11:30')] }), timetable }
  assert.equal(slotFitsStudent(state, state.slots[0]), undefined)
  const cell = studentCell(state, ME, tuesdayMorning, THU, '11:00')
  assert.equal(cell.status, 'available')
  assert.equal(cell.fits, undefined)
  assert.equal(studentDayNote(state, ME, tuesdayMorning, THU), null)
})

test('same week: the server says whether a time is free tomorrow', () => {
  const note = (more) => studentDayNote({ ...makeState(), ...more }, ME, mondayEvening, THU)
  assert.equal(note({ freeTomorrow: { [THU]: true } }), 'same-week')
  assert.equal(note({ freeTomorrow: {} }), 'none-available')
  assert.equal(note({}), 'none-available')
})
