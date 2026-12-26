import assert from 'node:assert/strict'
import { test } from 'node:test'
import { beirutNow, clockOffset } from './serverClock.js'

// Monday 2027-01-11, 10:00:00 in Beirut (winter, UTC+2).
const TEN = Date.UTC(2027, 0, 11, 8, 0, 0)
const SERVER_TEN = '2027-01-11T10:00:00.000+02:00'

test('a phone that is on time has no offset', () => {
  assert.equal(clockOffset(SERVER_TEN, TEN, TEN), 0)
})

test('the offset is measured halfway between question and answer', () => {
  assert.equal(clockOffset(SERVER_TEN, TEN - 3000, TEN + 3000), 0)
  assert.equal(clockOffset(SERVER_TEN, TEN, TEN + 4000), -2000)
})

test('a slow or fast phone, seconds and milliseconds included', () => {
  assert.equal(clockOffset(SERVER_TEN, TEN - 90500, TEN - 90500), 90500)
  assert.equal(clockOffset(SERVER_TEN, TEN + 90500, TEN + 90500), -90500)
})

test('a phone with outdated time-zone data is corrected too', () => {
  // The server says UTC+3 where this computer's data says UTC+2.
  assert.equal(clockOffset('2027-01-11T11:00:00.000+03:00', TEN, TEN), 3_600_000)
})

test('the hour that happens twice has no offset either time', () => {
  // 2026-10-25: at 00:00 the clocks go back to 23:00 on the 24th.
  const first = Date.UTC(2026, 9, 24, 20, 30)
  const second = Date.UTC(2026, 9, 24, 21, 30)
  assert.equal(clockOffset('2026-10-24T23:30:00.000+03:00', first, first), 0)
  assert.equal(clockOffset('2026-10-24T23:30:00.000+02:00', second, second), 0)
})

test('beirutNow adds the offset to the phone’s Beirut time, over midnight too', () => {
  assert.deepEqual(beirutNow(0, TEN), { date: '2027-01-11', time: '10:00' })
  assert.deepEqual(beirutNow(59_000, TEN), { date: '2027-01-11', time: '10:00' })
  assert.deepEqual(beirutNow(3_600_000, TEN), { date: '2027-01-11', time: '11:00' })
  assert.deepEqual(beirutNow(14 * 3_600_000, TEN), { date: '2027-01-12', time: '00:00' })
})

test('beirutNow reads the phone’s clock by default', () => {
  assert.match(beirutNow(0).time, /^\d\d:\d\d$/)
})
