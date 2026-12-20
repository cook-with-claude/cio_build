import assert from 'node:assert/strict'
import { test } from 'node:test'
import { DEMO_STUDENT_ID, buildSchedule, initialSettings } from '@/data/mockData'
import { addDays, dayOffLabel, isSchoolDay, isSchoolDayIn, nextSchoolDay, toussaintEnd } from '@/lib/dates'
import { isLocked, lockMoment } from '@/lib/rules'
import { dayHasEmptyCell, reducer } from '@/state/useDemoStore'
import { studentCell } from '@/components/student/availability'
import { SCHOOL_YEARS } from './schoolCalendar.js'

const isDate = (d) => /^\d{4}-\d{2}-\d{2}$/.test(d) && !Number.isNaN(Date.parse(d))

// --- The data itself ---------------------------------------------------------

test('every school year is well formed and in order', () => {
  SCHOOL_YEARS.forEach((year, i) => {
    assert.ok(isDate(year.firstDay) && isDate(year.lastDay), year.name)
    assert.ok(year.firstDay < year.lastDay, year.name)
    if (i > 0) assert.ok(SCHOOL_YEARS[i - 1].lastDay < year.firstDay, `${year.name} comes after the year before`)
    for (const off of year.daysOff) {
      assert.ok(isDate(off.from) && (off.to === undefined || isDate(off.to)), off.label)
      assert.ok(off.from <= (off.to ?? off.from), `${off.label}: "from" is not after "to"`)
      assert.ok(off.label.trim().length > 0)
    }
  })
})

// --- 2026-2027 ---------------------------------------------------------------

test('holidays and breaks of 2026-2027 are not school days', () => {
  assert.equal(dayOffLabel('2026-10-28'), 'Vacances de mi-trimestre')
  assert.equal(dayOffLabel('2026-12-25'), 'Vacances de Noël')
  assert.equal(dayOffLabel('2027-01-01'), 'Vacances de Noël')
  assert.equal(dayOffLabel('2027-01-06'), 'Noël arménien')
  assert.equal(dayOffLabel('2027-02-17'), 'Vacances d’hiver')
  assert.equal(dayOffLabel('2027-03-10'), 'Fitr')
  assert.equal(dayOffLabel('2027-04-14'), 'Vacances de printemps')
  assert.equal(dayOffLabel('2027-05-17'), 'Adha')
  for (const d of ['2026-10-26', '2026-10-30', '2026-12-21', '2027-01-06', '2027-03-29', '2027-05-03']) {
    assert.equal(isSchoolDay(d), false, d)
  }
})

test('ordinary weekdays are school days, weekends are not', () => {
  assert.equal(isSchoolDay('2026-11-02'), true) // Monday after the mid-term break
  assert.equal(isSchoolDay('2027-01-04'), true) // Monday after Christmas
  assert.equal(isSchoolDay('2027-01-05'), true) // Tuesday before Armenian Christmas
  assert.equal(isSchoolDay('2026-11-07'), false) // Saturday
  assert.equal(dayOffLabel('2026-11-07'), null) // a weekend is not a holiday
})

test('the next school day skips holidays', () => {
  assert.equal(nextSchoolDay('2026-12-18'), '2027-01-04') // over Christmas
  assert.equal(nextSchoolDay('2027-01-05'), '2027-01-07') // over Armenian Christmas
  assert.equal(nextSchoolDay('2027-03-24'), '2027-03-30') // over Annonciation, Good Friday, Easter Monday
})

test('the cutoff stays 2 calendar days before, even in a break', () => {
  // Monday 2 November locks on Saturday 31 October, the last day of the break.
  assert.deepEqual(lockMoment('2026-11-02', initialSettings), { date: '2026-10-31', time: '13:35' })
  assert.equal(isLocked('2026-11-02', { date: '2026-10-28', time: '10:00' }, initialSettings), false)
  assert.equal(isLocked('2026-11-02', { date: '2026-10-31', time: '13:34' }, initialSettings), false)
  assert.equal(isLocked('2026-11-02', { date: '2026-10-31', time: '13:35' }, initialSettings), true)
})

test('the Toussaint break is marked once, and ends on Sunday 1 November 2026', () => {
  assert.equal(toussaintEnd('2026-09-14'), '2026-11-01')
  assert.equal(toussaintEnd('2027-06-30'), '2026-11-01') // same school year
})

// --- Summer and missing years -----------------------------------------------

const TWO_YEARS = [
  { name: 'A', firstDay: '2030-09-16', lastDay: '2031-06-27', daysOff: [] },
  {
    name: 'B',
    firstDay: '2031-09-15',
    lastDay: '2032-06-25',
    daysOff: [{ from: '2031-10-25', to: '2031-11-02', label: 'Vacances de la Toussaint', toussaint: true }],
  },
]

// These use their own calendars (TWO_YEARS), never the real one, so adding
// next year to schoolCalendar.js breaks none of them (Codex #4 S3).
test('in the summer, the Toussaint break is the coming year’s; after the last year, none', () => {
  assert.equal(toussaintEnd('2031-07-15', TWO_YEARS), '2031-11-02')
  assert.equal(toussaintEnd('2031-01-15', TWO_YEARS), null) // year A has none marked
  assert.equal(toussaintEnd('2032-07-15', TWO_YEARS), null) // next year's calendar not added yet
  assert.equal(toussaintEnd('2031-07-15', TWO_YEARS.slice(0, 1)), null) // the same summer, without year B
})

test('the summer between two listed years is a holiday', () => {
  assert.equal(dayOffLabel('2031-07-15', TWO_YEARS), 'Vacances d’été')
  assert.equal(dayOffLabel('2031-06-27', TWO_YEARS), null) // last day of year A
  assert.equal(dayOffLabel('2031-09-15', TWO_YEARS), null) // first day of year B
})

test('outside every listed year, no day is a school day (calendar not added yet)', () => {
  // Said plainly, instead of an empty label (Codex #4 Q2).
  assert.equal(dayOffLabel('2032-09-14', TWO_YEARS), 'Calendrier scolaire non disponible')
  assert.equal(dayOffLabel('2030-09-10', TWO_YEARS), 'Calendrier scolaire non disponible')
  assert.equal(isSchoolDayIn('2032-09-14', TWO_YEARS), false) // a Tuesday after the last year
  assert.equal(isSchoolDayIn('2030-09-10', TWO_YEARS), false) // a Tuesday before the first
  assert.equal(isSchoolDayIn('2031-07-15', TWO_YEARS), false) // the summer in between
  assert.equal(isSchoolDayIn('2031-09-16', TWO_YEARS), true) // a Tuesday of year B
  assert.equal(isSchoolDay('2027-06-30'), true) // the last day of 2026-2027
  assert.equal(isSchoolDay('2027-07-01'), false) // the next day: summer, listed or not
  // The day after the last listed year, whichever it is.
  assert.equal(isSchoolDay(addDays(SCHOOL_YEARS.at(-1).lastDay, 1)), false)
})

test('the next school day stops at the end of the listed years', () => {
  assert.equal(nextSchoolDay('2031-06-20', TWO_YEARS), '2031-06-23')
  assert.equal(nextSchoolDay('2031-06-27', TWO_YEARS), '2031-09-15') // over the summer
  assert.equal(nextSchoolDay('2032-06-25', TWO_YEARS), null)
  assert.equal(nextSchoolDay('2031-06-27', TWO_YEARS.slice(0, 1)), null) // the same day, without year B
  assert.equal(nextSchoolDay(SCHOOL_YEARS.at(-1).lastDay), null) // the real calendar's last day
})

test('the fake data still loads after the end of the school calendar', () => {
  for (const today of ['2027-06-29', '2027-07-15']) {
    const { slots, bookings } = buildSchedule(today)
    for (const s of slots) assert.ok(isSchoolDay(s.date), `${today}: ${s.id} on ${s.date}`)
    for (const b of bookings) assert.ok(slots.some((s) => s.id === b.slotId), `${today}: ${b.id}`)
  }
})

// --- The app on holidays -----------------------------------------------------

const MID_TERM_DAY = '2026-10-28'
const makeState = (slots = []) => ({ slots, bookings: [], settings: initialSettings, messages: [], notifications: [] })

test('she cannot open or protect time on a holiday', () => {
  let state = reducer(makeState(), { type: 'toggleCell', date: MID_TERM_DAY, start: '09:00', kind: 'open' })
  assert.equal(state.slots.length, 0)
  state = reducer(state, { type: 'openDay', date: MID_TERM_DAY })
  assert.equal(state.slots.length, 0)
  assert.equal(dayHasEmptyCell([], MID_TERM_DAY, 30), false)
})

test('she can still close a slot set on a day that became a holiday', () => {
  const s = { id: 'old', date: MID_TERM_DAY, start: '09:00', end: '09:30', kind: 'open' }
  const state = reducer(makeState([s]), { type: 'toggleCell', date: MID_TERM_DAY, start: '09:00', kind: 'open' })
  assert.equal(state.slots.length, 0)
})

test('copying last week skips holidays', () => {
  // Week of 19 Oct (school) -> week of 26 Oct (mid-term break): nothing to copy.
  const s = { id: 'l', date: '2026-10-19', start: '09:00', end: '09:30', kind: 'open' }
  const state = reducer(makeState([s]), { type: 'copyPreviousWeek', weekStart: '2026-10-26', today: '2026-10-19', batchId: 'c' })
  assert.deepEqual(state.slots.map((x) => x.id), ['l'])
})

test('a student can never book a slot on a holiday', () => {
  // Christmas break, seen from a school day well before its cutoff.
  const s = { id: 'x', date: '2026-12-21', start: '09:00', end: '09:30', kind: 'open' }
  const now = { date: '2026-12-15', time: '10:00' }
  assert.equal(studentCell(makeState([s]), DEMO_STUDENT_ID, now, '2026-12-21', '09:00').status, 'unavailable')
})

test('the fake data never puts a slot on a holiday, even when shown during one', () => {
  for (const today of ['2026-10-23', '2026-10-28', '2026-12-17', '2026-12-23', '2027-04-14']) {
    for (const s of buildSchedule(today).slots) assert.ok(isSchoolDay(s.date), `${today}: ${s.id} on ${s.date}`)
  }
})
