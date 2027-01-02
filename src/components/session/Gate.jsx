import { useEffect, useRef } from 'react'
import campus from '@/assets/campus.jpg'
import ColourBand from '@/components/ColourBand'
import Logo from '@/components/Logo'

// The large panel over the photo of the school, for every screen without the
// app's header (look approved by Nadim, 2026-12-26: docs/mockups/connexion.html).
// The panel is readable without the photo. Its corners are less round than the
// app's (Nadim, 2027-01-02): --radius sets them for all that is in it.
export default function Gate({ children }) {
  return (
    <div
      className="flex min-h-svh flex-col items-center justify-center bg-secondary bg-cover bg-center px-4 pt-[max(1.25rem,env(safe-area-inset-top))] pb-[max(1.25rem,env(safe-area-inset-bottom))] md:p-8 dark:bg-[#667] dark:bg-blend-multiply"
      style={{ backgroundImage: `url(${campus})` }}
    >
      <main className="relative flex [--radius:0.34rem] w-full max-w-[35rem] flex-col gap-5 overflow-hidden rounded-3xl bg-card px-6 pt-11 pb-7 text-center text-card-foreground shadow-[0_16px_50px_rgb(0_0_0/0.28)] md:gap-6.5 md:px-16 md:pt-15 md:pb-10">
        <ColourBand className="absolute inset-x-0 top-0 h-1.5" />
        <Logo className="mx-auto size-23 md:size-31" />
        {children}
      </main>
    </div>
  )
}

// `takesFocus`: this screen replaces another one, so the keyboard and screen
// readers go to its title.
export function GateText({ title, takesFocus, children }) {
  const heading = useRef(null)
  useEffect(() => {
    if (takesFocus) heading.current.focus({ preventScroll: true })
  }, [takesFocus, title])
  return (
    <div className="flex flex-col gap-2.5 md:gap-3.5">
      <h1
        ref={heading}
        tabIndex={-1}
        className="text-[min(1.75rem,8vw)] leading-[1.2143] font-semibold tracking-[-0.022em] text-balance text-primary outline-none md:text-[2.375rem] md:leading-[1.1579]"
      >
        {title}
      </h1>
      <div className="flex flex-col gap-1.5 text-base leading-6 text-muted-foreground md:text-lg md:leading-[1.6875rem]">{children}</div>
    </div>
  )
}

// The size of the panel's own buttons.
export const GATE_BUTTON = 'h-auto min-h-[54px] w-full rounded-xl px-3.5 text-base whitespace-normal md:min-h-[60px] md:text-lg'
