import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import {
  NO_CALENDAR_LABEL,
  addDays,
  dayOffLabel,
  dayOffLabelWith,
  isSchoolDayWith,
  nextSchoolDayWith,
  formatTime,
  formatWeekRange,
  formatWeekRangeShort,
  nextSchoolDay,
  nowInBeirut,
  startOfWeek,
} from './dates.js'

test('addDays crosses month and year ends', () => {
  assert.equal(addDays('2026-10-31', 1), '2026-11-01')
  assert.equal(addDays('2026-12-31', 1), '2027-01-01')
  assert.equal(addDays('2026-11-01', -1), '2026-10-31')
})

test('startOfWeek gives the Monday, also from a Sunday', () => {
  assert.equal(startOfWeek('2026-11-04'), '2026-11-02') // Wednesday
  assert.equal(startOfWeek('2026-11-02'), '2026-11-02') // Monday
  assert.equal(startOfWeek('2026-11-08'), '2026-11-02') // Sunday
})

// Slot times inside her hours are tested in rules.test.js.

test('the next school day skips the weekend', () => {
  assert.equal(nextSchoolDay('2026-11-02'), '2026-11-03') // Monday -> Tuesday
  assert.equal(nextSchoolDay('2026-11-06'), '2026-11-09') // Friday -> Monday
  assert.equal(nextSchoolDay('2026-11-07'), '2026-11-09') // Saturday -> Monday
})

test('times and weeks read the French way', () => {
  assert.equal(formatTime('08:00'), '8h00')
  assert.equal(formatWeekRange('2026-11-02'), 'Semaine du 2 au 6 novembre 2026')
  assert.equal(formatWeekRange('2026-10-26'), 'Semaine du 26 au 30 octobre 2026')
  assert.equal(formatWeekRange('2026-11-30'), 'Semaine du 30 novembre au 4 décembre 2026')
})

test('the short week title (phones) drops « Semaine du » and the year', () => {
  assert.equal(formatWeekRangeShort('2026-11-16'), '16 – 20 novembre')
  assert.equal(formatWeekRangeShort('2026-11-30'), '30 novembre – 4 décembre')
  assert.equal(formatWeekRangeShort('2026-12-28'), '28 décembre – 1 janvier')
})

test('the clock uses Beirut time, whatever the computer timezone', () => {
  // 21:30 UTC on 2 November is 23:30 in Beirut (UTC+2 in winter).
  assert.deepEqual(nowInBeirut(new Date('2026-11-02T21:30:00Z')), { date: '2026-11-02', time: '23:30' })
  // 22:30 UTC is already the next day in Beirut.
  assert.deepEqual(nowInBeirut(new Date('2026-11-02T22:30:00Z')), { date: '2026-11-03', time: '00:30' })
  // Seconds are dropped, never rounded up: 13:34:59 is still 13:34 (the cutoff is at 13:35).
  assert.deepEqual(nowInBeirut(new Date('2027-01-11T11:34:59Z')), { date: '2027-01-11', time: '13:34' })
})

test('the clock follows Beirut summer time (UTC+3), both switches', () => {
  // Summer time starts on Sunday 28 March 2027 at midnight (clocks jump to 01:00).
  assert.deepEqual(nowInBeirut(new Date('2027-03-27T21:59:00Z')), { date: '2027-03-27', time: '23:59' })
  assert.deepEqual(nowInBeirut(new Date('2027-03-27T22:00:00Z')), { date: '2027-03-28', time: '01:00' })
  // It ends on Sunday 25 October 2026 at midnight (back to 23:00 on Saturday).
  assert.deepEqual(nowInBeirut(new Date('2026-10-24T20:59:00Z')), { date: '2026-10-24', time: '23:59' })
  assert.deepEqual(nowInBeirut(new Date('2026-10-24T21:00:00Z')), { date: '2026-10-24', time: '23:00' })
})

// The server names the days off for the live screens (private.day_off_label), in
// the same words. If a sentence changes, a new migration must redefine that
// function; point this test at it.
test('the database calls a day outside the listed years what dayOffLabel calls it', () => {
  const sql = readFileSync(new URL('../../supabase/migrations/20261224000000_student_reads.sql', import.meta.url), 'utf8')
  const body = sql.match(/create function private\.day_off_label[\s\S]*?\$\$;/)?.[0]
  assert.ok(body, 'private.day_off_label')
  const years = [
    { firstDay: '2026-09-14', lastDay: '2027-06-30', daysOff: [] },
    { firstDay: '2027-09-13', lastDay: '2028-06-30', daysOff: [] },
  ]
  const sentences = [dayOffLabel('2027-07-15', years), NO_CALENDAR_LABEL]
  assert.deepEqual([...body.matchAll(/(?:then|else) '([^']+)'/g)].map((m) => m[1]), sentences)
})

// The live store's list of days off (docs/architecture.md 8.4): 2026-11-16 to
// 2026-11-27 here, with a strike the bundled calendar doesn't know.
const DAYS_OFF = { from: '2026-11-16', to: '2026-11-27', labels: { '2026-11-18': 'Grève', '2026-11-27': 'Grève' } }

test('a strike day from the server is a day off, under its name', () => {
  assert.equal(isSchoolDayWith('2026-11-18', DAYS_OFF), false)
  assert.equal(dayOffLabelWith('2026-11-18', DAYS_OFF), 'Grève')
  assert.equal(nextSchoolDayWith('2026-11-17', DAYS_OFF), '2026-11-19')
  assert.equal(isSchoolDayWith('2026-11-21', DAYS_OFF), false) // a Saturday
})

test('inside the range the server decides, outside it the bundled calendar', () => {
  const reopened = { from: '2026-12-21', to: '2026-12-22', labels: {} }
  assert.equal(isSchoolDayWith('2026-12-21', reopened), true) // first day of the range
  assert.equal(dayOffLabelWith('2026-12-22', reopened), null) // last day of the range
  assert.equal(isSchoolDayWith('2026-12-23', reopened), false)
  assert.equal(dayOffLabelWith('2026-12-23', reopened), 'Vacances de Noël')
  assert.equal(isSchoolDayWith('2026-11-27', DAYS_OFF), false) // last day
  assert.equal(nextSchoolDayWith('2026-11-26', DAYS_OFF), '2026-11-30')
})

test('without a list from the server, the bundled calendar answers', () => {
  assert.equal(isSchoolDayWith('2026-11-18'), true)
  assert.equal(dayOffLabelWith('2026-12-25'), 'Vacances de Noël')
  assert.equal(nextSchoolDayWith('2026-12-18'), '2027-01-04')
  assert.equal(nextSchoolDayWith('2027-06-30'), null)
})
