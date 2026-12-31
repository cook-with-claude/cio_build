import { useEffect, useState } from 'react'
import { LoaderCircle, RotateCw } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { useIsOnline } from '@/lib/useIsOnline'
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
    <Button variant={variant} className={GATE_BUTTON} disabled={busy} onClick={() => setBusy(true)}>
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

export function OfflineScreen({ takesFocus, onRetry, onSignOut }) {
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

// The first load failed: whose fault?
export function LoadFailedScreen(props) {
  return useIsOnline() ? <UnavailableScreen {...props} /> : <OfflineScreen {...props} />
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

  if (!isOnline) return <OfflineScreen onRetry={onRetry} onSignOut={onSignOut} />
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
