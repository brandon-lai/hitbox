// The typing test's rules and scoring, kept out of React so they can be tested.
// Scoring follows typing-test convention: a word is five characters; wpm counts the characters of the
// words you ended up with right, plus their spaces; raw counts everything; accuracy counts key presses.
import type { Decoder, WordContext } from "./hitbox/decoder.ts"
import { SPACE, code, codes, text } from "./hitbox/layout.ts"

export interface Key {
  ch: string
  down: number
}

export interface TestWord {
  target: string
  /** The keys still standing in this word, with when each went down. */
  keys: Key[]
  /** What Hitbox put in place of those keys, when it fixed the word. */
  fixed: string | null
  /** Put back with Backspace, so Hitbox leaves it alone from then on. */
  locked: boolean
}

export interface FixRecord {
  word: number
  typed: string
  fixed: string
  target: string
  undone: boolean
}

export interface Test {
  words: TestWord[]
  current: number
  /** The decoder fixing words as you finish them, or null for a run without Hitbox. */
  hitbox: Decoder | null
  presses: number
  correctPresses: number
  fixes: FixRecord[]
  /** The word Hitbox fixed with the last key: one Backspace now puts it back. */
  justFixed: number | null
}

export type TestEvent =
  | { kind: "none" }
  | { kind: "typed" }
  | { kind: "next" }
  | { kind: "back" }
  | { kind: "fixed"; fix: FixRecord }
  | { kind: "undone"; fix: FixRecord }

export interface Score {
  wpm: number
  raw: number
  accuracy: number
  wordsRight: number
  wordsDone: number
  chars: { correct: number; incorrect: number; extra: number; missed: number }
}

export interface RunResult {
  hitbox: boolean
  seconds: number
  score: Score
  /** The same keystrokes scored the other way: Hitbox off for a run with it, on for a run without. */
  other: Score | null
  /** Fixes Hitbox made, or for a run without it, the ones it would have made. */
  fixes: FixRecord[]
}

/** Typing well past the end of a word stops adding letters, as typing tests do. */
const MAX_EXTRA = 10

export const typedText = (w: TestWord) => w.keys.map((k) => k.ch).join("")
export const finalText = (w: TestWord) => w.fixed ?? typedText(w)

export function pickWords(list: readonly string[], n: number, random = Math.random, after?: string): string[] {
  const out: string[] = []
  let previous = after
  while (out.length < n) {
    const w = list[Math.floor(random() * list.length)]
    if (w === previous) continue
    out.push(w)
    previous = w
  }
  return out
}

export function newTest(targets: string[], hitbox: Decoder | null = null): Test {
  return { words: toWords(targets), current: 0, hitbox, presses: 0, correctPresses: 0, fixes: [], justFixed: null }
}

function toWords(targets: string[]): TestWord[] {
  return targets.map((target) => ({ target, keys: [], fixed: null, locked: false }))
}

export function addWords(test: Test, targets: string[]) {
  test.words.push(...toWords(targets))
}

function cased(fixed: string, typed: string): string {
  if (typed.length >= 2 && typed === typed.toUpperCase()) return fixed.toUpperCase()
  if (typed[0] && typed[0] !== typed[0].toLowerCase()) return fixed[0].toUpperCase() + fixed.slice(1)
  return fixed
}

/** The same context the demo and the app give the decoder: the word before, and the letters before it. */
export function context(decoder: Decoder, before: string[], typed: string): WordContext {
  const words = decoder.models.words
  const last = before[before.length - 1]
  let previous = 0
  if (last !== undefined) {
    const c = codes(last.toLowerCase())
    previous = c ? (words.id(c) ?? -1) : -1
  }
  const left: number[] = []
  for (const ch of before.join(" ").slice(-24)) {
    const c = code(ch)
    if (c !== null) left.push(c)
    else if (left[left.length - 1] !== SPACE) left.push(SPACE)
  }
  if (left[left.length - 1] !== SPACE) left.push(SPACE)
  return { previous, left: left.slice(-10), capitalizedMidSentence: last !== undefined && typed[0] !== typed[0]?.toLowerCase() }
}

/** What Hitbox would put in place of these keys at the end of the word, or null to leave it. */
export function decide(decoder: Decoder, keys: Key[], before: string[]): string | null {
  const typed = keys.map((k) => k.ch).join("")
  const cs = codes(typed)
  if (!cs || cs.length === 0) return null
  const fix = decoder.decodeWord(
    cs.map((c, i) => ({ code: c, down: keys[i].down })),
    context(decoder, before, typed),
  )
  return fix ? cased(text(fix.word), typed) : null
}

/** One key press: a character, or a space that finishes the word. */
export function press(test: Test, ch: string, at: number): TestEvent {
  const word = test.words[test.current]
  test.justFixed = null
  if (!word) return { kind: "none" }
  if (ch === " ") {
    if (word.keys.length === 0) return { kind: "none" }
    test.presses++
    if (word.keys.length === word.target.length) test.correctPresses++
    return finishWord(test)
  }
  if (word.keys.length >= word.target.length + MAX_EXTRA) return { kind: "none" }
  test.presses++
  if (ch === word.target[word.keys.length]) test.correctPresses++
  word.keys.push({ ch, down: at })
  return { kind: "typed" }
}

function finishWord(test: Test): TestEvent {
  const i = test.current
  const word = test.words[i]
  word.fixed = null
  test.current++
  if (!test.hitbox || word.locked) return { kind: "next" }
  const typed = typedText(word)
  const fixed = decide(test.hitbox, word.keys, test.words.slice(0, i).map(finalText))
  if (fixed === null) return { kind: "next" }
  word.fixed = fixed
  const fix = { word: i, typed, fixed, target: word.target, undone: false }
  test.fixes.push(fix)
  test.justFixed = i
  return { kind: "fixed", fix }
}

/**
 * Backspace. Inside a word it deletes a letter (or the word, with ⌥ or ⌃). At the start of a word it
 * puts back a fix Hitbox just made, as in the app, or steps back into the previous word if it's wrong.
 */
export function erase(test: Test, wholeWord = false): TestEvent {
  const word = test.words[test.current]
  const justFixed = test.justFixed
  test.justFixed = null
  if (word && word.keys.length > 0) {
    if (wholeWord) word.keys = []
    else word.keys.pop()
    return { kind: "typed" }
  }
  if (test.current === 0) return { kind: "none" }
  const prev = test.words[test.current - 1]
  if (justFixed === test.current - 1 && prev.fixed !== null) {
    const fix = test.fixes.findLast((f) => f.word === justFixed)!
    fix.undone = true
    prev.fixed = null
    prev.locked = true
    test.current--
    return { kind: "undone", fix }
  }
  if (finalText(prev) === prev.target) return { kind: "none" }
  test.current--
  if (prev.fixed !== null) {
    // Editing a word Hitbox got wrong: carry on from what it shows. These keys carry no timing.
    const end = prev.keys[prev.keys.length - 1]?.down ?? 0
    prev.keys = [...prev.fixed].map((ch, j, all) => ({ ch, down: end - (all.length - 1 - j) * 150 }))
    prev.fixed = null
  }
  if (wholeWord) prev.keys = []
  return { kind: "back" }
}

function countChars(chars: Score["chars"], shown: string, target: string, finished: boolean) {
  for (let j = 0; j < Math.max(shown.length, target.length); j++) {
    if (j >= target.length) chars.extra++
    else if (j >= shown.length) chars.missed += finished ? 1 : 0
    else if (shown[j] === target[j]) chars.correct++
    else chars.incorrect++
  }
}

/** Score the run. `finals` replaces what each finished word ended up as, to score it another way. */
export function score(test: Test, seconds: number, finals = test.words.slice(0, test.current).map(finalText)): Score {
  let good = 0
  let all = 0
  let right = 0
  const chars = { correct: 0, incorrect: 0, extra: 0, missed: 0 }
  finals.forEach((shown, i) => {
    const target = test.words[i].target
    all += shown.length + 1
    if (shown === target) {
      right++
      good += target.length + 1
    }
    countChars(chars, shown, target, true)
  })
  const cur = test.words[test.current]
  if (cur && cur.keys.length > 0) {
    const typed = typedText(cur)
    all += typed.length
    if (cur.target.startsWith(typed)) good += typed.length
    countChars(chars, typed, cur.target, false)
  }
  const minutes = seconds / 60
  return {
    wpm: good / 5 / minutes,
    raw: all / 5 / minutes,
    accuracy: test.presses > 0 ? (100 * test.correctPresses) / test.presses : 100,
    wordsRight: right,
    wordsDone: finals.length,
    chars,
  }
}

/**
 * The result of a finished run, with the same keystrokes scored the other way. Two runs differ on
 * their own, so this is the fair comparison: same fingers, same moment, Hitbox on and off.
 */
export function finish(test: Test, seconds: number, decoder: Decoder | null): RunResult {
  const done = test.words.slice(0, test.current)
  const actual = score(test, seconds)
  if (test.hitbox) {
    return { hitbox: true, seconds, score: actual, other: score(test, seconds, done.map(typedText)), fixes: test.fixes }
  }
  if (!decoder) return { hitbox: false, seconds, score: actual, other: null, fixes: [] }
  const finals: string[] = []
  const fixes: FixRecord[] = []
  done.forEach((w, i) => {
    const typed = typedText(w)
    const fixed = decide(decoder, w.keys, finals)
    if (fixed !== null) fixes.push({ word: i, typed, fixed, target: w.target, undone: false })
    finals.push(fixed ?? typed)
  })
  return { hitbox: false, seconds, score: actual, other: score(test, seconds, finals), fixes }
}
