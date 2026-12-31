// A message with an icon: above the sign-in button, or at the top of the app.
export default function Note({ icon: Icon, title, children }) {
  return (
    <div role="status" className="flex gap-2.5 rounded-xl bg-primary/10 px-3 py-2.5 text-left text-[0.9375rem] leading-[1.375rem]">
      <Icon className="mt-[3px] size-4 shrink-0" aria-hidden="true" />
      <div>
        <p className="font-semibold">{title}</p>
        {children && <p>{children}</p>}
      </div>
    </div>
  )
}
