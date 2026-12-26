// The phone's clock may be wrong: every `now` on screen is the phone's Beirut
// time plus an offset measured against the server (docs/foundation.md 2).
//
// Both sides are compared as wall clock times written "as if UTC", so a phone
// with outdated time-zone data is corrected like a phone that is simply late.

import { TIMEZONE } from './dates.js'

const wallClock = new Intl.DateTimeFormat('en-CA', {
  timeZone: TIMEZONE,
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
  hour: '2-digit',
  minute: '2-digit',
  second: '2-digit',
  hourCycle: 'h23',
})

// The phone's Beirut wall time at the instant `at` (ms), as ms "as if UTC".
function phoneWallTime(at) {
  const p = Object.fromEntries(wallClock.formatToParts(at).map(({ type, value }) => [type, Number(value)]))
  return Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second) + (at % 1000)
}

// Server minus phone, in ms. `serverNow` is "2027-01-11T10:00:00.000+02:00"
// (its wall time is the part before the offset); `sentAt` and `receivedAt` are
// Date.now() before the question and after the answer.
export function clockOffset(serverNow, sentAt, receivedAt) {
  const serverWallTime = Date.parse(`${serverNow.slice(0, 23)}Z`)
  return serverWallTime - phoneWallTime(Math.round((sentAt + receivedAt) / 2))
}

// { date: "YYYY-MM-DD", time: "HH:MM" } in Beirut, by the server's clock.
export function beirutNow(offsetMs, at = Date.now()) {
  const iso = new Date(phoneWallTime(at) + offsetMs).toISOString()
  return { date: iso.slice(0, 10), time: iso.slice(11, 16) }
}
