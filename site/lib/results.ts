import results from "@/data/results.json"

export interface VariantResult {
  id: string
  label: string
  mode: string
  words: number
  slips: number
  fixed: number
  missed: number
  wrongOnSlip: number
  wrongOnCorrect: number
  fixedShare: number
  keyShare: number
  wrongPer1000: number
  latencyP50us: number | null
  latencyP99us: number | null
  latencyMaxUs: number | null
}

export const RESULTS = results as unknown as {
  generated: string
  dataset: { name: string; participants: number; sentences: number; alignedSentences: number }
  memoryMB: number
  variants: VariantResult[]
  notRun: { id: string; label: string; reason: string }[]
  shadowCheck: { estimatedCaughtShare: number; estimatedWrongPer1000: number; unconfirmedPer1000: number; truthCaughtShare: number; truthWrongPer1000: number; words: number }
}

export function variant(id: string): VariantResult {
  const v = RESULTS.variants.find((x) => x.id === id)
  if (!v) throw new Error(`No benchmark result for ${id}`)
  return v
}

export const pct = (x: number) => `${Math.round(x * 100)}%`
export const per1000 = (x: number) => x.toFixed(2)
export const words = (n: number) => n.toLocaleString("en-US")

/** How many times more wrong fixes autocorrect makes than Hitbox's careful default, rounded down. */
export function autocorrectRatio(): number {
  return Math.floor(variant("V1").wrongPer1000 / variant("V4").wrongPer1000)
}
