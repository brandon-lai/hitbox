// The MacBook US layout and the decoder's alphabet. Mirrors engine/Sources/HitboxCore/Layout.swift.

export const ALPHABET = 27
export const APOSTROPHE = 26
export const SPACE = 27
export const SYMBOLS = 28

export function code(ch: string): number | null {
  const v = ch.codePointAt(0)
  if (v === undefined) return null
  if (v >= 97 && v <= 122) return v - 97
  if (v >= 65 && v <= 90) return v - 65
  if (v === 39 || v === 0x2019) return APOSTROPHE
  return null
}

export function letter(c: number): string {
  return c === APOSTROPHE ? "'" : String.fromCharCode(97 + c)
}

export function codes(word: string): number[] | null {
  const out: number[] = []
  for (const ch of word) {
    const c = code(ch)
    if (c === null) return null
    out.push(c)
  }
  return out
}

export function text(cs: number[]): string {
  return cs.map(letter).join("")
}

export const NEIGHBOR_RADIUS = 1.25
export const SIGMA = 0.5

function buildCenters(): [number, number][] {
  const centers: [number, number][] = Array.from({ length: ALPHABET }, () => [0, 0])
  const row = (letters: string, x0: number, y: number) => {
    ;[...letters].forEach((ch, i) => {
      centers[code(ch)!] = [x0 + i, y]
    })
  }
  row("qwertyuiop", 2.0, 1)
  row("asdfghjkl", 2.25, 2)
  row("zxcvbnm", 2.75, 3)
  centers[APOSTROPHE] = [12.25, 2]
  return centers
}

export const CENTERS = buildCenters()
export const LEFT_HAND: boolean[] = Array.from({ length: ALPHABET }, (_, i) => "qwertasdfgzxcvb".includes(letter(i)))

function buildShares(): { neighbors: number[][]; shares: number[][] } {
  const neighbors: number[][] = Array.from({ length: ALPHABET }, () => [])
  const shares: number[][] = Array.from({ length: ALPHABET }, () => new Array(ALPHABET).fill(0))
  for (let i = 0; i < ALPHABET; i++) {
    const weights: [number, number][] = []
    for (let t = 0; t < ALPHABET; t++) {
      if (t === i) continue
      const dx = CENTERS[i][0] - CENTERS[t][0]
      const dy = CENTERS[i][1] - CENTERS[t][1]
      const dist = Math.sqrt(dx * dx + dy * dy)
      if (dist <= NEIGHBOR_RADIUS) weights.push([t, Math.exp(-(dist * dist) / (2 * SIGMA * SIGMA))])
    }
    let total = 0
    for (const [, w] of weights) total += w
    neighbors[i] = weights.map(([t]) => t)
    for (const [t, w] of weights) shares[i][t] = w / total
  }
  return { neighbors, shares }
}

const built = buildShares()
export const NEIGHBORS = built.neighbors
export const SHARES = built.shares

export function areNeighbors(a: number, b: number): boolean {
  return SHARES[a][b] > 0
}

/** Every key drawn on the demo keyboard, with its legend, centre and width in key pitches. */
export interface KeyCap {
  label: string
  x: number
  y: number
  w: number
  code: number | null
}

export const KEYBOARD: KeyCap[] = (() => {
  const keys: KeyCap[] = []
  const row = (labels: string[], x0: number, y: number) => {
    labels.forEach((l, i) => keys.push({ label: l, x: x0 + i, y, w: 1, code: l.length === 1 ? code(l) : null }))
  }
  row(["`", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "="], 0.5, 0)
  keys.push({ label: "delete", x: 13.75, y: 0, w: 1.5, code: null })
  keys.push({ label: "tab", x: 0.75, y: 1, w: 1.5, code: null })
  row(["q", "w", "e", "r", "t", "y", "u", "i", "o", "p", "[", "]", "\\"], 2.0, 1)
  keys.push({ label: "caps", x: 0.875, y: 2, w: 1.75, code: null })
  row(["a", "s", "d", "f", "g", "h", "j", "k", "l", ";", "'"], 2.25, 2)
  keys.push({ label: "return", x: 13.875, y: 2, w: 1.75, code: null })
  keys.push({ label: "shift", x: 1.125, y: 3, w: 2.25, code: null })
  row(["z", "x", "c", "v", "b", "n", "m", ",", ".", "/"], 2.75, 3)
  keys.push({ label: "shift", x: 13.625, y: 3, w: 2.25, code: null })
  keys.push({ label: "space", x: 7.25, y: 4, w: 5.5, code: null })
  return keys.map((k) => (k.label === "'" ? { ...k, code: APOSTROPHE } : k))
})()
