import { useEffect, useState } from 'react'
import { cn } from '@/lib/utils'
import ColourBand from '@/components/ColourBand'
import Logo from '@/components/Logo'

// The bar at the top of the app, on both sides: logo, name and the four CPF
// colours. `badge`: under the name, on computers. `children`: at the right end.
export default function AppHeader({ phone, badge, children }) {
  // Once the page is scrolled, the header gets a soft shadow so it reads as
  // floating above the calendar.
  const [scrolled, setScrolled] = useState(false)
  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 4)
    onScroll()
    window.addEventListener('scroll', onScroll, { passive: true })
    return () => window.removeEventListener('scroll', onScroll)
  }, [])

  return (
    // Apple experiment: a translucent material; the page scrolls under it.
    // Once scrolled, a soft edge fade replaces a hard shadow.
    <header className="glass-bar pt-safe sticky top-0 z-20">
      {phone ? (
        // Phone: one slim row.
        <div className="px-safe flex items-center gap-2.5 py-2">
          <div className="flex size-9 shrink-0 items-center justify-center rounded-[0.7rem] bg-card shadow-sm ring-1 ring-foreground/10">
            <Logo className="size-6" />
          </div>
          <span className="min-w-0 flex-1 truncate text-base font-semibold tracking-[-0.015em]">
            Rendez-vous d’orientation
          </span>
          {children}
        </div>
      ) : (
        <div className="px-safe mx-auto flex max-w-6xl flex-wrap items-center justify-between gap-3 py-3">
          <div className="flex items-center gap-3">
            <div className="flex size-10 items-center justify-center rounded-[0.8rem] bg-card shadow-sm ring-1 ring-foreground/10">
              <Logo className="size-7" />
            </div>
            <div className="flex flex-col">
              <span className="text-[1.05rem] leading-tight font-semibold tracking-[-0.015em]">Rendez-vous d’orientation</span>
              {badge}
            </div>
          </div>
          {children}
        </div>
      )}
      <ColourBand className="h-1" />
      <div
        aria-hidden="true"
        className={cn(
          'pointer-events-none absolute inset-x-0 top-full h-4 bg-gradient-to-b from-foreground/[0.06] to-transparent opacity-0 transition-opacity duration-300',
          scrolled && 'opacity-100',
        )}
      />
    </header>
  )
}
