import { useEffect } from 'react'
import { CloudOff, WifiOff } from 'lucide-react'
import AppHeader from '@/components/AppHeader'
import { useIsOnline } from '@/lib/useIsOnline'
import AccountMenu from './AccountMenu'
import { LoadFailedScreen, LoadingScreen } from './LoadScreens'
import Note from './Note'

// What a side shows around its own screen: the first load, the header with the
// account menu, and a line when the last reload failed.
//   status, stale  the store's (src/state/liveData.js)
//   frame          from LiveApp: { phone, since, onRetry, onSignOut, onOver, onNoAccess }
//   children       a function, called only once there is something to show
export default function LiveFrame({ status, stale, name, detail, frame, children }) {
  const { phone, since, onRetry, onSignOut, onOver, onNoAccess } = frame
  const isOnline = useIsOnline()
  useEffect(() => {
    if (status === 'signedOut') onOver()
    if (status === 'noAccess') onNoAccess()
  }, [status, onOver, onNoAccess])

  if (status === 'error') return <LoadFailedScreen onRetry={onRetry} onSignOut={onSignOut} />
  if (status !== 'ready') return <LoadingScreen since={since} onRetry={onRetry} onSignOut={onSignOut} />
  return (
    <div className="min-h-svh">
      <AppHeader phone={phone}>
        <AccountMenu name={name} detail={detail} onSignOut={onSignOut} />
      </AppHeader>
      <main className="px-safe mx-auto flex max-w-6xl flex-col gap-4 pt-4 pb-[calc(4rem+env(safe-area-inset-bottom))] md:pt-5 md:pb-8">
        {!isOnline ? (
          <Note icon={WifiOff} title="Pas de connexion à Internet.">
            Les créneaux affichés ne sont peut-être plus à jour.
          </Note>
        ) : (
          stale && <Note icon={CloudOff} title="Ces informations ne sont peut-être plus à jour." />
        )}
        {children()}
      </main>
    </div>
  )
}
