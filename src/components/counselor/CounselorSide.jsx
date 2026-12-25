import WeekNav from '@/components/WeekNav'
import CounselorShortcuts from '@/components/counselor/CounselorShortcuts'
import CounselorView from '@/components/counselor/CounselorView'
import { cutoffSummary, upcomingAppointments } from '@/state/selectors'

// Everything the counselor side shows inside the shared frame (App.jsx): her
// shortcuts, the week header and her screen.
// `onGoToWeek(monday)`: shows another week.
export default function CounselorSide({
  state,
  actions,
  now,
  weekStart,
  currentWeek,
  onGoToWeek,
  showUpcoming,
  onShowUpcomingChange,
  theme,
  onThemeChange,
}) {
  return (
    <>
      <CounselorShortcuts
        upcomingCount={upcomingAppointments(state, now.date).length}
        onShowUpcoming={() => onShowUpcomingChange(true)}
        summary={cutoffSummary(state, now)}
      />
      <WeekNav weekStart={weekStart} currentWeek={currentWeek} onGoToWeek={onGoToWeek} />
      <CounselorView
        state={state}
        actions={actions}
        weekStart={weekStart}
        now={now}
        showUpcoming={showUpcoming}
        onCloseUpcoming={() => onShowUpcomingChange(false)}
        theme={theme}
        onThemeChange={onThemeChange}
      />
    </>
  )
}
