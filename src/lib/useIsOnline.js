import { useSyncExternalStore } from 'react'

function subscribe(onChange) {
  window.addEventListener('online', onChange)
  window.addEventListener('offline', onChange)
  return () => {
    window.removeEventListener('online', onChange)
    window.removeEventListener('offline', onChange)
  }
}

// false only when the device itself knows it has no network.
export const useIsOnline = () => useSyncExternalStore(subscribe, () => navigator.onLine)
