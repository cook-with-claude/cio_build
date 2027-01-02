import ComingNext from '@/components/session/ComingNext'
import LiveFrame from '@/components/session/LiveFrame'
import { useStudentStore } from '@/state/useStudentStore'

// The student side of the live app: their data from the server. [A] step 1 puts
// the week here, in place of ComingNext: StudentSide still needs what the live
// store doesn't have, and says « annulé » before the server does
// (docs/student-screens.md).
export default function LiveStudentSide({ api, account, name, frame }) {
  const [state] = useStudentStore(api, account)
  return (
    <LiveFrame status={state.status} stale={state.stale} name={name} detail={state.students?.[0].className} frame={frame}>
      {() => <ComingNext>Connexion réussie. Les créneaux s’afficheront ici.</ComingNext>}
    </LiveFrame>
  )
}
