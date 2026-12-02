import type { Metadata } from "next"
import Link from "next/link"
import { Kbd } from "@/components/ui/kbd"
import { HitAreaFigure } from "@/components/hit-area-figure"
import { RESULTS, variant } from "@/lib/results"

export const metadata: Metadata = {
  title: "How it works",
  description: "How Hitbox turns a key press into a probability over the key and its neighbours, and decides when to fix a word.",
}

const SIGNALS = [
  ["Which key", "The key you meant is probably the one you hit, or one touching it."],
  ["Where it sits", "Neighbours left and right are likelier than those above and below, given MacBook key spacing."],
  ["When", "Two neighbours pressed within 25 ms look like one fat-fingered press; the same key again within 45 ms looks like a bounce. Ordinary rollover isn’t a slip."],
  ["What you were writing", "A language model says which word fits after the one before it."],
] as const

export default function HowItWorks() {
  const careful = variant("V4")
  return (
    <article className="mx-auto max-w-3xl px-5 pt-16 sm:px-8">
      <h1 className="text-4xl sm:text-5xl">How it works</h1>
      <p className="mt-5 text-xl text-muted-foreground">
        On an iPhone, a tap lands at a point, and the keyboard quietly grows the keys it expects you to want next. A MacBook key
        press has no point. It just says “w”. So Hitbox can’t resize anything. It reinterprets the key afterwards, from four signals.
      </p>

      <dl className="mt-10 grid gap-x-8 gap-y-6 sm:grid-cols-2">
        {SIGNALS.map(([name, body]) => (
          <div key={name} className="grid content-start gap-1 border-t-2 border-mark pt-3">
            <dt className="font-bold">{name}</dt>
            <dd className="text-muted-foreground">{body}</dd>
          </div>
        ))}
      </dl>

      <h2 className="mt-16 text-3xl">The hit area becomes a probability</h2>
      <p className="mt-4 text-muted-foreground">
        Every key gets a soft, two-dimensional bell curve centred on it. A neighbour inside that curve might have been the key you
        meant; a key outside it never is. That’s the anchor rule, borrowed from Microsoft Research’s work on touch keyboards: no
        prediction, however confident, can turn a key into a distant one.
      </p>
      <HitAreaFigure />

      <h2 className="mt-16 text-3xl">The decoder</h2>
      <p className="mt-4 text-muted-foreground">
        When you finish a word, Hitbox asks which word you most likely meant, given the keys you pressed. Each candidate is scored by
        how likely your keyboard is to turn it into those keys, times how likely the language model finds it:
      </p>
      <p className="my-6 rounded-lg bg-well p-4 text-center font-mono">
        <span className="sr-only">
          Best reading equals the argmax over words of P of keys given word, times P of word to the power lambda
        </span>
        {/* Lines break only between terms. */}
        <span aria-hidden="true">
          best&nbsp;= argmax<sub>word</sub> <span className="whitespace-nowrap">P(keys | word)</span>&nbsp;·{" "}
          <span className="whitespace-nowrap">
            P(word)<sup>λ</sup>
          </span>
        </span>
      </p>
      <p className="text-muted-foreground">
        Candidates come from walking a trie of 43,000 words with at most two slips: a neighbour key, an extra key, a dropped key or a
        swapped pair. A fix only happens when the best candidate beats what you typed by a margin, holds most of the probability,
        and isn’t up against words only a distant key could explain (“pood” could be “food” as easily as “poor”, so it’s left alone).
        Finally, if macOS’s spell checker says what you typed is a word, it stays.
      </p>

      <h2 className="mt-16 text-3xl">Fast enough to sit in front of every key</h2>
      <p className="mt-4 text-muted-foreground">
        At 100 words a minute keys arrive about 120 ms apart, and every key waits in the event tap until Hitbox lets it go. The
        budget is 2 ms at the 99th percentile. On real typing the decoder’s 99th percentile is {Math.round(careful.latencyP99us ?? 0)}{" "}
        µs, and the models take {Math.round(RESULTS.memoryMB)} MB of memory. While it’s only watching, it doesn’t hold keys at all:
        it looks at a copy after the key has gone through.
      </p>

      <h2 className="mt-16 text-3xl">Rules that protect trust</h2>
      <ul className="mt-4 grid list-disc gap-3 pl-5 text-muted-foreground marker:text-mark">
        <li>
          A fix shows up when you finish a word, so it sees the whole word. A per-key mode exists, but on real typing it made{" "}
          {(variant("V4+K").wrongPer1000 / careful.wrongPer1000).toFixed(1)} times the wrong fixes for{" "}
          {Math.round((variant("V4+K").fixedShare - careful.fixedShare) * 100)} more slips in every hundred, so it’s marked experimental.
        </li>
        <li>Backspace right after a fix restores exactly what you typed and locks that word. Each undo makes the same fix need more evidence next time.</li>
        <li>A word you’ve typed three times, or restored twice, becomes yours and is never changed.</li>
        <li>
          Nothing happens while <Kbd>⌘</Kbd>, <Kbd>⌃</Kbd> or <Kbd>⌥</Kbd> is held, after a click, or after the cursor moves until
          a new word starts. <Kbd>⌃⌥⌘K</Kbd> pauses it anywhere.
        </li>
        <li>It stays out of password fields (macOS hides those keys anyway), terminals, code editors, games and remote desktops.</li>
      </ul>

      <h2 className="mt-16 text-3xl">What it learns</h2>
      <p className="mt-4 text-muted-foreground">
        Your own slips, kept as letter pairs like “typed w, meant e”, gradually reshape the bell curves. How fast your real double
        letters are sets your bounce threshold. None of it is text; <Link className="text-link underline" href="/privacy">here’s exactly what’s kept</Link>.
      </p>
    </article>
  )
}
