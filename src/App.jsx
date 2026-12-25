import { useEffect, useState } from 'react'
import { flushSync } from 'react-dom'
import { cn } from '@/lib/utils'
import { Badge } from '@/components/ui/badge'
import { Toaster } from '@/components/ui/sonner'
import { TooltipProvider } from '@/components/ui/tooltip'
import DemoClock from '@/components/DemoClock'
import DemoLevelSelect from '@/components/DemoLevelSelect'
import DemoSheet from '@/components/DemoSheet'
import Logo from '@/components/Logo'
import RoleSwitch from '@/components/RoleSwitch'
import WeekNav from '@/components/WeekNav'
import CounselorShortcuts from '@/components/counselor/CounselorShortcuts'
import CounselorView from '@/components/counselor/CounselorView'
import StudentView from '@/components/student/StudentView'
import { nextAvailableSlot, studentWeekNote } from '@/components/student/availability'
import { DEMO_STUDENTS } from '@/data/mockData'
import { cutoffSummary, upcomingAppointments } from '@/state/selectors'
import { useDemoStore } from '@/state/useDemoStore'
import { useTheme } from '@/state/useTheme'
import { useIsPhone } from '@/lib/useIsPhone'
import { addDays, formatLongDate, nowInBeirut, startOfWeek } from '@/lib/dates'

export default function App() {
  // Demo-only: a simulated { date, time } replaces the real Beirut clock when set.
  const [demoNow, setDemoNow] = useState(null)
  const now = demoNow ?? nowInBeirut()
  const today = now.date
  const currentWeek = startOfWeek(today)

  const [role, setRole] = useState('student')
  // Demo-only: the student side acts as a Terminale, Première or Seconde student.
  const [demoLevel, setDemoLevel] = useState('terminale')
  const studentId = DEMO_STUDENTS[demoLevel]
  const [weekStart, setWeekStart] = useState(currentWeek)
  const [state, actions] = useDemoStore()
  // Light/dark look: set in the counselor's Réglages, applies to both sides (see theme.js).
  const [theme, setTheme, dark] = useTheme()
  // Counselor side: the "Prochains rendez-vous" window.
  const [showUpcoming, setShowUpcoming] = useState(false)

  // Once the page is scrolled, the header gets a soft shadow so it reads as
  // floating above the calendar.
  const [scrolled, setScrolled] = useState(false)
  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 4)
    onScroll()
    window.addEventListener('scroll', onScroll, { passive: true })
    return () => window.removeEventListener('scroll', onScroll)
  }, [])

  // Student side: when the shown week has nothing to book, point to the next slot.
  const weekNote = role === 'student' ? studentWeekNote(state, studentId, now, weekStart) : null
  const weekIsEmptyForStudent = weekNote !== null
  const nextSlot = weekIsEmptyForStudent ? nextAvailableSlot(state, now) : undefined

  // When the (demo) clock passes a cutoff, requests still waiting for that day
  // are declined automatically (see declineExpiredRequests). Runs only when
  // the clock moves.
  const { date: nowDate, time: nowTime } = now
  useEffect(() => {
    actions.declineExpiredRequests({ date: nowDate, time: nowTime })
  }, [actions, nowDate, nowTime])

  // Apple experiment: a week change slides in from the side of the arrow
  // pressed and the old week leaves the other way (spatial consistency).
  // View Transitions are built into the browser; without them, it just switches.
  function goToWeek(target) {
    if (target === weekStart) return
    const reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches
    if (!document.startViewTransition || reduce) {
      setWeekStart(target)
      return
    }
    document.documentElement.dataset.weekDir = target > weekStart ? 'next' : 'previous'
    const transition = document.startViewTransition(() => flushSync(() => setWeekStart(target)))
    transition.finished.finally(() => delete document.documentElement.dataset.weekDir)
  }

  // If the screen shows "this week", keep showing it when the demo date moves.
  function changeDemoNow(next) {
    const target = next ?? nowInBeirut()
    if (weekStart === currentWeek) setWeekStart(startOfWeek(target.date))
    setDemoNow(next)
  }

  // Phones get a slimmer layout (header, order of the student side); tablets
  // and computers keep theirs unchanged.
  const isPhone = useIsPhone()

  // Demo-only controls: a dashed panel on computers, inside the « Démo »
  // sheet on phones (`bare`).
  const demoClock = (bare) => (
    <DemoClock now={now} simulated={demoNow !== null} onChange={changeDemoNow} bare={bare}>
      {role === 'student' && <DemoLevelSelect level={demoLevel} onChange={setDemoLevel} />}
    </DemoClock>
  )

  // Student side on a phone: compact week header, placed by StudentView
  // under the student's booking (their booking comes first on a phone).
  const studentPhone = isPhone && role === 'student'
  const weekNav = (
    <WeekNav
      compact={studentPhone}
      weekStart={weekStart}
      isCurrentWeek={weekStart === currentWeek}
      note={
        weekNote === 'none-compatible'
          ? 'Aucun créneau compatible cette semaine'
          : weekNote && 'Aucun créneau disponible cette semaine'
      }
      noteAction={
        weekIsEmptyForStudent && nextSlot
          ? {
              label: `Prochain créneau : ${formatLongDate(nextSlot.date)}`,
              onClick: () => goToWeek(startOfWeek(nextSlot.date)),
            }
          : null
      }
      onPrevious={() => goToWeek(addDays(weekStart, -7))}
      onNext={() => goToWeek(addDays(weekStart, 7))}
      onToday={() => goToWeek(currentWeek)}
    />
  )

  return (
    // A short delay, so tooltips don't flash while the mouse crosses the grid.
    <TooltipProvider delayDuration={300}>
      <div className="min-h-svh">
        {/* Apple experiment: a translucent material; the page scrolls under it.
            Once scrolled, a soft edge fade replaces a hard shadow. */}
        <header className="glass-bar pt-safe sticky top-0 z-20">
          {isPhone ? (
            // Phone: one slim row; the demo-only controls wait behind « Démo ».
            <div className="px-safe flex items-center gap-2.5 py-2">
              <div className="flex size-9 shrink-0 items-center justify-center rounded-[0.7rem] bg-card shadow-sm ring-1 ring-foreground/10">
                <Logo className="size-6" />
              </div>
              <span className="min-w-0 flex-1 truncate text-base font-semibold tracking-[-0.015em]">
                Rendez-vous d’orientation
              </span>
              <DemoSheet role={role} onRoleChange={setRole}>
                {demoClock(true)}
              </DemoSheet>
            </div>
          ) : (
            <div className="px-safe mx-auto flex max-w-6xl flex-wrap items-center justify-between gap-3 py-3">
              <div className="flex items-center gap-3">
                <div className="flex size-10 items-center justify-center rounded-[0.8rem] bg-card shadow-sm ring-1 ring-foreground/10">
                  <Logo className="size-7" />
                </div>
                <div className="flex flex-col">
                  <span className="text-[1.05rem] leading-tight font-semibold tracking-[-0.015em]">Rendez-vous d’orientation</span>
                  <Badge variant="secondary" className="mt-0.5">Démo · données fictives</Badge>
                </div>
              </div>
              <RoleSwitch role={role} onChange={setRole} />
            </div>
          )}
          {/* The four CPF colours, as on the school website. */}
          <div className="grid h-1 grid-cols-4" aria-hidden="true">
            <div className="bg-cpf-blue" />
            <div className="bg-cpf-orange" />
            <div className="bg-cpf-green" />
            <div className="bg-cpf-yellow" />
          </div>
          <div
            aria-hidden="true"
            className={cn(
              'pointer-events-none absolute inset-x-0 top-full h-4 bg-gradient-to-b from-foreground/[0.06] to-transparent opacity-0 transition-opacity duration-300',
              scrolled && 'opacity-100',
            )}
          />
        </header>

        {/* Extra room at the bottom, so the phone browser's bar (and the
            bounce of pull-to-refresh) never hides the last row, plus the
            iPhone home bar when there is one. */}
        <main className="px-safe mx-auto flex max-w-6xl flex-col gap-4 pt-4 pb-[calc(4rem+env(safe-area-inset-bottom))] md:pt-5 md:pb-8">
          {!isPhone && demoClock(false)}

          {role === 'counselor' && (
            <CounselorShortcuts
              upcomingCount={upcomingAppointments(state, today).length}
              onShowUpcoming={() => setShowUpcoming(true)}
              summary={cutoffSummary(state, now)}
            />
          )}

          {!studentPhone && weekNav}

          {role === 'counselor' ? (
            <CounselorView
              state={state}
              actions={actions}
              weekStart={weekStart}
              now={now}
              showUpcoming={showUpcoming}
              onCloseUpcoming={() => setShowUpcoming(false)}
              theme={theme}
              onThemeChange={setTheme}
            />
          ) : (
            // Keyed by student, so switching level starts with a fresh screen.
            // On phones it places the week header itself (after the booking).
            <StudentView
              key={studentId}
              state={state}
              actions={actions}
              weekStart={weekStart}
              now={now}
              studentId={studentId}
              phone={isPhone}
              weekNav={studentPhone ? weekNav : null}
            />
          )}
        </main>
        <Toaster
          position="bottom-center"
          containerAriaLabel="Notifications"
          theme={dark ? 'dark' : 'light'}
          // Phones only (narrow screens): stay above the iPhone home bar.
          mobileOffset={{ bottom: 'calc(16px + env(safe-area-inset-bottom))' }}
        />
      </div>
    </TooltipProvider>
  )
}
