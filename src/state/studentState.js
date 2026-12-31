// From the server's answers to the state the student's screens read
// (docs/student-screens.md 6, docs/foundation.md 2). Plain functions: the
// store (useStudentStore.js) loads, these convert.
//
// `raw` = { profile, settings, bookable, bookings, daysOff: { from, to, list },
// timetable }: `bookable` is list_bookable_slots()'s answer, `list` is
// list_days_off()'s, the rest as the server sends them.

import { SCHOOL_YEARS } from '../data/schoolCalendar.js'
import { isLocked } from '../lib/rules.js'
import { PERIODS, WEEK_TYPES, WEEKDAYS } from '../lib/timetable.js'
import { ACTIVE_BOOKING_STATUSES } from './selectors.js'

const isActive = (booking) => ACTIVE_BOOKING_STATUSES.includes(booking.status)

// --- Two reads that disagree ------------------------------------------------
// The times and the bookings are asked together but answered apart, so they can
// show two different instants.

const closedDates = (bookable) => new Set(bookable.days.filter((d) => d.reason === 'closed').map((d) => d.date))

// A time marked with a booking that wasn't read (or was read as over).
const isUnknownHold = (time, active) => Boolean(time.booking_id) && !active.some((b) => b.id === time.booking_id)

// A free time inside their own appointment (50 minutes granted in between).
const isInsideOwn = (time, active) =>
  !time.booking_id &&
  active.some((b) => b.date === time.date && b.start_time < time.end_time && b.end_time > time.start_time)

// A time marked with their booking, but outside that booking's own hours (50
// minutes granted, and the booking still read as 25).
const isBeyondOwn = (time, active) =>
  active.some((b) => b.id === time.booking_id && (b.date !== time.date || time.start_time < b.start_time || time.end_time > b.end_time))

// A booking with only some of its times marked. None at all is not a
// disagreement: they just aren't in the list.
function isPartlyMarked(booking, slots) {
  const marked = slots.filter((t) => t.booking_id === booking.id)
  return (
    marked.length > 0 &&
    !(marked.some((t) => t.start_time <= booking.start_time) && marked.some((t) => t.end_time >= booking.end_time))
  )
}

// A time the state must not show: neither free nor surely theirs.
const isDoubtful = (time, active) =>
  isUnknownHold(time, active) || isInsideOwn(time, active) || isBeyondOwn(time, active)

// A request still waiting on a day that already reads closed.
const isLateRequest = (booking, closed) => booking.status === 'pending' && closed.has(booking.date)

// An appointment these settings call closed, on a day the server still held open
// at its own time: she has moved the hour later since they were read. A confirmed
// one too: it would ask the student for a reason to cancel.
function isCutoffOutdated(booking, settings, { now, days }) {
  const day = days.find((d) => d.date === booking.date)
  return (
    Boolean(day) &&
    !['closed', 'holiday'].includes(day.reason) &&
    isLocked(booking.date, { date: now.slice(0, 10), time: now.slice(11, 16) }, { cutoffTime: settings.cutoff_time.slice(0, 5) })
  )
}

// An appointment on a day off: the school closed the day in between, which
// cancels it.
const isOnDayOff = (booking, { days }) => days.some((d) => d.date === booking.date && d.reason === 'holiday')

// True when the loader should ask for the settings, times and bookings once
// more. Still true after that: studentState decides.
export function readsDisagree({ settings, bookable, bookings }) {
  const active = bookings.filter(isActive)
  const closed = closedDates(bookable)
  return (
    bookable.slots.some((t) => isDoubtful(t, active)) ||
    active.some((b) => isPartlyMarked(b, bookable.slots)) ||
    bookings.some((b) => isLateRequest(b, closed)) ||
    active.some((b) => isOnDayOff(b, bookable) || isCutoffOutdated(b, settings, bookable))
  )
}

// --- Bookings -----------------------------------------------------------------

// One booking as the screens read it: a row of my_bookings(), or the answer of
// book_slot / cancel_my_booking. `slotIds`: its times, when known.
export function studentBooking(answer, studentId, slotIds = []) {
  return {
    id: answer.id,
    studentId,
    slotId: slotIds[0] ?? null,
    slotIds,
    date: answer.date,
    start: answer.start_time,
    end: answer.end_time,
    status: answer.status,
    autoAccepted: answer.auto_accepted,
    topic: answer.topic ?? null,
    topicOther: answer.topic_other ?? null,
    longStatus: answer.long_status ?? null,
    longReason: answer.long_reason ?? null,
    longReasonOther: answer.long_reason_other ?? null,
    cancelledBy: answer.cancelled_by ?? null,
    lateReason: answer.late_reason ?? null,
  }
}

// The bookings as the server would answer them at `now` (the twin of
// private.booking_answer): past the cutoff, a request still waiting is accepted
// and a longer time nobody answered is dropped. The same state when nothing changes.
export function settleBookings(state, now) {
  let changed = false
  const bookings = state.bookings.map((b) => {
    const waiting = b.status === 'pending'
    const asked = b.longStatus === 'requested'
    if (!(waiting || asked) || !isLocked(b.date, now, state.settings, state.closedDays)) return b
    changed = true
    return {
      ...b,
      ...(waiting && { status: 'confirmed', autoAccepted: true }),
      // my_bookings() no longer sends the reason either.
      ...(asked && { longStatus: 'dropped', longReason: null, longReasonOther: null }),
    }
  })
  return changed ? { ...state, bookings } : state
}

// --- Timetable ------------------------------------------------------------------
// The server keeps class / no class: true, false, or null (« À vérifier »).

const mapGrid = (value) =>
  Object.fromEntries(
    WEEK_TYPES.map((w) => [
      w,
      Object.fromEntries(
        WEEKDAYS.map((d) => [d, Object.fromEntries(PERIODS.map((p) => [p.start, value(w, d, p)]))]),
      ),
    ]),
  )

// Lunch is always free: left « À vérifier », there is no cell to tap.
export function fromServerWeeks(weeks) {
  return mapGrid((w, d, p) => {
    const busy = weeks[w]?.[d]?.[p.start]
    if (p.lunch || busy === false) return 'free'
    return busy === true ? 'busy' : 'unsure'
  })
}

export function toServerWeeks(days) {
  const server = { busy: true, free: false }
  return mapGrid((w, d, p) => (p.lunch ? false : (server[days[w]?.[d]?.[p.start]] ?? null)))
}

// What a timetable row says, as one text to compare: always in the same order,
// which the database doesn't keep. null without a row.
export const timetableText = (row) =>
  row ? JSON.stringify([row.school_year, toServerWeeks(fromServerWeeks(row.weeks))]) : null

// The school year a timetable must be of: the one running, or in the summer the
// coming one (the database's private.current_school_year).
const schoolYearOn = (date) => SCHOOL_YEARS.find((y) => date <= y.lastDay)?.name

// `anchor`: which week is Q1 isn't known yet. `onlyCompatible` stays on the
// device: the store sets it.
function studentTimetable(row, today) {
  if (!row || row.school_year !== schoolYearOn(today)) return null
  return { days: fromServerWeeks(row.weeks), anchor: null, onlyCompatible: false }
}

// --- The whole state ----------------------------------------------------------

// The list of days off, then what the times say about their own days: they are
// reloaded more often, so a closure added or called off shows at once.
function daysOffLabels(list, days) {
  const labels = Object.fromEntries(list.map((d) => [d.date, d.label]))
  for (const { date, reason, label } of days) {
    if (reason === 'holiday') labels[date] = label
    else delete labels[date]
  }
  return labels
}

export function studentState({ profile, settings, bookable, bookings, daysOff, timetable }, now) {
  const active = bookings.filter(isActive)
  const closed = closedDates(bookable)
  // Closed « since this morning »: a moment worked out from her new hour could
  // be in the future, and the day would read open again.
  const since = { date: now.date, time: '00:00' }
  const times = bookable.slots
    .filter((t) => !isDoubtful(t, active))
    .sort((a, b) => (a.date + a.start_time).localeCompare(b.date + b.start_time))

  const state = {
    live: true,
    students: [
      {
        id: profile.id,
        name: profile.full_name,
        className: profile.class_name,
        level: profile.level,
        classYear: profile.class_year,
      },
    ],
    slots: times.map((t) => ({ id: t.id, date: t.date, start: t.start_time, end: t.end_time, kind: 'open' })),
    bookings: bookings.map((b) => {
      const slotIds = times.filter((t) => t.booking_id === b.id).map((t) => t.id)
      return studentBooking(b, profile.id, slotIds)
    }),
    settings: {
      slotMinutes: settings.slot_minutes,
      cutoffTime: settings.cutoff_time.slice(0, 5),
      approvalMode: settings.approval_mode,
      bookingHorizonWeeks: settings.booking_horizon_weeks,
      // Not a setting in the database: always the rule there.
      oneUpcomingBookingPerStudent: true,
    },
    closedDays: Object.fromEntries([...closed].map((date) => [date, { closedAt: since, listAt: since }])),
    daysOff: { from: daysOff.from, to: daysOff.to, labels: daysOffLabels(daysOff.list, bookable.days) },
    freeTomorrow: Object.fromEntries(bookable.days.filter((d) => d.free_tomorrow).map((d) => [d.date, true])),
    timetable: studentTimetable(timetable, now.date),
    notifications: [],
  }
  return settleBookings(state, now)
}
