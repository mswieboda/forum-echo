import type { ReactNode } from 'react'

export function StatusLine({ active, children }: { active: boolean; children: ReactNode }) {
  return (
    <p className={`flex items-center gap-2 text-sm text-neutral-400 ${active ? 'animate-pulse' : ''}`}>
      {active && (
        <span className="inline-block h-4 w-4 animate-spin rounded-full border-2 border-purple-300 border-t-transparent" />
      )}
      {children}
    </p>
  )
}
