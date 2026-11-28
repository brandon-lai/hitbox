// The word-end decoder and the per-key hit areas. Mirrors engine/Sources/HitboxCore/Decoder.swift.
import { ALPHABET, NEIGHBORS, areNeighbors } from "./layout.ts"
import { LOG_MATCH, extraKeyAllowed, logLikelihood, logSubstitution, type Keystroke } from "./channel.ts"
import { OFF, WordModel, type DecoderConfig, type Models } from "./model.ts"

export interface WordContext {
  /** Previous word id, 0 at a sentence start, -1 when unknown. */
  previous: number
  left: number[]
  capitalizedMidSentence: boolean
}

export interface WordFix {
  word: number[]
  id: number
  margin: number
  posterior: number
}

export class Decoder {
  models: Models
  config: DecoderConfig
  fixTargets: boolean[]

  constructor(models: Models, config: DecoderConfig) {
    this.models = models
    this.config = config
    const words = models.words
    const n = words.words.length
    const targets = new Array<boolean>(n).fill(false)
    const hasList = words.listed.length === n
    for (let id = 1; id < n; id++) {
      const w = words.words[id]
      const count = words.unigram[id]
      if (w.length === 1 && w[0] !== 0 && w[0] !== 8) continue
      if (count < config.minTargetCount) continue
      const listed = hasList ? words.listed[id] === 1 : false
      targets[id] = listed || count >= config.unlistedTargetCount
    }
    this.fixTargets = targets
  }

  isRealWord(id: number): boolean {
    const words = this.models.words
    return words.listed.length === words.words.length
      ? words.listed[id] === 1 && words.unigram[id] >= this.config.minTargetCount
      : this.fixTargets[id]
  }

  candidates(keys: Keystroke[], maxEdits: number): [number, number][] {
    const m = keys.length
    if (m === 0) return []
    const inf = 1000
    const stride = m + 1
    const maxDepth = m + maxEdits
    const rows = new Array<number>(stride * (maxDepth + 1)).fill(inf)
    const path = new Array<number>(maxDepth + 1).fill(0)
    const extra = keys.map((_, a) => extraKeyAllowed(keys, a))
    rows[0] = 0
    for (let a = 1; a <= m; a++) rows[a] = extra[a - 1] ? Math.min(inf, rows[a - 1] + 1) : inf
    const typed = keys.map((k) => k.code)
    const trie = this.models.words.trie
    const out: [number, number][] = []
    const visit = (node: number, depth: number) => {
      const first = trie.firstChild[node]
      for (let k = first; k < first + trie.childCount[node]; k++) {
        const c = trie.code[k]
        const d = depth + 1
        path[d - 1] = c
        const cur = d * stride
        const prev = (d - 1) * stride
        rows[cur] = rows[prev] + 1
        let rowMin = rows[cur]
        for (let a = 1; a <= m; a++) {
          let best = rows[prev + a] + 1
          if (extra[a - 1]) best = Math.min(best, rows[cur + a - 1] + 1)
          const t = typed[a - 1]
          const sub = t === c ? 0 : areNeighbors(t, c) ? 1 : inf
          best = Math.min(best, rows[prev + a - 1] + sub)
          if (a >= 2 && d >= 2 && t === path[d - 2] && typed[a - 2] === c && t !== c) {
            best = Math.min(best, rows[(d - 2) * stride + a - 2] + 1)
          }
          rows[cur + a] = best
          rowMin = Math.min(rowMin, best)
        }
        const id = trie.wordId[k]
        if (id > 0 && rows[cur + m] <= maxEdits) out.push([id, rows[cur + m]])
        if (rowMin <= maxEdits && d < maxDepth) visit(k, d)
      }
    }
    visit(0, 0)
    return out
  }

  charScore(codes: number[], context: WordContext): number {
    if (this.config.useCharModel) return this.models.chars.logProbability(codes, context.left)
    return (codes.length + 1) * Math.log(1 / 28)
  }

  languageScore(id: number | null, codes: number[], context: WordContext): number {
    if (!this.config.useWordModel) return this.charScore(codes, context)
    if (id !== null) return this.models.words.logProbability(id, context.previous)
    return this.config.oovLogMass + this.charScore(codes, context)
  }

  distantScore(keys: Keystroke[], context: WordContext): number | null {
    const typed = keys.map((k) => k.code)
    const rest = (typed.length - 1) * LOG_MATCH + this.config.distantLogRate
    let best = -Infinity
    const terms: number[] = []
    const w = typed.slice()
    for (let i = 0; i < typed.length; i++) {
      const t = typed[i]
      for (let c = 0; c < 26; c++) {
        if (c === t || areNeighbors(c, t)) continue
        w[i] = c
        const id = this.models.words.id(w)
        if (id !== null && this.fixTargets[id]) {
          const s = rest + this.config.lambda * this.languageScore(id, w, context)
          terms.push(s)
          best = Math.max(best, s)
        }
      }
      w[i] = t
    }
    if (terms.length === 0) return null
    let sum = 0
    for (const s of terms) sum += Math.exp(s - best)
    return best + Math.log(sum)
  }

  /** The word-end pass: a fix only when the best candidate clearly beats what you typed. */
  decodeWord(keys: Keystroke[], context: WordContext): WordFix | null {
    const config = this.config
    if (!config.wordEndEnabled || keys.length < config.minWordLength) return null
    const typed = keys.map((k) => k.code)
    if (!typed.every((c) => c < ALPHABET)) return null
    const words = this.models.words
    const typedId = words.id(typed)
    const realWord = typedId !== null && this.isRealWord(typedId)
    if (realWord && !config.fixRealWords) return null
    const maxEdits = typed.length <= config.shortWordLength ? Math.min(1, config.maxEdits) : config.maxEdits
    const found = this.candidates(keys, maxEdits)
    if (found.length === 0) return null
    const typedScore = logLikelihood(keys, typed) + config.lambda * this.languageScore(typedId, typed, context)
    let bestId = -1
    let bestScore = -Infinity
    let bestEdits = 0
    const scores = [typedScore]
    for (const [id, edits] of found) {
      if (id === typedId || !this.fixTargets[id]) continue
      const codes = words.words[id]
      const s = logLikelihood(keys, codes) + config.lambda * this.languageScore(id, codes, context)
      scores.push(s)
      if (s > bestScore) {
        bestScore = s
        bestId = id
        bestEdits = edits
      }
    }
    if (bestId <= 0) return null
    if (config.unexplainedLogScore > OFF) scores.push(config.unexplainedLogScore + Math.log(typed.length))
    if (config.distantLogRate > OFF) {
      const distant = this.distantScore(keys, context)
      if (distant !== null) scores.push(distant)
    }
    const top = Math.max(...scores)
    let sum = 0
    for (const s of scores) sum += Math.exp(s - top)
    const posterior = Math.exp(bestScore - top) / sum
    let margin = config.wordEndMargin
    if (realWord) margin = Math.max(margin, config.realWordMargin)
    if (context.capitalizedMidSentence) margin += config.capitalizedExtraMargin
    if (bestEdits >= 2) margin += config.twoEditExtraMargin
    if (!(bestScore - typedScore >= margin && posterior >= config.minPosterior)) return null
    return { word: words.words[bestId], id: bestId, margin: bestScore - typedScore, posterior }
  }

  /** P(next letter) under a prefix: vocabulary mass blended with the character model. */
  nextLetterProbabilities(shownPrefix: number[], left: number[]): number[] {
    const p = new Array<number>(ALPHABET).fill(0)
    let wordShare = 0
    const trie = this.models.words.trie
    const node = trie.node(shownPrefix)
    if (this.config.useWordModel && node !== null && trie.mass[node] > 0) {
      const total = trie.mass[node]
      for (let c = 0; c < ALPHABET; c++) {
        const k = trie.child(node, c)
        if (k !== null) p[c] = trie.mass[k] / total
      }
      wordShare = this.config.useCharModel ? 0.7 : 1
    }
    if (this.config.useCharModel && wordShare < 1) {
      const d = this.models.chars.distribution([...left, ...shownPrefix])
      let letters = 0
      for (let c = 0; c < ALPHABET; c++) letters += d[c]
      for (let c = 0; c < ALPHABET; c++) p[c] = wordShare * p[c] + ((1 - wordShare) * d[c]) / Math.max(letters, 1e-12)
    }
    return p
  }

  /**
   * The hit area of one press: how likely the key you hit and each of its neighbours were the key you
   * meant, given the word so far. This is what the demo keyboard draws.
   */
  hitArea(typed: number, shownPrefix: number[], left: number[]): { code: number; p: number }[] {
    const next = this.nextLetterProbabilities(shownPrefix, left)
    const lambda = this.config.keystrokeLambda
    const options = [typed, ...NEIGHBORS[typed]].map((c) => {
      const channel = c === typed ? LOG_MATCH : logSubstitution(typed, c)
      return { code: c, s: channel + lambda * Math.log(Math.max(next[c], 1e-12)) }
    })
    const top = Math.max(...options.map((o) => o.s))
    const sum = options.reduce((acc, o) => acc + Math.exp(o.s - top), 0)
    return options.map((o) => ({ code: o.code, p: Math.exp(o.s - top) / sum }))
  }
}

export { WordModel }
