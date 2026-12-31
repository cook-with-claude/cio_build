import { useMemo, useReducer } from 'react'
import { initialBookings, initialSettings, initialSlots, students } from '@/data/mockData'
import { addDays, addMinutes, isSchoolDay } from '@/lib/dates'
import {
  LATE_CANCEL_REASONS,
  acceptedMessage,
  autoDeclinedMessage,
  cancelledByCounselorMessage,
  confirmationMessage,
  lateCancellationNotice,
  movedMessage,
  refusedMessage,
} from '@/lib/messages'
import {
  cancellationKind,
  closuresBeforeHourChange,
  daySlotTimes,
  isLocked,
  lockMoment,
  slotMinutesOn,
} from '@/lib/rules'
import { OTHER_TOPIC, topicError } from '@/lib/topics'
import {
  ACTIVE_BOOKING_STATUSES,
  activeBookingForSlot,
  copiableSlots,
  freeOpenSlots,
  slotsInCell,
  studentById,
  timeOf,
} from './selectors'

// The helpers that read the state live in selectors.js; also given here.
export * from './selectors'

// In-memory state for the demo (resets on reload). Every change goes through
// one of the actions below, so they can later become Supabase queries.
//
// `messages` is a demo-only log of the automatic e-mails a student would
// receive, so the student side can show them. The real app would send the
// e-mail and keep no copy (minimum data, docs/rules.md).
// `notifications` is the same for the counselor (« Vos notifications »).
//
// `timetable` (experiment, docs/edt-import-spec.md) is the demo student's
// timetable once checked: { days, anchor, onlyCompatible } (see
// lib/timetable.js), or null. It stays on the student's device.

let nextId = 1
const newId = (prefix) => `${prefix}-new-${nextId++}`

const updateBooking = (bookings, id, changes) => bookings.map((b) => (b.id === id ? { ...b, ...changes } : b))

// Adds the automatic message for `booking` to the log.
function withMessage(state, { id, booking, at, compose, extra = {} }) {
  const student = studentById(state, booking.studentId)
  const slot = state.slots.find((s) => s.id === booking.slotId)
  const { subject, body } = compose({ student, slot, booking, ...extra })
  const message = { id, studentId: student.id, bookingId: booking.id, subject, body, sentAt: at }
  return { ...state, messages: [...state.messages, message] }
}

// Exported for the tests.
export function reducer(state, action) {
  switch (action.type) {
    // Counselor clicks a cell with a tool ("open" or "protected"):
    // a cell already of that kind is closed again, otherwise it becomes that kind.
    // Cells holding an active booking are never changed here.
    // Cells use the week's own slot length, so they always match her slots.
    // Nothing new can be opened or protected on a holiday (closing still works).
    case 'toggleCell': {
      const { date, start, kind } = action
      const minutes = slotMinutesOn(state.slots, date, state.settings)
      const inCell = slotsInCell(state.slots, date, start, minutes)
      if (inCell.some((s) => activeBookingForSlot(state.bookings, s.id))) return state

      const alreadyThisKind = inCell.length > 0 && inCell.every((s) => s.kind === kind)
      if (!alreadyThisKind && !isSchoolDay(date)) return state
      const end = addMinutes(start, minutes)
      const ids = new Set(inCell.map((s) => s.id))
      const slots = state.slots.filter((s) => !ids.has(s.id))
      if (!alreadyThisKind) {
        slots.push({ id: newId('slot'), date, start, end, kind })
      }
      return { ...state, slots }
    }

    // Counselor opens a whole day in one click: every empty cell becomes open.
    // Protected time and existing slots are left as they are.
    case 'openDay': {
      const { date } = action
      if (!isSchoolDay(date)) return state
      const minutes = slotMinutesOn(state.slots, date, state.settings)
      const added = daySlotTimes(minutes)
        .filter((start) => slotsInCell(state.slots, date, start, minutes).length === 0)
        .map((start) => ({ id: newId('slot'), date, start, end: addMinutes(start, minutes), kind: 'open' }))
      return { ...state, slots: [...state.slots, ...added] }
    }

    // Counselor closes a whole day in one click (e.g. she is away).
    // Booked slots stay: cancelling a booking is a separate, explicit step.
    // Protected time stays too: it is already closed to students.
    case 'closeDay': {
      const ids = new Set(freeOpenSlots(state, action.date).map((s) => s.id))
      return { ...state, slots: state.slots.filter((s) => !ids.has(s.id)) }
    }

    // Counselor copies last week's open and protected slots into this week.
    // Only fills empty time: nothing already set this week is changed, and
    // days before `today` are skipped. The copies share `batchId` in their
    // ids, so the copy can be undone.
    case 'copyPreviousWeek': {
      const added = copiableSlots(state.slots, action.weekStart, action.today, state.daysOff).map((s, i) => ({
        ...s,
        id: `${action.batchId}-${i}`,
        date: addDays(s.date, 7),
      }))
      return { ...state, slots: [...state.slots, ...added] }
    }

    // "Annuler" right after a copy: removes the copied slots, except any a
    // student has booked in the meantime.
    case 'undoCopy': {
      const prefix = `${action.batchId}-`
      const slots = state.slots.filter((s) => !s.id.startsWith(prefix) || activeBookingForSlot(state.bookings, s.id))
      return { ...state, slots }
    }

    // She changes her settings at `at`. Before a new hour applies, the day
    // whose deadline has passed (or passes with the new hour) is recorded as
    // closed, with its list time (closedDays, like update_settings and
    // private.days_closed: a closed day never reopens, rules.js).
    case 'updateSettings': {
      if (!action.at) throw new Error('updateSettings needs the moment (`at`)')
      const settings = { ...state.settings, ...action.changes }
      const closedDays = closuresBeforeHourChange(action.at, state.settings, settings, state.closedDays)
      return { ...state, settings, closedDays }
    }

    // Student saves their checked timetable, and which week type this week is.
    case 'setTimetable':
      return {
        ...state,
        timetable: { days: action.days, anchor: action.anchor, onlyCompatible: state.timetable?.onlyCompatible ?? false },
      }

    // Student corrects which week type a week is (« Changer »).
    case 'setWeekType':
      return state.timetable ? { ...state, timetable: { ...state.timetable, anchor: action.anchor } } : state

    // Student's « Seulement les créneaux compatibles » switch.
    case 'setOnlyCompatible':
      return state.timetable ? { ...state, timetable: { ...state.timetable, onlyCompatible: action.value } } : state

    case 'clearTimetable':
      return { ...state, timetable: null }

    // Student books an open slot. In approval mode it becomes a request.
    // A topic from the student's level is required; « Autre » needs a few
    // words (see lib/topics.js).
    // (The screens check the time and level rules; this only refuses
    // impossible bookings.)
    case 'bookSlot': {
      const { id, messageId, slotId, studentId, topic, topicOther, at } = action
      const slot = state.slots.find((s) => s.id === slotId)
      if (!slot || slot.kind !== 'open' || activeBookingForSlot(state.bookings, slotId)) return state
      if (topicError(topic, topicOther, studentById(state, studentId)?.level)) return state
      const status = state.settings.approvalMode ? 'pending' : 'confirmed'
      const other = topic === OTHER_TOPIC ? topicOther.trim() : null
      const booking = { id, slotId, ...timeOf(slot), studentId, topic, topicOther: other, status, createdAt: at.date }
      const next = { ...state, bookings: [...state.bookings, booking] }
      return withMessage(next, {
        id: messageId,
        booking,
        at,
        compose: confirmationMessage,
        extra: { lock: lockMoment(slot.date, state.settings, state.closedDays) },
      })
    }

    // Student cancels their own booking. The record is kept (status "cancelled").
    // Before the cutoff, the slot reopens for other students. After it, until
    // the session starts, a reason from LATE_CANCEL_REASONS is required: the
    // slot closes (her free time) and she is notified at once.
    case 'studentCancel': {
      const { bookingId, reason, at, notificationId } = action
      const booking = state.bookings.find((b) => b.id === bookingId)
      const slot = state.slots.find((s) => s.id === booking?.slotId)
      if (!slot || !ACTIVE_BOOKING_STATUSES.includes(booking.status)) return state
      const kind = cancellationKind(slot, at, state.settings, state.closedDays)
      if (kind === 'none') return state
      if (kind === 'free') {
        return { ...state, bookings: updateBooking(state.bookings, bookingId, { status: 'cancelled' }) }
      }
      if (!LATE_CANCEL_REASONS.some((r) => r.id === reason)) return state
      const student = studentById(state, booking.studentId)
      // The slot is removed, so the notification keeps its date and times.
      const slotCopy = timeOf(slot)
      const notification = {
        id: notificationId,
        kind: 'lateCancel',
        bookingId,
        studentId: student.id,
        slot: slotCopy,
        reason,
        ...lateCancellationNotice({ student, slot: slotCopy, reason }),
        sentAt: at,
      }
      return {
        ...state,
        bookings: updateBooking(state.bookings, bookingId, { status: 'cancelled', lateReason: reason }),
        slots: state.slots.filter((s) => s.id !== slot.id),
        notifications: [...state.notifications, notification],
      }
    }

    // When a day's cutoff passes, requests she hasn't answered for that day are
    // declined automatically, and each student gets the usual refusal message.
    // Runs whenever the (demo) clock changes.
    case 'declineExpiredRequests': {
      const { at } = action
      let next = state
      for (const booking of state.bookings) {
        const slot = state.slots.find((s) => s.id === booking.slotId)
        if (booking.status !== 'pending' || !slot || !isLocked(slot.date, at, state.settings, state.closedDays)) continue
        const changes = { status: 'refused', autoDeclined: true }
        next = { ...next, bookings: updateBooking(next.bookings, booking.id, changes) }
        next = withMessage(next, {
          id: `msg-auto-${booking.id}`,
          booking: { ...booking, ...changes },
          at,
          compose: autoDeclinedMessage,
        })
      }
      return next
    }

    // Counselor answers a request (approval mode): "confirmed" or "refused".
    case 'answerRequest': {
      const booking = state.bookings.find((b) => b.id === action.bookingId)
      if (booking?.status !== 'pending') return state
      const changed = { ...booking, status: action.status }
      const next = { ...state, bookings: updateBooking(state.bookings, booking.id, { status: action.status }) }
      const compose = action.status === 'confirmed' ? acceptedMessage : refusedMessage
      return withMessage(next, { id: action.messageId, booking: changed, at: action.at, compose })
    }

    // Counselor cancels a booking; optionally closes the slot so nobody else books it.
    case 'counselorCancel': {
      const booking = state.bookings.find((b) => b.id === action.bookingId)
      if (!booking) return state
      let next = { ...state, bookings: updateBooking(state.bookings, booking.id, { status: 'cancelled' }) }
      next = withMessage(next, { id: action.messageId, booking, at: action.at, compose: cancelledByCounselorMessage })
      if (action.closeSlot) next = { ...next, slots: next.slots.filter((s) => s.id !== booking.slotId) }
      return next
    }

    // Counselor moves a booking to another free open slot; the old slot becomes free.
    case 'moveBooking': {
      const booking = state.bookings.find((b) => b.id === action.bookingId)
      const from = state.slots.find((s) => s.id === booking?.slotId)
      const to = state.slots.find((s) => s.id === action.toSlotId)
      if (!booking || !to || to.kind !== 'open' || activeBookingForSlot(state.bookings, to.id)) return state
      const changes = { slotId: to.id, ...timeOf(to) }
      const moved = { ...booking, ...changes }
      const next = { ...state, bookings: updateBooking(state.bookings, booking.id, changes) }
      return withMessage(next, { id: action.messageId, booking: moved, at: action.at, compose: movedMessage, extra: { from, to } })
    }

    default:
      throw new Error(`Unknown action: ${action.type}`)
  }
}

export function useDemoStore() {
  const [state, dispatch] = useReducer(reducer, {
    students,
    slots: initialSlots,
    bookings: initialBookings,
    settings: initialSettings,
    closedDays: {}, // see closuresBeforeHourChange in rules.js
    messages: [],
    notifications: [],
    timetable: null,
  })

  // The same functions on every render (dispatch never changes), so screens
  // and effects can rely on them.
  const actions = useMemo(() => {
    // Actions that send a message return its id, so the screen can preview it.
    // `at` is the (possibly simulated) current moment: { date, time }.
    const withMessageId = (action) => {
      const messageId = newId('msg')
      dispatch({ ...action, messageId })
      return messageId
    }

    return {
      toggleCell: (date, start, kind) => dispatch({ type: 'toggleCell', date, start, kind }),
      openDay: (date) => dispatch({ type: 'openDay', date }),
      closeDay: (date) => dispatch({ type: 'closeDay', date }),
      // Returns the copy's id, to undo it with undoCopy.
      copyPreviousWeek: (weekStart, today) => {
        const batchId = newId('copy')
        dispatch({ type: 'copyPreviousWeek', weekStart, today, batchId })
        return batchId
      },
      undoCopy: (batchId) => dispatch({ type: 'undoCopy', batchId }),
      updateSettings: (changes, at) => dispatch({ type: 'updateSettings', changes, at }),
      // `choice` = { topic, topicOther } (topicOther only with « Autre »).
      bookSlot: (slotId, studentId, { topic, topicOther = null }, at) =>
        withMessageId({ type: 'bookSlot', id: newId('bk'), slotId, studentId, topic, topicOther, at }),
      // `reason` is only needed after the cutoff (a LATE_CANCEL_REASONS id).
      cancelBooking: (bookingId, at, reason) =>
        dispatch({ type: 'studentCancel', bookingId, at, reason, notificationId: newId('notif') }),
      declineExpiredRequests: (at) => dispatch({ type: 'declineExpiredRequests', at }),
      acceptRequest: (bookingId, at) => withMessageId({ type: 'answerRequest', bookingId, status: 'confirmed', at }),
      refuseRequest: (bookingId, at) => withMessageId({ type: 'answerRequest', bookingId, status: 'refused', at }),
      counselorCancel: (bookingId, closeSlot, at) => withMessageId({ type: 'counselorCancel', bookingId, closeSlot, at }),
      moveBooking: (bookingId, toSlotId, at) => withMessageId({ type: 'moveBooking', bookingId, toSlotId, at }),
      // Timetable experiment. `anchor` = { weekStart, type } (lib/timetable.js).
      setTimetable: (days, anchor) => dispatch({ type: 'setTimetable', days, anchor }),
      setWeekType: (anchor) => dispatch({ type: 'setWeekType', anchor }),
      setOnlyCompatible: (value) => dispatch({ type: 'setOnlyCompatible', value }),
      clearTimetable: () => dispatch({ type: 'clearTimetable' }),
    }
  }, [])

  return [state, actions]
}
