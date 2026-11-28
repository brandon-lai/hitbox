// Word and character models, read from the blob written by `hitbox-cli export-web`.
// Mirrors engine/Sources/HitboxCore/Models.swift.
import { ALPHABET, SYMBOLS, code as codeOf } from "./layout.ts"

export interface DecoderConfig {
  lambda: number
  wordEndMargin: number
  minPosterior: number
  keystrokeLambda: number
  keystrokeMargin: number
  keystrokeDeadPrefix: number
  maxEdits: number
  shortWordLength: number
  minWordLength: number
  oovLogMass: number
  fixRealWords: boolean
  realWordMargin: number
  minTargetCount: number
  unlistedTargetCount: number
  unexplainedLogScore: number
  distantLogRate: number
  twoEditExtraMargin: number
  capitalizedExtraMargin: number
  revertPenalty: number
  useWordModel: boolean
  useCharModel: boolean
  wordEndEnabled: boolean
  keystrokeEnabled: boolean
}

export const OFF = -1e9

interface Section {
  name: string
  type: "u32" | "u8"
  offset: number
  length: number
}

export class Trie {
  code: number[] = [0]
  firstChild: number[] = [0]
  childCount: number[] = [0]
  wordId: number[] = [-1]
  mass: number[] = []

  constructor(words: number[][], probability: (id: number) => number) {
    interface Node {
      children: Map<number, Node>
      word: number
    }
    const root: Node = { children: new Map(), word: -1 }
    words.forEach((w, id) => {
      if (w.length === 0) return
      let n = root
      for (const c of w) {
        let next = n.children.get(c)
        if (!next) {
          next = { children: new Map(), word: -1 }
          n.children.set(c, next)
        }
        n = next
      }
      n.word = id
    })
    const queue: Node[] = [root]
    for (let head = 0; head < queue.length; head++) {
      const n = queue[head]
      const kids = [...n.children.entries()].sort((a, b) => a[0] - b[0])
      this.firstChild[head] = queue.length
      this.childCount[head] = kids.length
      for (const [c, k] of kids) {
        queue.push(k)
        this.code.push(c)
        this.firstChild.push(0)
        this.childCount.push(0)
        this.wordId.push(k.word)
      }
    }
    // Float32 sums, exactly as the Swift trie keeps them.
    const mass = new Array<number>(queue.length).fill(0)
    for (let i = queue.length - 1; i >= 0; i--) {
      let m = this.wordId[i] >= 0 ? Math.fround(probability(this.wordId[i])) : 0
      const f = this.firstChild[i]
      for (let k = f; k < f + this.childCount[i]; k++) m = Math.fround(m + mass[k])
      mass[i] = m
    }
    this.mass = mass
  }

  child(node: number, c: number): number | null {
    const f = this.firstChild[node]
    for (let k = f; k < f + this.childCount[node]; k++) if (this.code[k] === c) return k
    return null
  }

  node(prefix: number[]): number | null {
    let n = 0
    for (const c of prefix) {
      const next = this.child(n, c)
      if (next === null) return null
      n = next
    }
    return n
  }
}

export class WordModel {
  static DISCOUNT = 0.75
  static SENTENCE_START = 0
  words: number[][]
  strings: string[]
  unigram: Uint32Array
  continuation: Uint32Array
  contextTotal: Uint32Array
  contextFollowers: Uint32Array
  bigramV: Uint32Array
  bigramW: Uint32Array
  bigramCount: Uint32Array
  listed: Uint8Array
  totalContinuation: number
  totalTokens: number
  trie: Trie

  constructor(parts: {
    strings: string[]
    unigram: Uint32Array
    continuation: Uint32Array
    contextTotal: Uint32Array
    contextFollowers: Uint32Array
    bigramV: Uint32Array
    bigramW: Uint32Array
    bigramCount: Uint32Array
    listed: Uint8Array
  }) {
    this.strings = ["", ...parts.strings]
    this.words = this.strings.map((s) => [...s].map((ch) => codeOf(ch)!))
    this.unigram = parts.unigram
    this.continuation = parts.continuation
    this.contextTotal = parts.contextTotal
    this.contextFollowers = parts.contextFollowers
    this.bigramV = parts.bigramV
    this.bigramW = parts.bigramW
    this.bigramCount = parts.bigramCount
    this.listed = parts.listed
    let tc = 0
    for (const c of this.continuation) tc += c
    this.totalContinuation = tc
    let tt = 0
    for (let i = 1; i < this.unigram.length; i++) tt += this.unigram[i]
    this.totalTokens = tt
    this.trie = new Trie(this.words, (id) => this.unigram[id] / tt)
  }

  id(word: number[]): number | null {
    const n = this.trie.node(word)
    if (n === null) return null
    const id = this.trie.wordId[n]
    return id > 0 ? id : null
  }

  bigram(v: number, w: number): number {
    let lo = 0
    let hi = this.bigramV.length
    while (lo < hi) {
      const mid = (lo + hi) >> 1
      const mv = this.bigramV[mid]
      if (mv < v || (mv === v && this.bigramW[mid] < w)) lo = mid + 1
      else hi = mid
    }
    return lo < this.bigramV.length && this.bigramV[lo] === v && this.bigramW[lo] === w ? this.bigramCount[lo] : 0
  }

  continuationProbability(w: number): number {
    return (this.continuation[w] + 0.5) / (this.totalContinuation + 0.5 * this.words.length)
  }

  logProbability(w: number, v: number): number {
    const pc = this.continuationProbability(w)
    if (v < 0) return Math.log(pc)
    const cv = this.contextTotal[v]
    if (!(cv > 0)) return Math.log(pc)
    const cvw = this.bigram(v, w)
    const lambda = (WordModel.DISCOUNT * this.contextFollowers[v]) / cv
    return Math.log(Math.max(cvw - WordModel.DISCOUNT, 0) / cv + lambda * pc)
  }
}

export class CharModel {
  order: number
  keys: Uint32Array
  counts: Uint32Array
  ctxKeys: number[] = []
  ctxTotals: number[] = []
  ctxDistinct: number[] = []

  constructor(order: number, keys: Uint32Array, counts: Uint32Array) {
    this.order = order
    this.keys = keys
    this.counts = counts
    for (let i = 0; i < keys.length; i++) {
      const ctx = keys[i] >>> 5
      const last = this.ctxKeys.length - 1
      if (last >= 0 && this.ctxKeys[last] === ctx) {
        this.ctxTotals[last] += counts[i]
        this.ctxDistinct[last] += 1
      } else {
        this.ctxKeys.push(ctx)
        this.ctxTotals.push(counts[i])
        this.ctxDistinct.push(1)
      }
    }
  }

  static lowerBound(keys: ArrayLike<number>, key: number): number {
    let lo = 0
    let hi = keys.length
    while (lo < hi) {
      const mid = (lo + hi) >> 1
      if (keys[mid] < key) lo = mid + 1
      else hi = mid
    }
    return lo
  }

  distribution(context: number[]): number[] {
    const p = new Array<number>(SYMBOLS).fill(1 / SYMBOLS)
    const maxK = Math.min(this.order - 1, context.length)
    for (let k = 0; k <= maxK; k++) {
      let packed = 0
      for (let j = context.length - k; j < context.length; j++) packed = packed * 32 + context[j]
      const key = k * 1048576 + packed
      const ci = CharModel.lowerBound(this.ctxKeys, key)
      if (ci >= this.ctxKeys.length || this.ctxKeys[ci] !== key) continue
      const total = this.ctxTotals[ci]
      const distinct = this.ctxDistinct[ci]
      const counts = new Array<number>(SYMBOLS).fill(0)
      let i = CharModel.lowerBound(this.keys, key * 32)
      const end = key * 32 + 31
      while (i < this.keys.length && this.keys[i] <= end) {
        counts[this.keys[i] & 31] = this.counts[i]
        i++
      }
      const denom = total + distinct
      for (let s = 0; s < SYMBOLS; s++) p[s] = (counts[s] + distinct * p[s]) / denom
    }
    return p
  }

  logProbability(word: number[], left: number[]): number {
    let ctx = left.slice(Math.max(0, left.length - (this.order - 1)))
    let total = 0
    for (const c of [...word, ALPHABET]) {
      total += Math.log(this.distribution(ctx)[c])
      ctx.push(c)
      if (ctx.length > this.order - 1) ctx = ctx.slice(1)
    }
    return total
  }
}

export interface Models {
  words: WordModel
  chars: CharModel
  presets: Record<string, DecoderConfig>
}

/** Reads the blob: a little-endian u32 header length, a JSON header, then 4-byte-aligned arrays. */
export function parseModels(buffer: ArrayBuffer): Models {
  const view = new DataView(buffer)
  const headerLength = view.getUint32(0, true)
  const header = JSON.parse(new TextDecoder().decode(new Uint8Array(buffer, 4, headerLength))) as {
    charOrder: number
    presets: Record<string, DecoderConfig>
    sections: Section[]
  }
  const base = 4 + headerLength
  const get = (name: string) => header.sections.find((s) => s.name === name)!
  const u32 = (name: string) => {
    const s = get(name)
    return new Uint32Array(buffer.slice(base + s.offset, base + s.offset + s.length))
  }
  const u8 = (name: string) => {
    const s = get(name)
    return new Uint8Array(buffer, base + s.offset, s.length)
  }
  const strings = new TextDecoder().decode(u8("wordsText")).split("\n")
  const words = new WordModel({
    strings,
    unigram: u32("unigram"),
    continuation: u32("continuation"),
    contextTotal: u32("contextTotal"),
    contextFollowers: u32("contextFollowers"),
    bigramV: u32("bigramV"),
    bigramW: u32("bigramW"),
    bigramCount: u32("bigramCount"),
    listed: u8("listed"),
  })
  const chars = new CharModel(header.charOrder, u32("charKey"), u32("charCount"))
  return { words, chars, presets: header.presets }
}
