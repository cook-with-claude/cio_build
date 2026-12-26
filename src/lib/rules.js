// Booking rules (see docs/rules.md and docs/v1-scope.md), in one place.
// `now` is { date, time } in Beirut, so a demo can pretend it is another day.

import {
  addDays,
  addMinutes,
  isSchoolDay,
  isSchoolDayWith,
  minutesToTime,
  nextSchoolDay,
  nextSchoolDayWith,
  startOfWeek,
  timeToMinutes,
  toussaintEnd,
  weekDays,
} from './dates.js'

// --- Her hours -------------------------------------------------------------
// Official 2026-27 timetable: she is present Mon/Tue/Wed/Fri 7:30–15:15 and
// Thu 7:30–15:00. Her slots follow the school bells (Pronote, « Organisation
// d'une journée »), so a student never misses class for a session: these
// windows run from one bell to the next, the same every day. Her lunch is
// 11:55–12:25, inside a period (bell grid, Nadim 2026-10-30; confirmed by
// her 2026-11-03).
export const BOOKING_WINDOWS = [
  { start: '07:45', end: '08:40' },
  { start: '08:40', end: '09:35' },
  { start: '09:35', end: '10:05' }, // récréation
  { start: '10:05', end: '11:00' },
  { start: '11:00', end: '11:55' },
  { start: '12:25', end: '12:50' }, // after her lunch
  { start: '12:50', end: '13:35' }, // pause méridienne
  { start: '13:35', end: '14:30' },
  { start: '14:30', end: '15:00' }, // she leaves at 15:00 on Thursdays
]
export const LUNCH = { start: '11:55', end: '12:25' }

// The rows of one day: the slot start times of each window, with lunch in
// between. Each window starts at a bell and holds as many back-to-back slots
// as fit; leftover time before the next bell is not a slot, so slots never
// cross a bell, lunch or 15:00.
// -> [{ kind: "slot", start }, …, { kind: "lunch", start, end }, …]
export function dayRows(slotMinutes) {
  const rows = []
  const afterLunch = BOOKING_WINDOWS.findIndex((w) => w.start >= LUNCH.end)
  BOOKING_WINDOWS.forEach((window, i) => {
    if (i === afterLunch) rows.push({ kind: 'lunch', ...LUNCH })
    const end = timeToMinutes(window.end)
    for (let t = timeToMinutes(window.start); t + slotMinutes <= end; t += slotMinutes) {
      rows.push({ kind: 'slot', start: minutesToTime(t) })
    }
  })
  return rows
}

// Start times of every slot of a day, e.g. 07:30, 08:00 … 11:30, 12:30 … 14:30.
export const daySlotTimes = (slotMinutes) =>
  dayRows(slotMinutes)
    .filter((row) => row.kind === 'slot')
    .map((row) => row.start)

// A longer appointment is two 25-minute slots in a row between the same bells
// (the counselor, 2026-12-18): `next` starts right after `first`, both starts
// of one window. The twin of the database's private.is_long_pair.
export function isLongPair(first, next) {
  const from = timeToMinutes(first)
  return (
    timeToMinutes(next) === from + 25 &&
    BOOKING_WINDOWS.some((w) => {
      const offset = from - timeToMinutes(w.start)
      return offset >= 0 && offset % 25 === 0 && from + 50 <= timeToMinutes(w.end)
    })
  )
}

// --- Slot length -------------------------------------------------------------
// The lengths she can pick in « Durée d'un créneau ». 25 minutes fits two
// slots in each period; every length here gives at least one slot a day.
export const SLOT_LENGTHS = [15, 20, 25, 30, 45]
export const DEFAULT_SLOT_MINUTES = 25

// A week keeps the length it was prepared with: a new « Durée d'un créneau »
// only applies to weeks with no slot yet (open or protected), so the grid's
// cells always match her slots.
export function weekSlotMinutes(slots, weekStart, settings) {
  const days = weekDays(weekStart)
  const first = slots
    .filter((s) => days.includes(s.date))
    .sort((a, b) => (a.date + a.start).localeCompare(b.date + b.start))[0]
  return first ? timeToMinutes(first.end) - timeToMinutes(first.start) : settings.slotMinutes
}

export const slotMinutesOn = (slots, date, settings) => weekSlotMinutes(slots, startOfWeek(date), settings)

// --- Cutoff ------------------------------------------------------------------
// A day's bookings close at the cutoff hour (her « Heure limite de
// réservation », 13:35 by default), exactly 2 calendar days before the
// session, even when that day is a weekend or a holiday:
//   Monday -> Saturday, Tuesday -> Sunday, Wednesday -> Monday,
//   Thursday -> Tuesday, Friday -> Wednesday.
// (docs/rules.md rule 4: Nadim, 2026-12-02; hour: the counselor, 2026-12-18.)
// The database's private.lock_moment / private.is_locked say the same
// (supabase/migrations/…_time_rules.sql); test/rule-cases.json checks both.
export const CUTOFF_DAYS_BEFORE = 2

// The hours she can pick, and the default (the settings.cutoff_time check and
// default in the main tables migration; a test keeps them equal).
export const CUTOFF_TIMES = ['12:00', '13:00', '13:35', '14:00', '15:00', '16:00', '17:00', '18:00', '19:00', '20:00']
export const DEFAULT_CUTOFF_TIME = '13:35'

// Her cutoff hour as "HH:MM", or null when it is missing or not a time. The
// database sends "13:35:00": the seconds (always :00) are dropped, so it
// compares right with `now.time`. Every rule treats null as "blocked", like
// the database.
export function cutoffHour(settings) {
  const m = /^([01]\d|2[0-3]):([0-5]\d)(:00)?$/.exec(settings?.cutoffTime ?? '')
  return m ? `${m[1]}:${m[2]}` : null
}

// The day on which `date` locks (and its « Liste définitive » goes out).
export const lockDay = (date) => addDays(date, -CUTOFF_DAYS_BEFORE)

// `a` is before `b` (both { date, time }).
const isBefore = (a, b) => a.date < b.date || (a.date === b.date && a.time < b.time)

// Recorded closures: { "YYYY-MM-DD": { closedAt, listAt } } (both { date,
// time }), the twin of the database's private.days_closed. A day that has
// closed stays closed, and its list time doesn't move, even if she changes
// the hour afterwards (docs/architecture.md 7.3, decision 19). Recorded by
// closuresBeforeHourChange. A closure counts from its `closedAt` on, so the
// demo clock can still be moved back before it (demo only: the database never
// holds a closure in the future, so private.is_locked doesn't need to check).
const recordedClosure = (date, now, closedDays) => {
  const closed = closedDays?.[date]
  return closed && !isBefore(now, closed.closedAt) ? closed : null
}

// The moment `date` locks: { date, time } (time null if her hour is unreadable).
// For a recorded closure, the moment it really closed.
export function lockMoment(date, settings, closedDays = {}) {
  return closedDays[date]?.closedAt ?? { date: lockDay(date), time: cutoffHour(settings) }
}

// True once students can no longer book (or cancel freely) on `date`.
// Also covers "no same-day bookings": today and past days are always locked.
// `now.time` is "HH:MM": 13:34:59 still reads 13:34, so it agrees with the
// database, which compares to the second.
export function isLocked(date, now, settings, closedDays = {}) {
  if (date <= now.date) return true
  if (recordedClosure(date, now, closedDays)) return true
  const lock = { date: lockDay(date), time: cutoffHour(settings) }
  return !lock.time || !isBefore(now, lock)
}

// Same-week rule (agreed with the counselor, 2026-12-02): a day of the current
// calendar week (Monday–Sunday) can only be booked before the cutoff hour on
// the day the student books. Later weeks can be booked at any hour; on a
// weekend, the coming week is already a later week. Cancelling is never
// limited by it.
export function sameWeekClosed(date, now, settings) {
  const hour = cutoffHour(settings)
  return !hour || (startOfWeek(date) === startOfWeek(now.date) && now.time >= hour)
}

// What changing her hour records first (the twin of update_settings,
// docs/architecture.md 7.3): today, tomorrow and the day after, the days whose
// cutoff could be on or before today. -> the new closedDays (the same object
// when nothing is added).
//   - a day whose deadline under the old hour has passed keeps that closure
//     and its list time (moving the hour later never reopens it, and her
//     tooltips keep the real closing time);
//   - the day after tomorrow, which locks today: if its deadline hasn't
//     passed under the old hour but has under the new one (she moves the hour
//     earlier), it closes now, and its list goes 5 minutes later (Nadim,
//     2026-12-20, Codex #4 Q1).
// Later days lock on a later date, so they simply follow the new hour.
export function closuresBeforeHourChange(now, oldSettings, newSettings, closedDays = {}) {
  const oldHour = cutoffHour(oldSettings)
  const newHour = cutoffHour(newSettings)
  if (oldHour === newHour) return closedDays
  const added = {}
  for (let i = 0; i <= CUTOFF_DAYS_BEFORE; i++) {
    const date = addDays(now.date, i)
    if (closedDays[date]) continue
    const oldLock = { date: lockDay(date), time: oldHour }
    let closedAt = null
    if (oldHour && !isBefore(now, oldLock)) closedAt = oldLock
    else if (i === CUTOFF_DAYS_BEFORE && newHour && now.time >= newHour) closedAt = { date: now.date, time: now.time }
    if (closedAt) {
      const listAt = { date: closedAt.date, time: addMinutes(closedAt.time, SUMMARY_DELAY_MINUTES) }
      added[date] = { closedAt, listAt }
    }
  }
  return Object.keys(added).length ? { ...closedDays, ...added } : closedDays
}

// True once the session has begun.
export function hasStarted(slot, now) {
  return now.date > slot.date || (now.date === slot.date && now.time >= slot.start)
}

// How a student can cancel their booking right now:
//   "free" before the cutoff: the slot reopens for other students
//   "late" after the cutoff, until the session starts: a reason is required,
//          the slot closes (her free time) and she is notified
//   "none" once the session has started
export function cancellationKind(slot, now, settings, closedDays = {}) {
  if (hasStarted(slot, now)) return 'none'
  return isLocked(slot.date, now, settings, closedDays) ? 'late' : 'free'
}

// --- Horizon -----------------------------------------------------------------
const horizonWeeks = (settings) => {
  const weeks = settings?.bookingHorizonWeeks
  return Number.isInteger(weeks) && weeks >= 1 ? weeks : null
}

// Last date students can book, given the booking horizon in weeks (null if
// the setting is unreadable: then nothing is within it).
export function lastBookableDate(now, settings) {
  const weeks = horizonWeeks(settings)
  return weeks ? addDays(now.date, weeks * 7) : null
}

export function isWithinHorizon(date, now, settings) {
  const last = lastBookableDate(now, settings)
  return Boolean(last) && date <= last
}

// First day on which students will see `date` as bookable.
export function firstVisibleDate(date, settings) {
  return addDays(date, -settings.bookingHorizonWeeks * 7)
}

// Why nobody can book an open slot on `date` right now, or null if a student
// of the right level could. The first reason that applies, in this order:
//   "closed"          today, a past day, past the 2-day cutoff, or recorded
//                     as closed
//   "not-school-day"  a weekend, a holiday, or outside the listed school years
//                     (`daysOff`: the live app's list, see dates.js)
//   "same-week"       a day of this week, after the cutoff hour
//   "too-far"         beyond the booking horizon
// Used for what the student sees and for her tooltips (about the day only).
export function dayBookingBlock(date, now, settings, closedDays = {}, daysOff) {
  if (isLocked(date, now, settings, closedDays)) return 'closed'
  if (!isSchoolDayWith(date, daysOff)) return 'not-school-day'
  if (sameWeekClosed(date, now, settings)) return 'same-week'
  if (!isWithinHorizon(date, now, settings)) return 'too-far'
  return null
}

// Why a student of `level` can't book an open slot on `date` right now, or
// null if they can: dayBookingBlock first, then
//   "no-level"        no level (null or missing), or not one of the three
//   "terminale-only"  a Première or Seconde student before the end of the
//                     Toussaint break
// (the database's private.booking_block gives the same answer, see
// test/rule-cases.json). The screens still show Première and Seconde the
// slots before Toussaint, with a message: they use dayBookingBlock.
export function studentBookingBlock(date, now, settings, level, closedDays = {}, daysOff) {
  const day = dayBookingBlock(date, now, settings, closedDays, daysOff)
  if (day) return day
  if (!['terminale', 'premiere', 'seconde'].includes(level)) return 'no-level'
  if (levelBookingBlock(level, now)) return 'terminale-only'
  return null
}

// --- Automatic messages ------------------------------------------------------
// The reminder reaches the student on the morning of the session.
export const REMINDER_TIME = '07:00'
export const reminderMoment = (slot) => ({ date: slot.date, time: REMINDER_TIME })

// « Liste définitive »: day D's list reaches her 5 minutes after D's cutoff
// (13:40 by default), on D − 2, whatever day of the week that is (Monday's on
// Saturday, Tuesday's on Sunday; rule 4). One list per school day.
export const SUMMARY_DELAY_MINUTES = 5

// The summary her preview shows: today's if a school day locks today (before
// or after it is sent), otherwise the next one; null once the listed school
// years hold no more school day (or her hour is unreadable). A recorded
// closure keeps its own list time. In the live app (`daysOff` given), it keeps
// its list even if the day has stopped being a school day since (a closure
// after the cutoff, architecture 8.3).
// -> { dates: ["YYYY-MM-DD"], sentAt: { date, time } }
export function nextSummary(now, settings, closedDays = {}, daysOff) {
  const due = addDays(now.date, CUTOFF_DAYS_BEFORE) // the day that locks today
  const kept = daysOff && recordedClosure(due, now, closedDays)
  if (kept) return { dates: [due], sentAt: kept.listAt }
  const date = nextSchoolDayWith(addDays(now.date, CUTOFF_DAYS_BEFORE - 1), daysOff)
  if (!date) return null
  const recorded = recordedClosure(date, now, closedDays)
  if (recorded) return { dates: [date], sentAt: recorded.listAt }
  const hour = cutoffHour(settings)
  if (!hour) return null
  return { dates: [date], sentAt: { date: lockDay(date), time: addMinutes(hour, SUMMARY_DELAY_MINUTES) } }
}

// --- Who can book: Terminale only until the end of the Toussaint break -----
// From the start of the school year until the end of the Toussaint break
// (school calendar), only Terminale students can book; then Première and
// Seconde too. Checked at the moment of booking. (Nadim, 2026-11-05.)
// -> "terminale-only" when `level` can't book at `now`, otherwise null.
export function levelBookingBlock(level, now) {
  if (level === 'terminale') return null
  const end = toussaintEnd(now.date)
  return end && now.date <= end ? 'terminale-only' : null
}

// The first school day on which every level can book, for the message.
export const openToAllLevelsFrom = (now) => nextSchoolDay(toussaintEnd(now.date))
