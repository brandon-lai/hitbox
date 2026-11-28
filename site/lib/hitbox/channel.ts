// log P(typed keys | intended word). Mirrors engine/Sources/HitboxCore/Channel.swift.
import { LEFT_HAND, SHARES, areNeighbors } from "./layout.ts"

export interface Keystroke {
  code: number
  down: number
}

export const PARAMS = {
  pSubstitution: 0.012,
  pExtraKey: 0.006,
  pDroppedKey: 0.006,
  pSwappedPair: 0.003,
  fatFingerGapMs: 25,
  doubleHitGapMs: 45,
  timingBoost: 6,
  crossHandSwapBoost: 2,
  doubledLetterDropBoost: 3,
  useTiming: true,
}

export const LOG_MATCH = Math.log(1 - PARAMS.pSubstitution - PARAMS.pExtraKey - PARAMS.pDroppedKey - PARAMS.pSwappedPair)

export function logSubstitution(typed: number, intended: number): number {
  const s = SHARES[intended][typed]
  return s > 0 ? Math.log(PARAMS.pSubstitution * s) : -Infinity
}

export function extraKeyAllowed(keys: Keystroke[], a: number): boolean {
  const c = keys[a].code
  if (a > 0 && (keys[a - 1].code === c || areNeighbors(keys[a - 1].code, c))) return true
  if (a + 1 < keys.length && areNeighbors(keys[a + 1].code, c)) return true
  return false
}

function gap(keys: Keystroke[], a: number): number {
  return a > 0 ? keys[a].down - keys[a - 1].down : Infinity
}

function logExtraKey(keys: Keystroke[], a: number): number {
  if (!extraKeyAllowed(keys, a)) return -Infinity
  const c = keys[a].code
  const g = gap(keys, a)
  let p = PARAMS.pExtraKey * 0.5
  if (a > 0 && keys[a - 1].code === c) {
    if (PARAMS.useTiming && g < PARAMS.doubleHitGapMs) p *= PARAMS.timingBoost
  } else if (PARAMS.useTiming) {
    const next = a + 1 < keys.length ? keys[a + 1].down - keys[a].down : Infinity
    if (Math.min(g, next) < PARAMS.fatFingerGapMs) p *= PARAMS.timingBoost
  }
  return Math.log(p)
}

function logDropped(intended: number[], b: number): number {
  let p = PARAMS.pDroppedKey
  if (b > 0 && intended[b - 1] === intended[b]) p *= PARAMS.doubledLetterDropBoost
  return Math.log(p)
}

function logSwapped(keys: Keystroke[], a: number): number {
  let p = PARAMS.pSwappedPair
  const x = keys[a].code
  const y = keys[a + 1].code
  if (LEFT_HAND[x] !== LEFT_HAND[y]) p *= PARAMS.crossHandSwapBoost
  if (PARAMS.useTiming && keys[a + 1].down - keys[a].down < PARAMS.fatFingerGapMs) p *= PARAMS.timingBoost
  return Math.log(p)
}

export function logLikelihood(keys: Keystroke[], intended: number[]): number {
  const m = keys.length
  const n = intended.length
  if (m === 0 || n === 0) return m === n ? 0 : -Infinity
  const w = n + 1
  const dp = new Array<number>((m + 1) * w).fill(-Infinity)
  dp[0] = 0
  const relax = (i: number, v: number) => {
    if (v > dp[i]) dp[i] = v
  }
  for (let a = 0; a <= m; a++) {
    for (let b = 0; b <= n; b++) {
      const here = dp[a * w + b]
      if (here === -Infinity) continue
      if (a < m && b < n) {
        const k = keys[a].code
        const i = intended[b]
        const step = k === i ? LOG_MATCH : logSubstitution(k, i)
        if (step > -Infinity) relax((a + 1) * w + b + 1, here + step)
        if (a + 1 < m && b + 1 < n && k === intended[b + 1] && keys[a + 1].code === i && k !== i) {
          relax((a + 2) * w + b + 2, here + logSwapped(keys, a))
        }
      }
      if (a < m) {
        const step = logExtraKey(keys, a)
        if (step > -Infinity) relax((a + 1) * w + b, here + step)
      }
      if (b < n) relax(a * w + b + 1, here + logDropped(intended, b))
    }
  }
  return dp[m * w + n]
}
