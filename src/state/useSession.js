import { useEffect, useSyncExternalStore } from 'react'

// The snapshot of a createSession(), started with the screen.
export function useSession(session) {
  useEffect(() => void session.start(), [session])
  return useSyncExternalStore(session.subscribe, session.getSnapshot, session.getSnapshot)
}
