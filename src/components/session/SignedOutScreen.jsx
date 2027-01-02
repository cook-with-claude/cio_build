import { CircleCheck, Clock, LoaderCircle } from 'lucide-react'
import { Button } from '@/components/ui/button'
import Gate, { GATE_BUTTON, GateText } from './Gate'
import GoogleButton from './GoogleButton'
import Note from './Note'
import { OfflineScreen } from './LoadScreens'

const OPENING = (
  <p role="status" className="flex items-center justify-center gap-2 py-3 text-sm text-muted-foreground">
    <LoaderCircle className="size-4 animate-spin" aria-hidden="true" />
    Ouverture de Google…
  </p>
)

// Nobody is signed in. `reason`: see src/state/session.js.
export default function SignedOutScreen({ reason, busy, takesFocus, onSignIn, onDismiss }) {
  // An error can also take the place of a long loading, where « Réessayer » was.
  const google = <GoogleButton busy={busy} replaces={takesFocus || Boolean(reason)} onClick={onSignIn} />

  if (reason === 'offline') return <OfflineScreen takesFocus={takesFocus} retriesAlone onRetry={onDismiss} />

  if (reason === 'notSchool') {
    return (
      <Gate>
        <GateText title="Ce compte n’est pas un compte du CPF" takesFocus={takesFocus}>
          <p>Choisissez votre compte Google du CPF pour continuer.</p>
        </GateText>
        {google}
      </Gate>
    )
  }
  if (reason === 'testers') {
    return (
      <Gate>
        <GateText title="L’application n’est pas encore ouverte" takesFocus={takesFocus}>
          <p>Elle est en cours d’essai. En attendant, les élèves peuvent passer au bureau du CIO.</p>
        </GateText>
        <Button variant="outline" className={GATE_BUTTON} onClick={onDismiss}>
          Utiliser un autre compte
        </Button>
      </Gate>
    )
  }
  if (reason === 'failed') {
    return (
      <Gate>
        <GateText title="La connexion n’a pas abouti" takesFocus={takesFocus}>
          <p>Vous pouvez réessayer.</p>
        </GateText>
        {google}
      </Gate>
    )
  }
  return (
    <Gate>
      {reason === 'left' && (
        <Note icon={CircleCheck} title="Vous avez quitté l’application.">
          Sur un ordinateur partagé, déconnectez-vous aussi de votre compte Google.
        </Note>
      )}
      {reason === 'expired' && (
        <Note icon={Clock} title="Reconnectez-vous pour continuer.">
          Vos rendez-vous sont conservés.
        </Note>
      )}
      <GateText title="Rendez-vous avec la conseillère d’orientation" takesFocus={takesFocus}>
        <p>Connectez-vous avec votre compte Google du CPF.</p>
      </GateText>
      {google}
      <p className="text-sm leading-5 text-muted-foreground md:text-[0.9375rem] md:leading-[1.4375rem]">
        La connexion reste active sur cet appareil. S’il est partagé, déconnectez-vous après usage.
      </p>
      {busy && OPENING}
    </Gate>
  )
}
