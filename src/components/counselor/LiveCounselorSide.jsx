import ComingNext from '@/components/session/ComingNext'
import LiveFrame from '@/components/session/LiveFrame'
import { nowInBeirut, startOfWeek } from '@/lib/dates'
import { useCounselorStore } from '@/state/useCounselorStore'
import { useShownWeek } from '@/state/useShownWeek'

// The counselor side of the live app. [B] step 1 puts her grid here, in place of
// ComingNext (docs/counselor-screens.md).
export default function LiveCounselorSide({ api, account, name, frame }) {
  const [weekStart] = useShownWeek(() => startOfWeek(nowInBeirut().date))
  const [state] = useCounselorStore(api, weekStart, account)
  return (
    <LiveFrame status={state.status} stale={state.stale} name={name} detail="Conseillère d’orientation" frame={frame}>
      {() => <ComingNext>Connexion réussie. Votre planning s’affichera ici.</ComingNext>}
    </LiveFrame>
  )
}
