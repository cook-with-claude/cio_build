import { useEffect, useSyncExternalStore } from 'react'

// The snapshot of a createLiveData() engine, running while the screen is
// mounted. Pass the same engine on every render.
export function useLiveData(engine) {
  useEffect(() => {
    engine.start()
    return () => engine.stop()
  }, [engine])
  return useSyncExternalStore(engine.subscribe, engine.getSnapshot, engine.getSnapshot)
}
