import { cn } from '@/lib/utils'

// The four CPF colours, as on the school website.
export default function ColourBand({ className }) {
  return (
    <div className={cn('grid grid-cols-4', className)} aria-hidden="true">
      <div className="bg-cpf-blue" />
      <div className="bg-cpf-orange" />
      <div className="bg-cpf-green" />
      <div className="bg-cpf-yellow" />
    </div>
  )
}
