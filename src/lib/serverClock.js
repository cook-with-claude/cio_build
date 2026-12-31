// The phone's clock may be wrong: every `now` on screen is the phone's Beirut
// time, corrected by an offset measured against the server (docs/foundation.md 2).
//
// The offset is a difference between two instants, added before converting to
// Beirut time: two wall times would be an hour apart for a slow phone while the
// clocks change (Codex, PR #73, B6).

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

// The Beirut wall time at the instant `at` (ms), by this phone's time-zone data,
// as ms "as if UTC".
function wallTime(at) {
  const p = Object.fromEntries(wallClock.formatToParts(at).map(({ type, value }) => [type, Number(value)]))
  return Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second) + (at % 1000)
}

// What to add to the phone's clock, in ms. `serverNow` is
// "2027-01-11T10:00:00.000+02:00"; `sentAt` and `receivedAt` are Date.now()
// before the question and after the answer.
export function clockOffset(serverNow, sentAt, receivedAt) {
  const instant = Date.parse(serverNow)
  const drift = instant - Math.round((sentAt + receivedAt) / 2)
  // Outdated time-zone data: how far this phone's Beirut time is from the
  // server's, both at the server's instant. So it is 0 on an up-to-date phone,
  // however late, and while the clocks change too. Limit: on an outdated phone,
  // the hour can be wrong around a clock change, until the next load.
  const zoneError = Date.parse(`${serverNow.slice(0, 23)}Z`) - wallTime(instant)
  return drift + zoneError
}

// { date: "YYYY-MM-DD", time: "HH:MM" } in Beirut, by the server's clock.
export function beirutNow(offsetMs, at = Date.now()) {
  const iso = new Date(wallTime(at + offsetMs)).toISOString()
  return { date: iso.slice(0, 10), time: iso.slice(11, 16) }
}
