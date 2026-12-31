import { ChevronDown, CircleUserRound, LogOut } from 'lucide-react'
import { DropdownMenu } from 'radix-ui'
import { Button } from '@/components/ui/button'

// Who is signed in, and « Se déconnecter ». `detail`: a class, or her title.
export default function AccountMenu({ name, detail, onSignOut }) {
  return (
    <DropdownMenu.Root modal={false}>
      <DropdownMenu.Trigger asChild>
        <Button
          variant="outline"
          aria-label={`Votre compte : ${name}`}
          className="size-11 shrink-0 rounded-full bg-card p-0 shadow-sm md:w-auto md:max-w-72 md:px-3.5"
        >
          <CircleUserRound className="size-5" aria-hidden="true" />
          <span className="hidden min-w-0 truncate md:block">{name}</span>
          <ChevronDown className="hidden md:block" aria-hidden="true" />
        </Button>
      </DropdownMenu.Trigger>
      <DropdownMenu.Portal>
        <DropdownMenu.Content
          align="end"
          sideOffset={8}
          collisionPadding={16}
          className="z-50 w-66 max-w-[calc(100vw-2rem)] rounded-2xl bg-popover p-1.5 text-sm text-popover-foreground shadow-[0_10px_30px_rgb(0_0_0/0.18)] ring-1 ring-foreground/10 outline-none"
        >
          <DropdownMenu.Label className="mb-1.5 border-b px-2.5 pt-2 pb-2.5">
            <span className="block font-semibold break-words">{name}</span>
            {detail && <span className="block text-muted-foreground">{detail}</span>}
          </DropdownMenu.Label>
          <DropdownMenu.Item
            onSelect={onSignOut}
            className="flex min-h-11 cursor-pointer items-center gap-2.5 rounded-[10px] px-2.5 font-medium outline-none data-highlighted:bg-muted"
          >
            <LogOut className="size-4" aria-hidden="true" />
            Se déconnecter
          </DropdownMenu.Item>
        </DropdownMenu.Content>
      </DropdownMenu.Portal>
    </DropdownMenu.Root>
  )
}
