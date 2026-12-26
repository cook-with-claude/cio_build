import { CalendarX, Clock, Lock, Mail } from 'lucide-react'
import { useState } from 'react'
import MessageDialog from '@/components/MessageDialog'
import MessageList from '@/components/MessageList'
import WeekView from '@/components/WeekView'
import { dayOffLabelWith, formatLongDate, formatTime, isSchoolDayWith } from '@/lib/dates'
import { reminderMessage, terminaleOnlyNotice } from '@/lib/messages'
import { levelBookingBlock, reminderMoment, weekSlotMinutes } from '@/lib/rules'
import { studentById, upcomingBookingFor } from '@/state/selectors'
import { dayHasAvailableSlot, studentCell, studentDayNote } from './availability'
import BookingDialog from './BookingDialog'
import BookingRulesDisclosure from './BookingRulesDisclosure'
import MyBookingCard from './MyBookingCard'
import StudentCell from './StudentCell'
import TimetableCard from './TimetableCard'
import TimetableImport from './TimetableImport'

// The short line under a day's name (see studentDayNote), and its icon.
const DAY_NOTES = {
  closed: () => 'Réservations closes',
  // Same-week rule: bookable again tomorrow morning, until her hour (Nadim, 2026-12-20).
  // « avant 13h35 » never splits across two lines (non-breaking space).
  'same-week': (settings) => `Réservable demain avant\u00a0${formatTime(settings.cutoffTime)}`,
  'none-available': () => 'Aucun créneau disponible',
  'none-compatible': () => 'Aucun créneau compatible',
}
const DAY_NOTE_ICONS = { closed: Lock, 'same-week': Clock }

// In the demo there is no login: the student side acts as one fake student
// (`studentId`, picked with « Niveau de l’élève (démo) »).
// `phone`: phone layout (see the order below). `weekNav`: on phones, the week
// header (from StudentSide), placed under the student's booking.
export default function StudentView({ state, actions, weekStart, now, studentId, phone = false, weekNav = null }) {
  const { settings } = state
  const student = studentById(state, studentId)
  // Première and Seconde can't book until the end of the Toussaint break:
  // they still see the slots, and this message explains why.
  const levelNotice = levelBookingBlock(student.level, now) ? terminaleOnlyNotice(now) : null
  const [bookingSlot, setBookingSlot] = useState(null) // slot being booked (dialog open)
  const [notice, setNotice] = useState('')
  const [showReminder, setShowReminder] = useState(false)
  // Timetable experiment: "import" | "manual" | "edit" while its dialog is open.
  const [timetableMode, setTimetableMode] = useState(null)

  const upcoming = upcomingBookingFor(state, student.id, now)
  const myMessages = state.messages.filter((m) => m.studentId === student.id)

  // `reason` is only given after the cutoff (late cancellation).
  function cancel(reason) {
    actions.cancelBooking(upcoming.booking.id, now, reason)
    setNotice(
      reason
        ? 'Votre rendez-vous a été annulé. La conseillère d’orientation a été prévenue.'
        : 'Votre rendez-vous a été annulé.',
    )
  }

  const bookingCard = (
    <MyBookingCard
      upcoming={upcoming}
      settings={settings}
      closedDays={state.closedDays}
      now={now}
      notice={notice}
      levelNotice={levelNotice}
      onCancel={cancel}
      onShowReminder={() => setShowReminder(true)}
      phone={phone}
    />
  )

  const timetableCard = (
    <TimetableCard
      timetable={state.timetable}
      weekStart={weekStart}
      onImport={() => setTimetableMode('import')}
      onManual={() => setTimetableMode('manual')}
      onEdit={() => setTimetableMode('edit')}
      onRemove={actions.clearTimetable}
      onWeekType={actions.setWeekType}
      onOnlyCompatible={actions.setOnlyCompatible}
      phone={phone}
    />
  )

  const messageList = (
    <MessageList title="Vos messages" icon={Mail} messages={myMessages} to={student.email} dialogTitle="Message reçu" largeClose />
  )

  const weekView = (
    <WeekView
      key={weekStart}
      weekStart={weekStart}
      today={now.date}
      slotMinutes={weekSlotMinutes(state.slots, weekStart, settings)}
      // Only list what the student can act on; the day note explains empty days.
      isTimeShown={(date, time) => studentCell(state, student.id, now, date, time).status !== 'unavailable'}
      isDayOff={(date) => !isSchoolDayWith(date, state.daysOff)}
      dayOffName={(date) => dayOffLabelWith(date, state.daysOff)}
      hasDot={(date) => dayHasAvailableSlot(state, student.id, now, date)}
      renderDayExtra={(date) => {
        const note = studentDayNote(state, student.id, now, date)
        if (!note) return null
        const Icon = DAY_NOTE_ICONS[note] ?? CalendarX
        return (
          <span className="flex items-center gap-1 text-xs text-muted-foreground">
            <Icon className="size-3 shrink-0" aria-hidden="true" />
            {DAY_NOTES[note](settings)}
          </span>
        )
      }}
      renderCell={(date, time) => {
        const cell = studentCell(state, student.id, now, date, time)
        return (
          <StudentCell
            status={cell.status}
            fits={cell.fits}
            time={time}
            dayLabel={formatLongDate(date)}
            onBook={() => {
              setNotice('')
              setBookingSlot(cell.slot)
            }}
          />
        )
      }}
    />
  )

  return (
    // Fades in when switching to the student side.
    <div className="flex animate-in flex-col gap-4 duration-200 fade-in-0">
      {phone ? (
        // Phone (one hand, between classes): their booking first, then the
        // week, the day and its slots; everything else after, rules folded.
        <>
          {bookingCard}
          {weekNav}
          {weekView}
          {!upcoming && <BookingRulesDisclosure settings={settings} />}
          {timetableCard}
          {messageList}
        </>
      ) : (
        <>
          {bookingCard}
          {timetableCard}
          {messageList}
          {weekView}
        </>
      )}

      {bookingSlot && (
        <BookingDialog
          key={bookingSlot.id}
          slot={bookingSlot}
          student={student}
          settings={settings}
          closedDays={state.closedDays}
          existing={upcoming}
          levelNotice={levelNotice}
          onConfirm={(choice) => actions.bookSlot(bookingSlot.id, student.id, choice, now)}
          onClose={() => setBookingSlot(null)}
        />
      )}

      {timetableMode && (
        <TimetableImport
          mode={timetableMode}
          initial={state.timetable?.days}
          anchor={state.timetable?.anchor}
          today={now.date}
          daysOff={state.daysOff}
          onSave={actions.setTimetable}
          onClose={() => setTimetableMode(null)}
        />
      )}

      {showReminder && upcoming && (
        <MessageDialog
          largeClose
          title="Aperçu du rappel"
          description={`Envoyé automatiquement le ${formatLongDate(reminderMoment(upcoming.slot).date)} à ${formatTime(reminderMoment(upcoming.slot).time)}, le matin du rendez-vous.`}
          message={reminderMessage({ student, slot: upcoming.slot, booking: upcoming.booking })}
          to={student.email}
          onClose={() => setShowReminder(false)}
        />
      )}
    </div>
  )
}
