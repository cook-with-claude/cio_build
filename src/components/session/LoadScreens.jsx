import { useEffect, useState } from 'react'
import { LoaderCircle, RotateCw } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { useIsOnline } from '@/lib/useIsOnline'
import { cn } from '@/lib/utils'
import Gate, { GATE_BUTTON, GateText } from './Gate'

const APPEARS_AFTER = 300 // ms: a fast load never flashes a spinner
const LONG_AFTER = 8000

// « Réessayer »: `onRetry` usually reloads the page, so the button stays busy
// for a moment and can't be tapped twice.
function RetryButton({ onRetry, variant = 'default' }) {
  const [busy, setBusy] = useState(false)
  useEffect(() => {
    if (!busy) return
    const timer = setTimeout(() => {
      setBusy(false)
      onRetry()
    }, 600)
    return () => clearTimeout(timer)
  }, [busy, onRetry])
  return (
    // aria-disabled, not disabled: the keyboard stays on it.
    <Button
      variant={variant}
      className={cn(GATE_BUTTON, 'aria-disabled:cursor-default aria-disabled:opacity-60')}
      aria-disabled={busy}
      onClick={() => setBusy(true)}
    >
      {busy ? <LoaderCircle className="animate-spin" aria-hidden="true" /> : <RotateCw aria-hidden="true" />}
      {busy ? 'Nouvel essai…' : 'Réessayer'}
    </Button>
  )
}

// On a shared phone, someone must be able to leave from these screens too.
const SignOutLink = ({ onSignOut }) =>
  onSignOut && (
    <Button variant="link" className="h-11 self-center text-base" onClick={onSignOut}>
      Se déconnecter
    </Button>
  )

// `retriesAlone`: when the network comes back, no tap is needed.
export function OfflineScreen({ takesFocus, retriesAlone, onRetry, onSignOut }) {
  useEffect(() => {
    if (!retriesAlone) return
    window.addEventListener('online', onRetry)
    return () => window.removeEventListener('online', onRetry)
  }, [retriesAlone, onRetry])
  return (
    <Gate>
      <GateText title="Pas de connexion à Internet" takesFocus={takesFocus}>
        <p>Vérifiez le Wi-Fi ou les données mobiles, puis réessayez.</p>
      </GateText>
      <RetryButton onRetry={onRetry} />
      <SignOutLink onSignOut={onSignOut} />
    </Gate>
  )
}

export function UnavailableScreen({ takesFocus, onRetry, onSignOut }) {
  return (
    <Gate>
      <GateText title="L’application est indisponible pour le moment" takesFocus={takesFocus}>
        <p>Réessayez dans quelques minutes.</p>
        <p>En attendant, les élèves peuvent passer au bureau du CIO.</p>
      </GateText>
      <RetryButton onRetry={onRetry} />
      <SignOutLink onSignOut={onSignOut} />
    </Gate>
  )
}

// The first load failed: whose fault? Without a network since then, never the
// app's: when it comes back, load again rather than say « indisponible ».
export function LoadFailedScreen(props) {
  const isOnline = useIsOnline()
  const [wasOffline, setWasOffline] = useState(!isOnline)
  if (!isOnline && !wasOffline) setWasOffline(true)
  return wasOffline ? <OfflineScreen takesFocus retriesAlone {...props} /> : <UnavailableScreen takesFocus {...props} />
}

// `since`: when the wait began (ms), so that several loads in a row are one wait
// on screen.
export function LoadingScreen({ since, onRetry, onSignOut }) {
  const isOnline = useIsOnline()
  const [waited, setWaited] = useState(() => Date.now() - since)
  useEffect(() => {
    const next = [APPEARS_AFTER, LONG_AFTER].find((ms) => ms > waited)
    if (next === undefined) return
    const timer = setTimeout(() => setWaited(Date.now() - since), Math.max(0, next - (Date.now() - since)) + 10)
    return () => clearTimeout(timer)
  }, [since, waited])

  if (!isOnline) return <OfflineScreen takesFocus onRetry={onRetry} onSignOut={onSignOut} />
  const isLong = waited >= LONG_AFTER
  return (
    <Gate>
      <h1 className="sr-only">Rendez-vous d’orientation</h1>
      <p
        role="status"
        className="flex min-h-12 items-center justify-center gap-2 text-base text-muted-foreground"
      >
        {waited >= APPEARS_AFTER && (
          <>
            <LoaderCircle className="size-4 shrink-0 animate-spin" aria-hidden="true" />
            {isLong ? 'Le chargement prend plus de temps que d’habitude…' : 'Chargement…'}
          </>
        )}
      </p>
      {isLong && (
        <>
          <RetryButton variant="outline" onRetry={onRetry} />
          <SignOutLink onSignOut={onSignOut} />
        </>
      )}
    </Gate>
  )
}
