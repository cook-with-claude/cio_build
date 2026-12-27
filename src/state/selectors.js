// Pure helpers that read the app's state. The screens and the store share them,
// and they never import the fake data: everything comes from `state`, so they
// work the same on the demo store and on the live one (docs/architecture.md, 13).

import { addDays, addMinutes, isSchoolDayWith, timeToMinutes, weekDays } from '@/lib/dates'
import { daySlotTimes, isLocked, nextSummary } from '@/lib/rules'

// Bookings that still hold their slot (cancelled/refused ones free it).
export const ACTIVE_BOOKING_STATUSES = ['confirmed', 'pending']

// Slots of `date` that overlap the cell [start, start + minutes).
export function slotsInCell(slots, date, start, minutes) {
  const end = addMinutes(start, minutes)
  return slots.filter((s) => s.date === date && s.start < end && s.end > start)
}

// A live booking lists every slot it holds (`slotIds`: two for 50 minutes).
export function activeBookingForSlot(bookings, slotId) {
  return bookings.find(
    (b) => ACTIVE_BOOKING_STATUSES.includes(b.status) && (b.slotIds ? b.slotIds.includes(slotId) : b.slotId === slotId),
  )
}

export const studentById = (state, id) => state.students.find((s) => s.id === id)

// Just the date and times of a slot, or of a booking. A booking keeps its own
// copy of its slot's time (`date`, `start`, `end`), so it can still be listed
// after she closes that slot.
export const timeOf = ({ date, start, end }) => ({ date, start, end })

const slotLength = (s) => timeToMinutes(s.end) - timeToMinutes(s.start)

// Last week's slots that "Copier la semaine précédente" would add to the week
// starting `weekStart`: those landing on an empty time of a school day (not a
// holiday), from `today` on.
// If this week already has slots, only those of the same length are copied
// (a prepared week keeps its length, see weekSlotMinutes in rules.js).
export function copiableSlots(slots, weekStart, today, daysOff) {
  const lastWeek = weekDays(addDays(weekStart, -7))
  const thisWeek = weekDays(weekStart)
  const existing = slots.find((s) => thisWeek.includes(s.date))
  return slots.filter((s) => {
    if (!lastWeek.includes(s.date)) return false
    if (existing && slotLength(s) !== slotLength(existing)) return false
    const date = addDays(s.date, 7)
    return date >= today && isSchoolDayWith(date, daysOff) && slotsInCell(slots, date, s.start, timeToMinutes(s.end) - timeToMinutes(s.start)).length === 0
  })
}

// True when "Ouvrir toute la journée" would open at least one cell.
export function dayHasEmptyCell(slots, date, minutes, daysOff) {
  return isSchoolDayWith(date, daysOff) && daySlotTimes(minutes).some((start) => slotsInCell(slots, date, start, minutes).length === 0)
}

// Open slots of `date` that nobody has booked: what "Fermer toute la journée" closes.
export const freeOpenSlots = (state, date) =>
  state.slots.filter((s) => s.date === date && s.kind === 'open' && !activeBookingForSlot(state.bookings, s.id))

export const dayHasFreeOpenSlot = (state, date) => freeOpenSlots(state, date).length > 0

// The student's next booking that still holds a slot, if any: today or later
// in the demo; live, until its session ends. `slot` is the booking's own time
// (both halves of 50 minutes), or its slot's for a booking without a copy.
export function upcomingBookingFor(state, studentId, now) {
  const over = (s) => s.date < now.date || (state.live && s.date === now.date && now.time >= s.end)
  return state.bookings
    .filter((b) => b.studentId === studentId && ACTIVE_BOOKING_STATUSES.includes(b.status))
    .map((b) => ({ booking: b, slot: b.date ? timeOf(b) : state.slots.find((s) => s.id === b.slotId) }))
    .filter(({ slot }) => slot && !over(slot))
    .sort((a, b) => (a.slot.date + a.slot.start).localeCompare(b.slot.date + b.slot.start))[0]
}

// The counselor's confirmed bookings from `today` on, soonest first:
// [{ booking, slot, student }]. Pending requests are listed separately.
// `slot` is the booking's own copy of its time (see timeOf), here and in
// cutoffSummary: { date, start, end }, no id.
export function upcomingAppointments(state, today) {
  return state.bookings
    .filter((b) => b.status === 'confirmed')
    .map((booking) => ({
      booking,
      slot: timeOf(booking),
      student: studentById(state, booking.studentId),
    }))
    .filter(({ slot }) => slot.date >= today)
    .sort((a, b) => (a.slot.date + a.slot.start).localeCompare(b.slot.date + b.slot.start))
}

// What « Liste définitive » contains: today's (or the next one, see
// nextSummary in rules.js). For each day that locks: its confirmed bookings,
// its requests declined automatically (those still pending are declined at
// the cutoff, before the summary is sent) and its late cancellations.
// Live, the server accepts a request still pending at the cutoff instead: it
// is listed as confirmed, and there is no `declined` list.
// -> { sentAt, live, days: [{ date, confirmed, declined, lateCancellations }] },
// (`live: true` only in the live app: summaryMessage then writes the e-mail),
// each list [{ slot, student, … }] sorted by time.
// null once the listed school years hold no more school day.
export function cutoffSummary(state, now) {
  const next = nextSummary(now, state.settings, state.closedDays, state.daysOff)
  if (!next) return null
  const { dates, sentAt } = next
  const byTime = (a, b) => a.slot.start.localeCompare(b.slot.start)
  const onDate = (date, keep) =>
    state.bookings
      .filter((b) => b.date === date && keep(b))
      .map((booking) => ({ booking, slot: timeOf(booking), student: studentById(state, booking.studentId) }))
      .sort(byTime)
  const accepted = (b) =>
    state.live && b.status === 'pending' && isLocked(b.date, now, state.settings, state.closedDays)
  return {
    sentAt,
    ...(state.live && { live: true }),
    days: dates.map((date) => ({
      date,
      confirmed: onDate(date, (b) => b.status === 'confirmed' || accepted(b)).map((line) =>
        accepted(line.booking)
          ? { ...line, booking: { ...line.booking, status: 'confirmed', autoAccepted: true } }
          : line,
      ),
      ...(!state.live && { declined: onDate(date, (b) => b.status === 'pending' || b.autoDeclined) }),
      lateCancellations: state.notifications
        .filter((n) => n.kind === 'lateCancel' && n.slot.date === date)
        .map((n) => ({ slot: n.slot, student: studentById(state, n.studentId), reason: n.reason }))
        .sort(byTime),
    })),
  }
}
