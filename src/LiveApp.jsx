import { useCallback, useEffect, useMemo, useState } from 'react'
import { toast } from 'sonner'
import LiveCounselorSide from '@/components/counselor/LiveCounselorSide'
import { LoadFailedScreen, LoadingScreen } from '@/components/session/LoadScreens'
import SignedOutScreen from '@/components/session/SignedOutScreen'
import LiveStudentSide from '@/components/student/LiveStudentSide'
import { Toaster } from '@/components/ui/sonner'
import { TooltipProvider } from '@/components/ui/tooltip'
import { useIsPhone } from '@/lib/useIsPhone'
import { askWho } from '@/state/account'
import { useSession } from '@/state/useSession'
import { useTheme } from '@/state/useTheme'

const SIDES = { student: LiveStudentSide, counselor: LiveCounselorSide }

// A new page: the library keeps a failed renewal in mind for a minute, so asking
// again from the same one could change nothing. Without a network, the browser's
// own error page would replace ours: stay.
const retry = () => navigator.onLine && window.location.reload()

// The live app: who is signed in, then their side. `session`: createSession().
export default function LiveApp({ session }) {
  const { status, reason, busy, account, visit } = useSession(session)
  const [, , dark] = useTheme()
  const [opened] = useState(Date.now)
  // The first screen doesn't take the keyboard; those that replace it do.
  const screen = `${status} ${reason ?? ''}`
  const [last, setLast] = useState({ screen, takesFocus: false })
  if (last.screen !== screen) setLast({ screen, takesFocus: !last.screen.startsWith('starting') })
  useEffect(() => {
    toast.dismiss() // they may name the student before
  }, [status, visit])

  return (
    // A short delay, so tooltips don't flash while the mouse crosses the grid.
    <TooltipProvider delayDuration={300}>
      {status === 'starting' && <LoadingScreen since={opened} onRetry={retry} />}
      {status === 'signedOut' && (
        <SignedOutScreen
          reason={reason}
          busy={busy}
          takesFocus={last.takesFocus}
          onSignIn={session.signIn}
          onDismiss={session.dismiss}
        />
      )}
      {/* A new visit starts from nothing, even with the same account. */}
      {status === 'signedIn' && (
        <SignedIn key={visit} session={session} account={account} visit={visit} opened={visit === 1 && !last.takesFocus ? opened : null} />
      )}
      <Toaster
        position="bottom-center"
        containerAriaLabel="Notifications"
        theme={dark ? 'dark' : 'light'}
        // Phones only (narrow screens): stay above the iPhone home bar.
        mobileOffset={{ bottom: 'calc(16px + env(safe-area-inset-bottom))' }}
      />
    </TooltipProvider>
  )
}

// Nothing of either side is drawn before the server has said which one.
function SignedIn({ session, account, visit, opened }) {
  const phone = useIsPhone()
  const [since, setSince] = useState(() => opened ?? Date.now())
  const [api] = useState(() => session.apiFor({ account, visit }))
  // `round`: goes up when the account has lost its role, to ask again.
  const [round, setRound] = useState(0)
  const [who, setWho] = useState(null) // { round, role, name } or { round, failed }

  useEffect(() => {
    let dropped = false
    askWho(api).then((answer) => {
      if (dropped) return
      if ('over' in answer) session.end(answer.over, visit)
      else setWho({ ...answer, round })
    })
    return () => {
      dropped = true
    }
  }, [api, session, visit, round])

  const frame = useMemo(
    () => ({
      phone,
      since,
      onRetry: retry,
      onSignOut: () => session.end('left', visit),
      onOver: () => session.end('expired', visit),
    }),
    [phone, since, session, visit],
  )
  // Once: an account the server calls a student and refuses as one would turn in
  // circles.
  const onNoAccess = useCallback(() => {
    if (round > 0) return setWho({ round, failed: true })
    setSince(Date.now())
    setRound(1)
  }, [round])

  if (who?.round !== round) return <LoadingScreen since={since} onRetry={retry} onSignOut={frame.onSignOut} />
  if (who.failed) return <LoadFailedScreen onRetry={retry} onSignOut={frame.onSignOut} />
  const Side = SIDES[who.role]
  return <Side key={round} api={api} account={account} name={who.name} frame={{ ...frame, onNoAccess }} />
}
