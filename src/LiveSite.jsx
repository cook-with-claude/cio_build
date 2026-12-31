import LiveApp from './LiveApp.jsx'
import { createLiveSession } from './state/liveSession.js'

// Made once, outside React: StrictMode would make two.
const session = createLiveSession()

export default function LiveSite() {
  return <LiveApp session={session} />
}
