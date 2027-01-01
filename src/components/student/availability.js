// What the student side shows, computed from the demo state. Shared by the
// student week view and the week title (in App), so both always agree.

import { weekDays } from '@/lib/dates'
import { dayBookingBlock, daySlotTimes, slotMinutesOn } from '@/lib/rules'
import { slotFits } from '@/lib/timetable'
import { activeBookingForSlot, slotsInCell } from '@/state/selectors'

// True when a student could book `slot` right now (the day rules: the
// student's level is checked when they book, see levelBookingBlock, so
// Première and Seconde still see the slots before Toussaint).
const isOpenAndFree = (state, slot) => slot.kind === 'open' && !activeBookingForSlot(state.bookings, slot.id)

function isBookable(state, now, slot) {
  return isOpenAndFree(state, slot) && !dayBookingBlock(slot.date, now, state.settings, state.closedDays, state.daysOff)
}

// Timetable experiment: true / false when the student has given their
// timetable (the slot fits it or not), undefined otherwise. Also undefined
// without an `anchor` (which weeks are Q1 isn't known yet).
export function slotFitsStudent(state, slot) {
  const { timetable } = state
  return timetable?.anchor ? slotFits(timetable.days, timetable.anchor, slot) : undefined
}

const onlyCompatible = (state) => Boolean(state.timetable?.anchor && state.timetable.onlyCompatible)

// Bookable, and not hidden by « Seulement les créneaux compatibles ».
function isListed(state, now, slot) {
  return isBookable(state, now, slot) && !(onlyCompatible(state) && !slotFitsStudent(state, slot))
}

// What the student sees in one cell, and which slot a click would book.
// status: "available" | "unavailable" | "mine-confirmed" | "mine-pending"
// `fits` (available cells only): see slotFitsStudent.
export function studentCell(state, studentId, now, date, time) {
  const inCell = slotsInCell(state.slots, date, time, slotMinutesOn(state.slots, date, state.settings))
  for (const s of inCell) {
    const b = activeBookingForSlot(state.bookings, s.id)
    if (b?.studentId === studentId) {
      return { status: b.status === 'pending' ? 'mine-pending' : 'mine-confirmed' }
    }
  }
  const listed = inCell.find((s) => isListed(state, now, s))
  return listed ? { status: 'available', slot: listed, fits: slotFitsStudent(state, listed) } : { status: 'unavailable' }
}

// The soonest slot a student could book, or undefined.
export function nextAvailableSlot(state, now) {
  return state.slots
    .filter((s) => isListed(state, now, s))
    .sort((a, b) => (a.date + a.start).localeCompare(b.date + b.start))[0]
}

function dayStatuses(state, studentId, now, date) {
  return daySlotTimes(slotMinutesOn(state.slots, date, state.settings)).map(
    (time) => studentCell(state, studentId, now, date, time).status,
  )
}

// The short line under a day's name, or null.
// Built from what the cells show and the public rules. One step further for
// 'same-week': it says the day has a slot the student will see « Disponible »
// tomorrow morning (and saw this morning), so it reveals nothing they can't
// see anyway (docs/rules.md, privacy).
// The live app gets no time for such a day, only `state.freeTomorrow`; just after
// the hour, until the next load, it still has the times of before.
// 'closed': past the day's cutoff. 'same-week': a day of this week after the
// hour with a slot the student could take tomorrow (open, free, and fitting
// their timetable if « Seulement les créneaux compatibles » is on); its
// cutoff is at least a day away, or it would be 'closed', so tomorrow before
// the hour it is bookable. Without such a slot, it reads like any day with
// nothing to book. 'none-compatible': the compatible-only switch hides every
// slot of the day.
export function studentDayNote(state, studentId, now, date) {
  const block = dayBookingBlock(date, now, state.settings, state.closedDays, state.daysOff)
  if (block === 'closed') return block
  if (block === 'same-week') {
    if (state.freeTomorrow?.[date]) return block
    const tomorrow = state.slots.filter((s) => s.date === date && isOpenAndFree(state, s))
    if (tomorrow.some((s) => !(onlyCompatible(state) && !slotFitsStudent(state, s)))) return 'same-week'
    if (tomorrow.length) return 'none-compatible'
  }
  const statuses = dayStatuses(state, studentId, now, date)
  if (statuses.includes('available') || statuses.some((s) => s.startsWith('mine'))) return null
  const hiddenByFilter =
    onlyCompatible(state) && state.slots.some((s) => s.date === date && isBookable(state, now, s))
  return hiddenByFilter ? 'none-compatible' : 'none-available'
}

// True when the student could book at least one slot on `date` (the dot in
// the phone day picker).
export function dayHasAvailableSlot(state, studentId, now, date) {
  return dayStatuses(state, studentId, now, date).includes('available')
}

// True when not a single slot of the week can be booked.
export function weekHasNoAvailableSlot(state, studentId, now, weekStart) {
  return weekDays(weekStart).every((date) => !dayHasAvailableSlot(state, studentId, now, date))
}

// The note under the week's title when nothing can be booked, or null:
// 'none-compatible' only if the compatible-only switch hides a day's slots,
// otherwise 'none-available' (same rule as the day notes).
export function studentWeekNote(state, studentId, now, weekStart) {
  if (!weekHasNoAvailableSlot(state, studentId, now, weekStart)) return null
  const hidden = weekDays(weekStart).some((date) => studentDayNote(state, studentId, now, date) === 'none-compatible')
  return hidden ? 'none-compatible' : 'none-available'
}
