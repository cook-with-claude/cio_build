import { useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import '@/index.css'
import LiveApp from '@/LiveApp'
import { createFakeSession, SCREENS } from './fakeSession'

const idInAddress = () => {
  const id = window.location.hash.slice(1)
  return SCREENS.some(([known]) => known === id) ? id : SCREENS[0][0]
}

// The bar at the bottom is not part of the app; `?seul` in the address hides it,
// for screenshots.
export default function Preview() {
  const [shown, setShown] = useState(() => ({ id: idInAddress(), session: createFakeSession(idInAddress()) }))
  function show(id) {
    window.history.replaceState(null, '', `#${id}`)
    setShown({ id, session: createFakeSession(id) })
  }
  useEffect(() => {
    const follow = () => show(idInAddress())
    window.addEventListener('hashchange', follow)
    return () => window.removeEventListener('hashchange', follow)
  }, [])
  return (
    <>
      <LiveApp key={shown.id} session={shown.session} />
      {!window.location.search.includes('seul') && (
        <label className="fixed inset-x-0 bottom-0 z-40 flex items-center gap-2 border-t border-dashed bg-muted px-4 py-2 text-sm">
          Écran
          <select
            className="h-11 min-w-0 flex-1 rounded-lg border bg-card px-2 text-base md:max-w-md"
            value={shown.id}
            onChange={(event) => show(event.target.value)}
          >
            {SCREENS.map(([id, label]) => (
              <option key={id} value={id}>
                {label}
              </option>
            ))}
          </select>
          <button type="button" className="h-11 rounded-lg border bg-card px-3" onClick={() => document.documentElement.classList.toggle('dark')}>
            Clair / sombre
          </button>
        </label>
      )}
    </>
  )
}

createRoot(document.getElementById('root')).render(<Preview />)
