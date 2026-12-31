import { useState } from 'react'
import { flushSync } from 'react-dom'

// The Monday of the week on screen -> [weekStart, goToWeek, setWeekStart].
// goToWeek slides (below); setWeekStart just switches.
export function useShownWeek(firstWeek) {
  const [weekStart, setWeekStart] = useState(firstWeek)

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

  return [weekStart, goToWeek, setWeekStart]
}
