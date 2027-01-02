import { useState } from 'react'
import { Bell, CalendarMinus, CalendarPlus } from 'lucide-react'
import { toast } from 'sonner'
import MessageDialog from '@/components/MessageDialog'
import MessageList from '@/components/MessageList'
import WeekView from '@/components/WeekView'
import { Button } from '@/components/ui/button'
import {
  ACTIVE_BOOKING_STATUSES,
  activeBookingForSlot,
  copiableSlots,
  dayHasEmptyCell,
  dayHasFreeOpenSlot,
  slotsInCell,
  studentById,
  upcomingAppointments,
} from '@/state/selectors'
import {
  addDays,
  dayOffLabelWith,
  formatLongDate,
  formatWeekRange,
  isSchoolDayWith,
  weekDays,
} from '@/lib/dates'
import { bookingBlockHint } from '@/lib/messages'
import { isProtectClick, readShortcut, saveShortcut } from '@/lib/protectShortcut'
import { dayBookingBlock, weekSlotMinutes } from '@/lib/rules'
import { browserStorage } from '@/lib/theme'
import BookingDetailsDialog from './BookingDetailsDialog'
import CounselorCell from './CounselorCell'
import CounselorToolbar from './CounselorToolbar'
import { ignoreRestOfDoubleClick } from '@/lib/doubleClick'
import RequestsCard from './RequestsCard'
import UpcomingDialog from './UpcomingDialog'

// What one cell shows: { status, booking? }.
// status: "closed" | "open" | "protected" | "booked" | "requested"
function cellFor(inCell, bookings) {
  if (inCell.length === 0) return { status: 'closed' }
  for (const s of inCell) {
    const booking = activeBookingForSlot(bookings, s.id)
    if (booking) return { status: booking.status === 'pending' ? 'requested' : 'booked', booking }
  }
  if (inCell.some((s) => s.kind === 'open')) return { status: 'open' }
  return { status: 'protected' }
}

function weekCounts(slots, bookings, weekStart) {
  const days = weekDays(weekStart)
  const counts = { open: 0, booked: 0, protected: 0 }
  for (const s of slots) {
    if (!days.includes(s.date)) continue
    if (s.kind === 'protected') counts.protected++
    else if (activeBookingForSlot(bookings, s.id)) counts.booked++
    else counts.open++
  }
  return counts
}

// A small link-style button under a day's name.
function DayAction({ icon: Icon, label, date, onClick }) {
  return (
    <Button
      variant="link"
      size="sm"
      className="h-auto justify-start gap-1 p-0 text-left text-xs whitespace-normal"
      aria-label={`${label} du ${formatLongDate(date)}`}
      onClick={(event) => {
        // « Ouvrir » takes the place of « Fermer », and the other way round.
        ignoreRestOfDoubleClick(event)
        onClick()
      }}
    >
      <Icon className="size-3" aria-hidden="true" />
      {label}
    </Button>
  )
}

// `showUpcoming` opens the "Prochains rendez-vous" window (its button is in CounselorShortcuts).
export default function CounselorView({
  state,
  actions,
  weekStart,
  now,
  showUpcoming,
  onCloseUpcoming,
  theme,
  onThemeChange,
}) {
  const { slots, bookings, settings, messages, notifications } = state
  const [tool, setTool] = useState('open')
  const [shortcut, setShortcut] = useState(() => readShortcut(browserStorage()))
  const [openBookingId, setOpenBookingId] = useState(null)
  const [shownMessage, setShownMessage] = useState(null) // { messageId, to }

  const today = now.date
  // This week's slot length (a prepared week keeps its own, see rules.js).
  const slotMinutes = weekSlotMinutes(slots, weekStart, settings)
  const openBooking = bookings.find((b) => b.id === openBookingId)

  // Pending requests from today on, soonest first.
  const requests = bookings
    .filter((b) => b.status === 'pending')
    .map((booking) => ({ booking, slot: slots.find((s) => s.id === booking.slotId), student: studentById(state, booking.studentId) }))
    .filter(({ slot }) => slot && slot.date >= today)
    .sort((a, b) => (a.slot.date + a.slot.start).localeCompare(b.slot.date + b.slot.start))

  // One-click answer from the list: confirm with a toast that links to the message sent.
  function answer(booking, student, accept) {
    const messageId = accept ? actions.acceptRequest(booking.id, now) : actions.refuseRequest(booking.id, now)
    toast.success(accept ? 'Demande acceptée' : 'Demande refusée', {
      description: `Un message a été envoyé à ${student.name}.`,
      action: { label: 'Voir le message', onClick: () => setShownMessage({ messageId, to: student.email }) },
    })
  }

  function copyPreviousWeek() {
    const count = copiableSlots(slots, weekStart, today, state.daysOff).length
    const from = formatWeekRange(addDays(weekStart, -7)).toLowerCase()
    if (count === 0) {
      toast.info('Rien à copier', { description: `Aucun créneau à reprendre de la ${from}.` })
      return
    }
    const batchId = actions.copyPreviousWeek(weekStart, today)
    toast.success(`${count} créneau${count > 1 ? 'x' : ''} copié${count > 1 ? 's' : ''}`, {
      description: `Repris de la ${from}. Ce qui était déjà réglé cette semaine n’a pas changé.`,
      action: { label: 'Annuler', onClick: () => actions.undoCopy(batchId) },
    })
  }

  // Booked slots stay open: say so, since she may want to cancel them too.
  function closeDay(date) {
    const kept = bookings.filter(
      (b) => ACTIVE_BOOKING_STATUSES.includes(b.status) && slots.find((s) => s.id === b.slotId)?.date === date,
    ).length
    actions.closeDay(date)
    if (kept > 0) {
      toast.info('Journée fermée', {
        description: `${kept} rendez-vous ${kept > 1 ? 'restent prévus' : 'reste prévu'} ce jour-là. Cliquez dessus pour l’annuler ou le déplacer.`,
      })
    }
  }

  const shown = shownMessage && messages.find((m) => m.id === shownMessage.messageId)

  return (
    // Fades in when switching to the counselor side.
    <div className="flex animate-in flex-col gap-4 duration-200 fade-in-0">
      <MessageList
        title="Vos notifications"
        icon={Bell}
        messages={notifications}
        to="la conseillère d’orientation"
        dialogTitle="Notification"
      />

      <RequestsCard
        requests={requests}
        onAccept={(booking, student) => answer(booking, student, true)}
        onRefuse={(booking, student) => answer(booking, student, false)}
        onOpen={(booking) => setOpenBookingId(booking.id)}
      />

      <CounselorToolbar
        tool={tool}
        onToolChange={setTool}
        counts={weekCounts(slots, bookings, weekStart)}
        settings={settings}
        onSettingsChange={(changes) => actions.updateSettings(changes, now)}
        theme={theme}
        onThemeChange={onThemeChange}
        shortcut={shortcut}
        onShortcutChange={(value) => {
          setShortcut(value)
          saveShortcut(browserStorage(), value)
        }}
        onCopyPreviousWeek={copyPreviousWeek}
      />

      <WeekView
        key={weekStart}
        weekStart={weekStart}
        today={today}
        slotMinutes={slotMinutes}
        showLunch
        alignRows
        // A holiday shows its name instead of the grid, unless a slot was set
        // on it before the calendar said so: then she still sees it to act on it.
        isDayOff={(date) => !isSchoolDayWith(date, state.daysOff) && !slots.some((s) => s.date === date)}
        dayOffName={(date) => dayOffLabelWith(date, state.daysOff)}
        // One link per day, so every header has the same lines: « Fermer » as
        // soon as the day has a free open slot, otherwise « Ouvrir ».
        renderDayExtra={(date) => {
          if (date < today) return null
          if (dayHasFreeOpenSlot(state, date)) {
            return (
              <DayAction icon={CalendarMinus} label="Fermer toute la journée" date={date} onClick={() => closeDay(date)} />
            )
          }
          if (dayHasEmptyCell(slots, date, slotMinutes, state.daysOff)) {
            return (
              <DayAction
                icon={CalendarPlus}
                label="Ouvrir toute la journée"
                date={date}
                onClick={() => actions.openDay(date)}
              />
            )
          }
          return null
        }}
        renderCell={(date, time) => {
          const cell = cellFor(slotsInCell(slots, date, time, slotMinutes), bookings)
          // Open, but students can't book it right now: say why.
          const block = cell.status === 'open' && date >= today && dayBookingBlock(date, now, settings, state.closedDays, state.daysOff)
          return (
            <CounselorCell
              status={cell.status}
              booking={cell.booking}
              student={cell.booking && studentById(state, cell.booking.studentId)}
              tool={tool}
              time={time}
              dayLabel={formatLongDate(date)}
              disabled={date < today}
              blockHint={block ? bookingBlockHint(block, date, settings, state.closedDays) : null}
              onToggle={(event) => actions.toggleCell(date, time, isProtectClick(event, shortcut) ? 'protected' : tool)}
              onOpenBooking={() => setOpenBookingId(cell.booking.id)}
            />
          )
        }}
      />

      {/* Hidden while a booking from the list is open, then shown again. */}
      {showUpcoming && !openBooking && (
        <UpcomingDialog
          appointments={upcomingAppointments(state, today)}
          today={today}
          onOpen={(booking) => setOpenBookingId(booking.id)}
          onClose={onCloseUpcoming}
        />
      )}

      {openBooking && (
        <BookingDetailsDialog
          key={openBooking.id}
          booking={openBooking}
          state={state}
          actions={actions}
          now={now}
          onClose={() => setOpenBookingId(null)}
        />
      )}

      {shown && (
        <MessageDialog message={shown} to={shownMessage.to} onClose={() => setShownMessage(null)} />
      )}
    </div>
  )
}
