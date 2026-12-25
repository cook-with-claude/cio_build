import WeekNav from '@/components/WeekNav'
import { nextAvailableSlot, studentWeekNote } from '@/components/student/availability'
import StudentView from '@/components/student/StudentView'
import { formatLongDate, startOfWeek } from '@/lib/dates'

// Everything the student side shows inside the shared frame (App.jsx): the
// week header with its note, and the student's screen.
// `phone`: phone layout. `onGoToWeek(monday)`: shows another week.
export default function StudentSide({ state, actions, now, weekStart, currentWeek, onGoToWeek, studentId, phone }) {
  // When the shown week has nothing to book, point to the next slot.
  const weekNote = studentWeekNote(state, studentId, now, weekStart)
  const nextSlot = weekNote !== null ? nextAvailableSlot(state, now) : undefined

  const weekNav = (
    <WeekNav
      compact={phone}
      weekStart={weekStart}
      currentWeek={currentWeek}
      onGoToWeek={onGoToWeek}
      note={
        weekNote === 'none-compatible'
          ? 'Aucun créneau compatible cette semaine'
          : weekNote && 'Aucun créneau disponible cette semaine'
      }
      noteAction={
        nextSlot
          ? {
              label: `Prochain créneau : ${formatLongDate(nextSlot.date)}`,
              onClick: () => onGoToWeek(startOfWeek(nextSlot.date)),
            }
          : null
      }
    />
  )

  return (
    <>
      {!phone && weekNav}
      {/* Keyed by student, so switching level starts with a fresh screen.
          On phones it places the week header itself: their booking comes first. */}
      <StudentView
        key={studentId}
        state={state}
        actions={actions}
        weekStart={weekStart}
        now={now}
        studentId={studentId}
        phone={phone}
        weekNav={phone ? weekNav : null}
      />
    </>
  )
}
