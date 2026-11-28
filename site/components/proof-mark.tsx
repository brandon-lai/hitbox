import { cn } from "@/lib/utils"

export type SlipKind = "swap" | "insert" | "delete" | "replace"

/** Which of the four slips turns `typed` into `fixed`: the proofreader's mark that corrects it. */
export function slipKind(typed: string, fixed: string): SlipKind {
  if (typed.length > fixed.length) return "delete"
  if (typed.length < fixed.length) return "insert"
  const diff = [...typed].map((c, i) => (c.toLowerCase() === fixed[i]?.toLowerCase() ? -1 : i)).filter((i) => i >= 0)
  if (diff.length === 2 && diff[1] === diff[0] + 1 && typed[diff[0]] === fixed[diff[1]] && typed[diff[1]] === fixed[diff[0]]) return "swap"
  return "replace"
}

/**
 * A proofreader's mark, drawn as an editor would in non-photo blue pencil: transpose, insert (caret),
 * delete (dele) and replace (strike). Decorative: the words beside it say the same thing.
 */
export function ProofMark({ kind, className }: { kind: SlipKind; className?: string }) {
  const common = {
    fill: "none",
    stroke: "currentColor",
    strokeWidth: 2.4,
    strokeLinecap: "round" as const,
    strokeLinejoin: "round" as const,
  }
  return (
    <svg viewBox="0 0 48 28" aria-hidden="true" className={cn("text-mark", className)}>
      {kind === "swap" && <path {...common} d="M5 18c4-10 10-10 19-2s15 8 19-4M5 18l3 4M43 12l-3-4" />}
      {kind === "insert" && <path {...common} d="M14 24l10-17 10 17" />}
      {kind === "delete" && <path {...common} d="M6 20h18c6 0 9-4 9-8s-3-6-6-4-2 8 4 10 9 1 11-2" />}
      {kind === "replace" && <path {...common} d="M8 22L40 6M30 6h10v10" />}
    </svg>
  )
}

export const SLIP_NAMES: Record<SlipKind, string> = {
  swap: "Swapped pair",
  insert: "Dropped key",
  delete: "Extra key",
  replace: "Neighbour key",
}
