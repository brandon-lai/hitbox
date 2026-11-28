import { cn } from "@/lib/utils"

/** The Hitbox mark: a key inside its hit area. The dashed ring is drawn in the pencil colour. */
export function KeyMark({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true" className={cn("shrink-0", className)}>
      <rect x="2" y="2" width="20" height="20" rx="6" fill="none" stroke="var(--copy-600)" strokeWidth="1.6" strokeDasharray="3 2.4" />
      <rect x="7" y="7" width="10" height="10" rx="2.5" fill="var(--foreground)" />
    </svg>
  )
}
