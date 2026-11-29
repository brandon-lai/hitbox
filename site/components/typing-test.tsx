"use client"

import { memo, useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react"
import { RotateCcw } from "lucide-react"
import { Decoder } from "@/lib/hitbox/decoder.ts"
import type { Models } from "@/lib/hitbox/model.ts"
import { loadModels } from "@/lib/hitbox/load.ts"
import { TEST_WORDS } from "@/lib/test-words.ts"
import {
  addWords,
  erase,
  finish,
  newTest,
  pickWords,
  press,
  typedText,
  finalText,
  type FixRecord,
  type RunResult,
  type Score,
  type Test,
  type TestEvent,
} from "@/lib/typing-test.ts"
import { Button } from "@/components/ui/button"
import { ToggleGroup, ToggleGroupItem } from "@/components/ui/toggle-group"
import { ProofMark, slipKind } from "@/components/proof-mark"
import { cn } from "@/lib/utils"

type Phase = "ready" | "running" | "done"
type Runs = { off?: RunResult; on?: RunResult }
/** What the words look like right now: the test itself lives in a ref, for the key handlers. */
type View = { current: number; words: { target: string; shown: string; fixed: boolean; done: boolean }[] }

const LENGTHS = [15, 30, 60]
/** Words kept in the page past the caret: enough for the lines you can see. */
const AHEAD = 50

function snapshot(t: Test): View {
  const last = Math.min(t.words.length, t.current + AHEAD)
  return {
    current: t.current,
    words: t.words.slice(0, last).map((w, i) => ({
      target: w.target,
      shown: i < t.current ? finalText(w) : typedText(w),
      fixed: i < t.current && w.fixed !== null,
      done: i < t.current,
    })),
  }
}

/** A fixed seed for the first test, so the server and the browser draw the same words. */
function seeded(seed: number) {
  return () => {
    seed = (seed + 0x6d2b79f5) | 0
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}

const Word = memo(function Word(props: { index: number; target: string; shown: string; fixed: boolean; done: boolean }) {
  const { index, target, shown, fixed, done } = props
  const letters = []
  for (let j = 0; j < Math.max(target.length, shown.length); j++) {
    const state =
      j >= target.length ? "extra" : j >= shown.length ? (done ? "missed" : undefined) : shown[j] === target[j] ? "ok" : "bad"
    letters.push(
      <span key={j} className="tt-l" data-l="" data-s={state}>
        {j < target.length ? target[j] : shown[j]}
      </span>,
    )
  }
  return (
    <span className="tt-word" data-i={index} data-fixed={fixed ? "" : undefined}>
      {letters}
    </span>
  )
})

const round = (n: number) => Math.round(n)
const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`

export function TypingTest() {
  const [models, setModels] = useState<Models | null>(null)
  const [failed, setFailed] = useState(false)
  const [withHitbox, setWithHitbox] = useState(false)
  const [seconds, setSeconds] = useState(30)
  const [phase, setPhase] = useState<Phase>("ready")
  const [remaining, setRemaining] = useState(30)
  const [result, setResult] = useState<RunResult | null>(null)
  const [runs, setRuns] = useState<Runs>({})
  const [focused, setFocused] = useState(false)
  const [status, setStatus] = useState("")
  const [initial] = useState(() => newTest(pickWords(TEST_WORDS, 120, seeded(7))))
  const [view, setView] = useState(() => snapshot(initial))

  const test = useRef<Test>(initial)
  const phaseRef = useRef<Phase>("ready")
  const startedAt = useRef(0)
  const clock = useRef<number | null>(null)
  const input = useRef<HTMLInputElement>(null)
  const box = useRef<HTMLDivElement>(null)
  const lines = useRef<HTMLDivElement>(null)
  const caret = useRef<HTMLSpanElement>(null)
  const heading = useRef<HTMLHeadingElement>(null)

  const decoder = useMemo(() => (models ? new Decoder(models, models.presets.careful) : null), [models])
  const decoderRef = useRef<Decoder | null>(null)
  useEffect(() => {
    decoderRef.current = decoder
  }, [decoder])

  const stopClock = () => {
    if (clock.current !== null) window.clearInterval(clock.current)
    clock.current = null
  }

  useEffect(() => {
    loadModels().then(setModels, () => setFailed(true))
    // Start where typing tests start, in the words, but only with a mouse or trackpad: a phone would
    // throw its keyboard up over the page.
    if (window.matchMedia("(pointer: fine)").matches) input.current?.focus({ preventScroll: true })
    return stopClock
  }, [])

  /** Put the caret after the last letter typed, and scroll finished lines away, keeping one above. */
  const place = useCallback(() => {
    const root = lines.current
    const bar = caret.current
    const t = test.current
    if (!root || !bar) return
    const word = root.querySelector<HTMLElement>(`[data-i="${t.current}"]`)
    if (!word) return
    const letters = word.querySelectorAll<HTMLElement>("[data-l]")
    const n = Math.min(t.words[t.current].keys.length, letters.length)
    const base = root.getBoundingClientRect()
    const r = letters[Math.max(0, n - 1)].getBoundingClientRect()
    bar.style.translate = `${(n === 0 ? r.left : r.right) - base.left}px ${r.top - base.top}px`
    bar.style.height = `${r.height}px`
    const lineHeight = word.offsetHeight
    const line = lineHeight > 0 ? Math.round(word.offsetTop / lineHeight) : 0
    root.style.translate = `0 ${-Math.max(0, line - 1) * lineHeight}px`
  }, [])

  useLayoutEffect(() => {
    place()
  })

  useEffect(() => {
    const el = box.current
    if (!el) return
    const observer = new ResizeObserver(place)
    observer.observe(el)
    document.fonts?.ready.then(place)
    return () => observer.disconnect()
  }, [place, phase])

  const reset = (secs: number, focus: boolean) => {
    stopClock()
    test.current = newTest(pickWords(TEST_WORDS, 120))
    phaseRef.current = "ready"
    setPhase("ready")
    setRemaining(secs)
    setResult(null)
    setStatus("")
    if (input.current) input.current.value = ""
    setView(snapshot(test.current))
    if (focus) requestAnimationFrame(() => input.current?.focus())
  }

  const end = (secs: number) => {
    stopClock()
    const r = finish(test.current, secs, decoderRef.current)
    phaseRef.current = "done"
    setPhase("done")
    setRemaining(0)
    setResult(r)
    setRuns((prev) => ({ ...prev, [r.hitbox ? "on" : "off"]: r }))
    setStatus("")
  }

  // Once the results are on screen, take focus to them, so the end of the test is announced.
  useEffect(() => {
    if (phase === "done") heading.current?.focus()
  }, [phase])

  const act = (event: TestEvent) => {
    const t = test.current
    if (t.current > t.words.length - AHEAD) addWords(t, pickWords(TEST_WORDS, 60, Math.random, t.words[t.words.length - 1].target))
    if (event.kind === "fixed") setStatus(`Fixed ${event.fix.typed} to ${event.fix.fixed}. Backspace puts it back.`)
    else if (event.kind === "undone") setStatus(`Put back ${event.fix.typed}.`)
    if (input.current) input.current.value = typedText(t.words[t.current])
    setView(snapshot(t))
  }

  const type = (ch: string, at: number) => {
    const t = test.current
    if (phaseRef.current === "done") return
    if (phaseRef.current === "ready") {
      if (ch === " " || (withHitbox && !decoder)) return
      t.hitbox = withHitbox ? decoder : null
      startedAt.current = at
      phaseRef.current = "running"
      setPhase("running")
      const secs = seconds
      clock.current = window.setInterval(() => {
        const elapsed = (performance.now() - startedAt.current) / 1000
        if (elapsed >= secs) end(secs)
        else setRemaining(Math.ceil(secs - elapsed))
      }, 100)
    }
    act(press(t, ch, at))
  }

  const back = (wholeWord: boolean) => {
    if (phaseRef.current === "running") act(erase(test.current, wholeWord))
  }

  const onKeyDown = (e: React.KeyboardEvent<HTMLInputElement>) => {
    // Phone keyboards report "Unidentified" and compose text; those arrive through onInput instead.
    if (e.nativeEvent.isComposing || e.key === "Unidentified" || e.key === "Process") return
    if (e.key === "Backspace") {
      e.preventDefault()
      back(e.altKey || e.ctrlKey || e.metaKey)
      return
    }
    if (e.metaKey || e.ctrlKey || e.key.length !== 1) return
    e.preventDefault()
    type(e.key, e.timeStamp)
  }

  // The input always holds the word you're on, so a phone keyboard's edits can be read back from it.
  const onInput = (e: React.FormEvent<HTMLInputElement>) => {
    const el = e.currentTarget
    const t = test.current
    const word = typedText(t.words[t.current])
    const value = el.value
    if (value.startsWith(word)) for (const ch of value.slice(word.length)) type(ch, e.timeStamp)
    else if (word.startsWith(value)) for (let i = value.length; i < word.length; i++) back(false)
    else {
      back(true)
      for (const ch of value) type(ch, e.timeStamp)
    }
    el.value = typedText(t.words[t.current])
  }

  // Letters typed while a setting is focused go to the test, so you can pick and start typing.
  const onSettingsKey = (e: React.KeyboardEvent<HTMLDivElement>) => {
    if (e.metaKey || e.ctrlKey || e.altKey || !/^[a-z]$/i.test(e.key) || phaseRef.current === "done") return
    e.preventDefault()
    input.current?.focus()
    type(e.key, e.timeStamp)
  }

  const choose = (on: boolean, secs: number) => {
    setWithHitbox(on)
    setSeconds(secs)
    reset(secs, false)
  }

  const loading = withHitbox && !decoder
  const help = failed && withHitbox
    ? "Hitbox didn’t load. Reload the page to try again."
    : loading
      ? "Loading Hitbox (about 1 MB)…"
      : phase === "running"
        ? withHitbox
          ? "A blue line marks a word Hitbox fixed. Backspace right after puts it back."
          : "Backspace steps back into a word you got wrong."
        : withHitbox
          ? "The clock starts on your first key. Hitbox fixes a word when you press space."
          : "The clock starts on your first key."

  return (
    <div className="grid gap-12">
      <div className="rounded-2xl bg-card p-2 shadow-float">
        <div className="grid gap-6 rounded-lg border border-border/60 p-5 sm:p-8">
          <div className="flex flex-wrap items-center gap-3" onKeyDown={onSettingsKey}>
            <ToggleGroup
              value={[withHitbox ? "on" : "off"]}
              onValueChange={(v) => v[0] && choose(v[0] === "on", seconds)}
              aria-label="Hitbox"
              className="rounded-lg bg-well p-1"
              spacing={1}
            >
              <ToggleGroupItem value="off">Without Hitbox</ToggleGroupItem>
              <ToggleGroupItem value="on">With Hitbox</ToggleGroupItem>
            </ToggleGroup>
            <ToggleGroup
              value={[String(seconds)]}
              onValueChange={(v) => v[0] && choose(withHitbox, Number(v[0]))}
              aria-label="Test length"
              className="rounded-lg bg-well p-1"
              spacing={1}
            >
              {LENGTHS.map((s) => (
                <ToggleGroupItem key={s} value={String(s)} aria-label={`${s} seconds`} className="tabular-nums">
                  {s}s
                </ToggleGroupItem>
              ))}
            </ToggleGroup>
          </div>

          {phase !== "done" || !result ? (
            <div className="grid gap-3">
              <div className="flex items-baseline justify-between gap-4">
                <p
                  role="timer"
                  aria-label="Seconds left"
                  className={cn(
                    "font-mono text-2xl font-bold tabular-nums",
                    phase === "running" ? "text-primary" : "text-muted-foreground",
                  )}
                >
                  {remaining}
                </p>
                <p className="text-sm text-muted-foreground">{withHitbox ? "Hitbox on, careful setting" : "Hitbox off"}</p>
              </div>
              <div className="relative rounded-md has-[input:focus-visible]:outline-2 has-[input:focus-visible]:outline-offset-8 has-[input:focus-visible]:outline-ring has-[input:focus-visible]:outline-solid">
                <div ref={box} className="tt-box" data-blurred={focused ? undefined : ""}>
                  <div ref={lines} className="tt-lines">
                    {view.words.map((w, i) => (
                      <Word key={i} index={i} {...w} />
                    ))}
                    <span ref={caret} aria-hidden="true" className="tt-caret" data-idle={phase === "running" ? undefined : ""} />
                  </div>
                </div>
                {!focused && (
                  <p className="pointer-events-none absolute inset-0 grid place-items-center p-2 text-center">
                    <span className="rounded-md bg-background px-3 py-1.5 font-bold">
                      {phase === "running" ? "Click here to keep typing. The clock is still running." : "Click or tap here, then type"}
                    </span>
                  </p>
                )}
                <input
                  ref={input}
                  aria-label="Typing test: type the words shown"
                  aria-describedby="tt-help"
                  autoComplete="off"
                  autoCorrect="off"
                  autoCapitalize="off"
                  spellCheck={false}
                  enterKeyHint="next"
                  onKeyDown={onKeyDown}
                  onInput={onInput}
                  onFocus={() => setFocused(true)}
                  onBlur={() => setFocused(false)}
                  className="absolute inset-0 z-10 size-full cursor-default text-base opacity-0"
                />
              </div>
              <div className="mt-3 flex flex-wrap items-center gap-x-4 gap-y-2">
                <Button variant="outline" size="sm" onClick={() => reset(seconds, true)}>
                  <RotateCcw aria-hidden="true" />
                  Restart
                </Button>
                <p id="tt-help" className="text-sm text-muted-foreground">
                  {help}
                </p>
              </div>
            </div>
          ) : (
            <Results
              result={result}
              runs={runs}
              headingRef={heading}
              onAgain={() => reset(seconds, true)}
              onSwitch={() => {
                setWithHitbox(!result.hitbox)
                reset(seconds, true)
              }}
            />
          )}
          <div role="status" className="sr-only">
            {status}
          </div>
        </div>
      </div>
      <RunsTable runs={runs} />
    </div>
  )
}

function Stat({ label, value }: { label: string; value: string }) {
  return (
    <div className="grid content-start gap-1">
      <dt className="text-sm text-muted-foreground">{label}</dt>
      <dd className="text-[clamp(1.5rem,7.5vw,3rem)] leading-none font-bold tabular-nums">{value}</dd>
    </div>
  )
}

function FixList({ fixes }: { fixes: FixRecord[] }) {
  return (
    <ul className="flex flex-wrap gap-2">
      {fixes.map((f) => (
        <li key={f.word} className="inline-flex flex-wrap items-center gap-x-2 rounded-lg bg-card py-1.5 pr-3 pl-2 shadow-border">
          <ProofMark kind={slipKind(f.typed, f.fixed)} className="h-4 w-7 shrink-0" />
          <span className="font-mono text-muted-foreground line-through decoration-mark decoration-2">{f.typed}</span>
          <span aria-hidden="true" className="text-muted-foreground">
            →
          </span>
          <span className="sr-only">changed to</span>
          <span className="font-mono font-bold">{f.fixed}</span>
          {f.fixed !== f.target && <span className="text-sm text-muted-foreground">wrong, you meant {f.target}</span>}
          {f.undone && <span className="text-sm text-muted-foreground">you put it back</span>}
        </li>
      ))}
    </ul>
  )
}

function sameKeys(s: Score) {
  return `${round(s.wpm)} wpm, ${s.wordsRight} of ${s.wordsDone} words right`
}

function Results(props: {
  result: RunResult
  runs: Runs
  headingRef: React.RefObject<HTMLHeadingElement | null>
  onAgain: () => void
  onSwitch: () => void
}) {
  const { result, runs, headingRef, onAgain, onSwitch } = props
  const { score, other, fixes, hitbox, seconds } = result
  const wrong = fixes.filter((f) => f.fixed !== f.target).length
  const putBack = fixes.filter((f) => f.undone).length
  const slipped = score.wordsDone - score.wordsRight
  const otherMissing = !(hitbox ? runs.off : runs.on)

  let summary: string
  if (hitbox) {
    summary =
      fixes.length === 0
        ? "Hitbox didn’t change anything this run."
        : `Hitbox fixed ${plural(fixes.length, "word", "words")}${wrong ? `, and ${wrong} of those ${wrong === 1 ? "fix was" : "fixes were"} wrong` : ""}.${
            putBack ? ` You put back ${putBack}.` : ""
          }`
  } else if (!other) {
    summary = "Hitbox didn’t load, so there’s nothing to compare this run with."
  } else if (fixes.length === 0) {
    summary =
      slipped === 0
        ? "No slips this run, so there was nothing for Hitbox to fix."
        : "Hitbox wouldn’t have changed anything. It leaves a word alone unless it’s sure, and some slips look like other words."
  } else {
    summary = `Hitbox would have fixed ${plural(fixes.length, "word", "words")}${wrong ? `, ${wrong} of them wrongly` : ""}.`
  }

  return (
    <section aria-labelledby="tt-result" className="grid gap-6">
      <h2
        id="tt-result"
        ref={headingRef}
        tabIndex={-1}
        // The clock often runs out mid-word: a Space meant for the test mustn't scroll the result away.
        onKeyDown={(e) => e.key === " " && e.preventDefault()}
        className="text-sm font-bold text-muted-foreground focus-visible:outline-none"
      >
        {hitbox ? "With Hitbox" : "Without Hitbox"}, {seconds} seconds
      </h2>
      <dl className="grid grid-cols-3 gap-4 sm:max-w-2xl">
        <Stat label="wpm" value={String(round(score.wpm))} />
        <Stat label="accuracy" value={`${round(score.accuracy)}%`} />
        <Stat label="words right" value={`${score.wordsRight}/${score.wordsDone}`} />
      </dl>
      <p className="text-sm text-muted-foreground tabular-nums">
        Raw {round(score.raw)} wpm. Characters: {score.chars.correct} right, {score.chars.incorrect} wrong, {score.chars.extra} extra,{" "}
        {score.chars.missed} missed.
      </p>

      <div className="grid gap-3 rounded-xl bg-well p-4 sm:p-5">
        <p className="font-bold">{summary}</p>
        {fixes.length > 0 && <FixList fixes={fixes} />}
        {other && (
          <p className="text-muted-foreground">
            {hitbox ? "The same keystrokes without Hitbox: " : "With Hitbox, the same keystrokes would score "}
            <span className="font-bold text-foreground">{sameKeys(other)}</span>.
          </p>
        )}
      </div>

      <div className="flex flex-wrap gap-3">
        {otherMissing ? (
          <>
            <Button onClick={onSwitch}>Now try it {hitbox ? "without" : "with"} Hitbox</Button>
            <Button variant="outline" onClick={onAgain}>
              Again {hitbox ? "with" : "without"} Hitbox
            </Button>
          </>
        ) : (
          <>
            <Button onClick={onAgain}>Next test</Button>
            <Button variant="outline" onClick={onSwitch}>
              Switch to {hitbox ? "without" : "with"} Hitbox
            </Button>
          </>
        )}
      </div>
    </section>
  )
}

function RunsTable({ runs }: { runs: Runs }) {
  if (!runs.off && !runs.on) return null
  const rows: [string, RunResult | undefined][] = [
    ["Without Hitbox", runs.off],
    ["With Hitbox", runs.on],
  ]
  return (
    <section aria-labelledby="tt-runs" className="grid max-w-2xl gap-4">
      <h2 id="tt-runs" className="text-2xl">
        Your runs
      </h2>
      <div className="overflow-x-auto rounded-xl bg-card shadow-border">
        <table className="w-full text-left">
          <caption className="sr-only">Your latest run with and without Hitbox</caption>
          <thead className="text-sm text-muted-foreground">
            <tr className="border-b border-border">
              <th scope="col" className="p-4 font-normal">
                Latest run
              </th>
              <th scope="col" className="p-4 text-right font-normal">
                wpm
              </th>
              <th scope="col" className="p-4 text-right font-normal">
                Words right
              </th>
              <th scope="col" className="p-4 text-right font-normal">
                Length
              </th>
            </tr>
          </thead>
          <tbody>
            {rows.map(([name, run]) => (
              <tr key={name} className="border-b border-border last:border-0">
                <th scope="row" className="p-4">
                  {name}
                </th>
                {run ? (
                  <>
                    <td className="p-4 text-right text-2xl font-bold">{round(run.score.wpm)}</td>
                    <td className="p-4 text-right">
                      {run.score.wordsRight} of {run.score.wordsDone}
                    </td>
                    <td className="p-4 text-right">{run.seconds}s</td>
                  </>
                ) : (
                  <td colSpan={3} className="p-4 text-right text-muted-foreground">
                    Not taken yet
                  </td>
                )}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="max-w-2xl text-sm text-muted-foreground">
        Two runs differ on their own, often by more than Hitbox changes anything. The fairer comparison is under each result:
        the same keystrokes, scored with Hitbox and without.
      </p>
    </section>
  )
}
