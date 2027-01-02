import { useState } from 'react'
import googleG from '@/assets/google-g.png?inline' // also there without a network

// The second tap of a double tap on the screen before (« Se déconnecter ») lands here.
const DEAF_FOR = 500 // ms

// Google's own colours, text and logo, never the app's
// (developers.google.com/identity/branding-guidelines).
// aria-disabled, not disabled: the keyboard stays on it while Google opens.
// `replaces`: this screen has just replaced another one.
export default function GoogleButton({ busy, replaces, onClick }) {
  const [shownAt] = useState(Date.now)
  return (
    <button
      type="button"
      aria-disabled={busy}
      onClick={() => !busy && !(replaces && Date.now() - shownAt < DEAF_FOR) && onClick()}
      className="press flex min-h-[54px] w-full items-center justify-center gap-2.5 rounded-full border border-[#747775] bg-white px-3 font-[Google_Sans,Roboto,Arial,sans-serif] text-base font-medium text-[#1f1f1f] outline-none hover:shadow-[0_1px_3px_rgb(0_0_0/0.25)] focus-visible:ring-3 focus-visible:ring-ring aria-disabled:cursor-default aria-disabled:opacity-60 md:min-h-[60px] md:text-lg dark:border-[#8e918f] dark:bg-[#131314] dark:text-[#e3e3e3]"
    >
      <img src={googleG} alt="" className="size-6" />
      Se connecter avec Google
    </button>
  )
}
