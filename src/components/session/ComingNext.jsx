// Holds the place of a side's own screen until its section builds it
// (docs/sections.md, [A] and [B] step 1). Never published: a live build is
// refused on Netlify (scripts/data-mode.mjs).
export default function ComingNext({ children }) {
  return <p className="rounded-2xl border border-dashed px-4 py-10 text-center text-muted-foreground">{children}</p>
}
