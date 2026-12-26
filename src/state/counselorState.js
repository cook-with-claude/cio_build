// From the server's answers to the state her screens read
// (docs/counselor-screens.md 5). Plain functions, no React.

import { nowInBeirut } from '@/lib/dates'
import { lateCancellationNotice } from '@/lib/messages'
import { cutoffHour } from '@/lib/rules'
import { ACTIVE_BOOKING_STATUSES, timeOf } from './selectors'

const IN_PERSON_NAME = 'Rendez-vous en personne'

const counselorSlot = (s) => ({ id: s.id, date: s.date, start: s.start_time, end: s.end_time, kind: s.kind })

// One booking of counselor_bookings() (or an action's answer), with `slots`
// already converted. She is sent no student account: `studentId` is the
// booking's own id (see counselorStudent).
export function counselorBooking(answer, slots) {
  const { date, start_time: start, end_time: end, status } = answer
  // Every slot the appointment fills (two for 50 minutes); none once it is over.
  const held = ACTIVE_BOOKING_STATUSES.includes(status)
    ? slots.filter((s) => s.date === date && s.start >= start && s.end <= end)
    : []
  return {
    id: answer.id,
    studentId: answer.id,
    source: answer.source,
    date,
    start,
    end,
    slotId: answer.slot_id,
    slotIds: held.map((s) => s.id),
    status,
    topic: answer.topic,
    topicOther: answer.topic_other,
    autoAccepted: answer.auto_accepted,
    longStatus: answer.long_status,
    longReason: answer.long_reason,
    longReasonOther: answer.long_reason_other,
    cancelledBy: answer.cancelled_by,
    lateReason: answer.late_reason,
    cancelledAt: answer.cancelled_at && nowInBeirut(new Date(answer.cancelled_at)),
  }
}

// A meeting given in person has no student: only the name she typed, if any.
const counselorStudent = (answer) =>
  answer.source === 'in_person'
    ? { id: answer.id, name: answer.in_person_name || IN_PERSON_NAME, className: '' }
    : { id: answer.id, name: answer.student_name, className: answer.class_name }

function lateNotice(booking, student) {
  const slot = timeOf(booking)
  const reason = booking.lateReason
  return {
    id: `late-${booking.id}`,
    kind: 'lateCancel',
    bookingId: booking.id,
    studentId: student.id,
    slot,
    reason,
    ...lateCancellationNotice({ student, slot, reason }),
    sentAt: booking.cancelledAt,
  }
}

// `raw` = { settings, slots, bookings, daysOff: { from, to, list } }, each as
// the server sends it. `daysOff` may be missing: the bundled calendar decides.
export function counselorState({ settings, slots: sentSlots, bookings: sentBookings, daysOff }) {
  const slots = sentSlots.map(counselorSlot)
  const students = sentBookings.map(counselorStudent)
  const bookings = sentBookings.map((answer) => counselorBooking(answer, slots))
  // Oldest first (the list on screen shows them the other way round). Sorted on
  // the server's moment: `cancelledAt` only keeps the minute.
  const notifications = sentBookings
    .map((answer, i) => ({ answer, booking: bookings[i], student: students[i] }))
    .filter(({ answer }) => answer.late_reason)
    .sort((a, b) => Date.parse(a.answer.cancelled_at) - Date.parse(b.answer.cancelled_at))
    .map(({ booking, student }) => lateNotice(booking, student))
  return {
    live: true,
    students,
    slots,
    bookings,
    settings: {
      slotMinutes: settings.slot_minutes,
      approvalMode: settings.approval_mode,
      bookingHorizonWeeks: settings.booking_horizon_weeks,
      cutoffTime: cutoffHour({ cutoffTime: settings.cutoff_time }), // « 13:35:00 » -> « 13:35 »
    },
    // Empty until the server says which days have closed (counselor_days,
    // docs/counselor-screens.md 0-A).
    closedDays: {},
    daysOff: daysOff && {
      from: daysOff.from,
      to: daysOff.to,
      labels: Object.fromEntries(daysOff.list.map((d) => [d.date, d.label])),
    },
    notifications,
  }
}
