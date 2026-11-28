"use client"

import { useCallback, useEffect, useMemo, useRef, useState } from "react"
import { Decoder, type WordContext } from "@/lib/hitbox/decoder.ts"
import { parseModels, type Models } from "@/lib/hitbox/model.ts"
import { KEYBOARD, SPACE, code, codes, letter, text } from "@/lib/hitbox/layout.ts"
import { Button } from "@/components/ui/button"
import { ToggleGroup, ToggleGroupItem } from "@/components/ui/toggle-group"
import { ProofMark, slipKind } from "@/components/proof-mark"

type Preset = "careful" | "balanced" | "eager"
type Fix = { id: number; typed: string; fixed: string; start: number; undone?: boolean }
type Press = { pressed: number; meant: number; areas: Map<number, number> }

const SAMPLE = "I think teh qiuck brwon fox jumpd over the lazy dog becuase it wsa hungry. "
const BOUNDARY = /[\s.,!?;:"()\-/]/
const SENTENCE_END = /[.!?\n]\s*$/

let modelsPromise: Promise<Models> | null = null
function loadModels(): Promise<Models> {
  modelsPromise ??= fetch("/model.bin").then((r) => {
    if (!r.ok) throw new Error(`model ${r.status}`)
    return r.arrayBuffer().then(parseModels)
  })
  return modelsPromise
}

/** The letters of the word that ends at `end`, and where it starts. */
function wordBefore(value: string, end: number) {
  let start = end
  while (start > 0 && code(value[start - 1]) !== null) start--
  return { start, word: value.slice(start, end) }
}

function cased(fixed: string, typed: string): string {
  if (typed.length >= 2 && typed === typed.toUpperCase()) return fixed.toUpperCase()
  if (typed[0] && typed[0] !== typed[0].toLowerCase()) return fixed[0].toUpperCase() + fixed.slice(1)
  return fixed
}

export function TypingDemo() {
  const [models, setModels] = useState<Models | null>(null)
  const [failed, setFailed] = useState(false)
  const [preset, setPreset] = useState<Preset>("careful")
  const [value, setValue] = useState("")
  const [fixes, setFixes] = useState<Fix[]>([])
  const [status, setStatus] = useState("")
  const [press, setPress] = useState<Press | null>(null)
  const [autoTyping, setAutoTyping] = useState(false)
  const area = useRef<HTMLTextAreaElement>(null)
  const valueRef = useRef("")
  const times = useRef<number[]>([])
  const lastFix = useRef<{ start: number; typed: string; fixed: string; boundary: string } | null>(null)
  const locked = useRef<Set<number>>(new Set())
  const nextId = useRef(0)
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null)

  const decoders = useMemo(() => {
    if (!models) return null
    return {
      careful: new Decoder(models, models.presets.careful),
      balanced: new Decoder(models, models.presets.balanced),
      eager: new Decoder(models, models.presets.eager),
    }
  }, [models])

  const load = useCallback(() => {
    loadModels().then(setModels, () => setFailed(true))
  }, [])

  // Fetch the 1 MB model once the page is idle, or as soon as you reach for the box.
  useEffect(() => {
    const w = window as Window & { requestIdleCallback?: (cb: () => void) => number }
    const id = w.requestIdleCallback ? w.requestIdleCallback(load) : window.setTimeout(load, 1500)
    return () => {
      if (!w.requestIdleCallback) window.clearTimeout(id)
    }
  }, [load])

  useEffect(() => () => {
    if (timer.current) clearTimeout(timer.current)
  }, [])

  const context = useCallback(
    (before: string, typed: string): WordContext => {
      const words = models!.words
      const atStart = before.trim() === "" || SENTENCE_END.test(before)
      let previous = atStart ? 0 : -1
      if (!atStart) {
        const prev = before.match(/([A-Za-z']+)[^A-Za-z']*$/)
        const prevCodes = prev ? codes(prev[1].toLowerCase()) : null
        previous = prevCodes ? words.id(prevCodes) ?? -1 : -1
      }
      const left: number[] = []
      for (const ch of before.slice(-24)) {
        const c = code(ch)
        if (c !== null) left.push(c)
        else if (left[left.length - 1] !== SPACE) left.push(SPACE)
      }
      if (left[left.length - 1] !== SPACE) left.push(SPACE)
      return {
        previous,
        left: left.slice(-10),
        capitalizedMidSentence: !atStart && typed[0] !== typed[0].toLowerCase(),
      }
    },
    [models],
  )

  /** Apply one change to the text, the way the Mac app would see it. */
  const apply = useCallback(
    (next: string, caret: number, now: number) => {
      const prev = valueRef.current
      let out = next
      let outCaret = caret
      const fix = lastFix.current
      lastFix.current = null

      if (next.length === prev.length + 1 && next.slice(0, caret - 1) + next.slice(caret) === prev) {
        const ch = next[caret - 1]
        const c = code(ch)
        if (c !== null) {
          const { word } = wordBefore(next, caret - 1)
          if (word.length === 0) times.current = []
          times.current.push(now)
          if (decoders) {
            const prefix = codes(word.toLowerCase()) ?? []
            const ctx = context(next.slice(0, caret - 1 - word.length), word || ch)
            const hits = decoders[preset].hitArea(c, prefix, ctx.left)
            const best = hits.reduce((a, b) => (b.p > a.p ? b : a))
            setPress({ pressed: c, meant: best.code, areas: new Map(hits.map((h) => [h.code, h.p])) })
          }
        } else if (BOUNDARY.test(ch) && decoders) {
          const { start, word } = wordBefore(next, caret - 1)
          const keysCodes = codes(word.toLowerCase())
          if (keysCodes && word.length >= 2 && !locked.current.has(start)) {
            const t = times.current.length === word.length ? times.current : keysCodes.map((_, i) => now - (keysCodes.length - i) * 150)
            const keys = keysCodes.map((k, i) => ({ code: k, down: t[i] }))
            const result = decoders[preset].decodeWord(keys, context(next.slice(0, start), word))
            if (result) {
              const fixed = cased(text(result.word), word)
              out = next.slice(0, start) + fixed + next.slice(caret - 1)
              outCaret = start + fixed.length + 1
              lastFix.current = { start, typed: word, fixed, boundary: ch }
              const id = nextId.current++
              setFixes((f) => [{ id, typed: word, fixed, start }, ...f].slice(0, 4))
              setStatus(`Fixed ${word} to ${fixed}. Press Backspace to put it back.`)
            }
          }
          times.current = []
        }
      } else if (
        fix &&
        next.length === prev.length - 1 &&
        caret === fix.start + fix.fixed.length &&
        prev.slice(fix.start, fix.start + fix.fixed.length + 1) === fix.fixed + fix.boundary
      ) {
        // One backspace right after a fix: put back what you typed, and leave that word alone.
        out = prev.slice(0, fix.start) + fix.typed + prev.slice(fix.start + fix.fixed.length + 1)
        outCaret = fix.start + fix.typed.length
        locked.current.add(fix.start)
        setFixes((f) => f.map((x, i) => (i === 0 && x.start === fix.start ? { ...x, undone: true } : x)))
        setStatus(`Put back ${fix.typed}.`)
      } else {
        times.current = []
      }

      valueRef.current = out
      setValue(out)
      return outCaret
    },
    [context, decoders, preset],
  )

  const onChange = (e: React.ChangeEvent<HTMLTextAreaElement>) => {
    const el = e.target
    const caret = apply(el.value, el.selectionStart, performance.now())
    requestAnimationFrame(() => el.setSelectionRange(caret, caret))
  }

  const clear = () => {
    if (timer.current) clearTimeout(timer.current)
    timer.current = null
    setAutoTyping(false)
    valueRef.current = ""
    setValue("")
    setFixes([])
    setPress(null)
    setStatus("")
    times.current = []
    locked.current.clear()
    lastFix.current = null
  }

  const stop = () => {
    if (timer.current) clearTimeout(timer.current)
    timer.current = null
    setAutoTyping(false)
  }

  const typeSample = () => {
    if (autoTyping) return stop()
    clear()
    setAutoTyping(true)
    let i = 0
    let clock = performance.now()
    const step = () => {
      if (i >= SAMPLE.length) return stop()
      clock += 140
      const next = valueRef.current + SAMPLE[i++]
      apply(next, next.length, clock)
      timer.current = setTimeout(step, 90)
    }
    step()
  }

  const ready = !!decoders
  return (
    <div className="grid gap-5">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <ToggleGroup
          value={[preset]}
          onValueChange={(v) => v[0] && setPreset(v[0] as Preset)}
          aria-label="How careful"
          className="rounded-lg bg-well p-1"
          spacing={1}
        >
          <ToggleGroupItem value="careful">Careful</ToggleGroupItem>
          <ToggleGroupItem value="balanced">Balanced</ToggleGroupItem>
          <ToggleGroupItem value="eager">Eager</ToggleGroupItem>
        </ToggleGroup>
        <div className="flex gap-2">
          <Button variant="outline" size="sm" onClick={typeSample} disabled={!ready}>
            {autoTyping ? "Stop typing" : "Type a sample for me"}
          </Button>
          <Button variant="ghost" size="sm" onClick={clear} disabled={!value}>
            Clear
          </Button>
        </div>
      </div>

      <div className="grid gap-2">
        <label htmlFor="demo-input" className="font-bold">
          Type here, slips and all
        </label>
        <textarea
          id="demo-input"
          ref={area}
          value={value}
          onChange={onChange}
          onFocus={load}
          rows={3}
          spellCheck={false}
          autoCorrect="off"
          autoCapitalize="sentences"
          autoComplete="off"
          aria-describedby="demo-help"
          className="min-h-28 w-full resize-y rounded-lg border border-input bg-card px-4 py-3 text-lg leading-relaxed shadow-border placeholder:text-muted-foreground focus-visible:outline-2 focus-visible:outline-solid focus-visible:outline-offset-2 focus-visible:outline-ring"
        />
        <p id="demo-help" className="text-sm text-muted-foreground">
          {failed
            ? "The decoder didn’t load. Reload the page to try again."
            : ready
              ? "A word is fixed when you finish it. Press Backspace right after to put it back."
              : "Loading the decoder (about 1 MB)…"}
        </p>
      </div>

      <div className="kb-wrap rounded-xl bg-well p-3" aria-hidden="true">
        <div className="kb">
          {/* Two passes: every hit area first, then every key on top, so no glow covers a neighbour's cap. */}
          {(["halo", "cap"] as const).map((layer) =>
            KEYBOARD.map((k, i) => {
              const p = k.code !== null ? (press?.areas.get(k.code) ?? 0) : 0
              return (
                <div
                  key={`${layer}${i}`}
                  className="kb-key"
                  data-wide={k.label.length > 1 ? "" : undefined}
                  data-extra={k.code === null || k.label === "'" ? "" : undefined}
                  data-pressed={press && k.code === press.pressed ? "" : undefined}
                  data-meant={press && k.code === press.meant && press.meant !== press.pressed ? "" : undefined}
                  style={{ "--x": k.x, "--y": k.y, "--w": k.w } as React.CSSProperties}
                >
                  {layer === "halo" ? (
                    <span className="kb-halo" style={{ "--p": p > 0 ? Math.min(0.85, Math.sqrt(p)) : 0 } as React.CSSProperties} />
                  ) : (
                    <span className="kb-cap">{k.label}</span>
                  )}
                </div>
              )
            }),
          )}
        </div>
      </div>
      <p className="min-h-6 text-sm text-muted-foreground">
        {press ? (
          <>
            You pressed <kbd className="font-mono font-bold text-foreground">{letter(press.pressed)}</kbd>. Read as{" "}
            {[...press.areas.entries()]
              .sort((a, b) => b[1] - a[1])
              .slice(0, 3)
              .map(([c, p]) => `${letter(c)} ${p >= 0.995 ? ">99" : p < 0.005 ? "<1" : Math.round(p * 100)}%`)
              .join(", ")}
          </>
        ) : (
          "Each key you press lights up with its hit area: how likely it, or a neighbour, was the key you meant."
        )}
      </p>

      <div role="status" className="sr-only">
        {status}
      </div>
      {fixes.length > 0 && (
        <ul className="grid gap-2" aria-label="Fixes so far">
          {fixes.map((f) => (
            <li key={f.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-lg bg-card px-3 py-2 shadow-border">
              <ProofMark kind={slipKind(f.typed, f.fixed)} className="h-5 w-9 shrink-0" />
              {f.undone ? (
                <>
                  <span className="font-mono font-bold">{f.typed}</span>
                  <span className="text-sm text-muted-foreground">put back, as you typed it</span>
                </>
              ) : (
                <>
                  <span className="font-mono text-muted-foreground line-through decoration-mark decoration-2">{f.typed}</span>
                  <span aria-hidden="true" className="text-muted-foreground">
                    →
                  </span>
                  <span className="sr-only">changed to</span>
                  <span className="font-mono font-bold">{f.fixed}</span>
                </>
              )}
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}
