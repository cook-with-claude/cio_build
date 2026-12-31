import { useEffect, useState } from 'react'
import { Badge } from '@/components/ui/badge'
import { Toaster } from '@/components/ui/sonner'
import { TooltipProvider } from '@/components/ui/tooltip'
import AppHeader from '@/components/AppHeader'
import DemoClock from '@/components/DemoClock'
import DemoLevelSelect from '@/components/DemoLevelSelect'
import DemoSheet from '@/components/DemoSheet'
import RoleSwitch from '@/components/RoleSwitch'
import CounselorSide from '@/components/counselor/CounselorSide'
import StudentSide from '@/components/student/StudentSide'
import { DEMO_STUDENTS } from '@/data/mockData'
import { useDemoStore } from '@/state/useDemoStore'
import { useShownWeek } from '@/state/useShownWeek'
import { useTheme } from '@/state/useTheme'
import { useIsPhone } from '@/lib/useIsPhone'
import { nowInBeirut, startOfWeek } from '@/lib/dates'

// The demo (the live app is LiveApp.jsx): the frame shared by both sides
// (header, demo controls, toasts) and what they have in common: the clock, the
// role, the week shown, the data and the theme.
// What each side shows is in StudentSide.jsx and CounselorSide.jsx.
export default function App() {
  // Demo-only: a simulated { date, time } replaces the real Beirut clock when set.
  const [demoNow, setDemoNow] = useState(null)
  const now = demoNow ?? nowInBeirut()
  const currentWeek = startOfWeek(now.date)

  const [role, setRole] = useState('student')
  // Demo-only: the student side acts as a Terminale, Première or Seconde student.
  const [demoLevel, setDemoLevel] = useState('terminale')
  const studentId = DEMO_STUDENTS[demoLevel]
  const [weekStart, goToWeek, setWeekStart] = useShownWeek(currentWeek)
  const [state, actions] = useDemoStore()
  // Light/dark look: set in the counselor's Réglages, applies to both sides (see theme.js).
  const [theme, setTheme, dark] = useTheme()
  // Counselor side: the "Prochains rendez-vous" window. Kept here, so opening
  // it also reads the clock again.
  const [showUpcoming, setShowUpcoming] = useState(false)

  // When the (demo) clock passes a cutoff, requests still waiting for that day
  // are declined automatically (see declineExpiredRequests). Runs only when
  // the clock moves.
  const { date: nowDate, time: nowTime } = now
  useEffect(() => {
    actions.declineExpiredRequests({ date: nowDate, time: nowTime })
  }, [actions, nowDate, nowTime])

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

  const shared = { state, actions, now, weekStart, currentWeek, onGoToWeek: goToWeek }

  return (
    // A short delay, so tooltips don't flash while the mouse crosses the grid.
    <TooltipProvider delayDuration={300}>
      <div className="min-h-svh">
        <AppHeader
          phone={isPhone}
          badge={<Badge variant="secondary" className="mt-0.5">Démo · données fictives</Badge>}
        >
          {isPhone ? (
            // Phone: the demo-only controls wait behind « Démo ».
            <DemoSheet role={role} onRoleChange={setRole}>
              {demoClock(true)}
            </DemoSheet>
          ) : (
            <RoleSwitch role={role} onChange={setRole} />
          )}
        </AppHeader>

        {/* Extra room at the bottom, so the phone browser's bar (and the
            bounce of pull-to-refresh) never hides the last row, plus the
            iPhone home bar when there is one. */}
        <main className="px-safe mx-auto flex max-w-6xl flex-col gap-4 pt-4 pb-[calc(4rem+env(safe-area-inset-bottom))] md:pt-5 md:pb-8">
          {!isPhone && demoClock(false)}

          {role === 'counselor' ? (
            <CounselorSide
              {...shared}
              showUpcoming={showUpcoming}
              onShowUpcomingChange={setShowUpcoming}
              theme={theme}
              onThemeChange={setTheme}
            />
          ) : (
            <StudentSide {...shared} studentId={studentId} phone={isPhone} />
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
