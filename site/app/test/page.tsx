import type { Metadata } from "next"
import { TypingTest } from "@/components/typing-test"

export const metadata: Metadata = {
  title: "Typing test",
  description: "Take a typing test without Hitbox, then with it, and see which slips it fixes and what that does to your score.",
}

const SCORING = [
  ["wpm", "Characters in the words you ended up with right, plus their spaces, divided by five, per minute. A word Hitbox fixed counts as right."],
  ["Accuracy", "The share of key presses that matched the letter you were on. Hitbox can’t move this one: it fixes the text, not your fingers."],
  ["Words right", "Words you finished that ended up exactly right, after any fix."],
  ["The words", "The 200 most common words in the sentences Hitbox learned from, in a random order. In a random order the word before tells Hitbox little, and now and then misleads it into leaving a slip alone."],
  ["Hitbox here", "The careful setting, the app’s default, with 20,000 words instead of 43,000 and no spell checker. It looks at a word when you press space."],
  ["Same keystrokes", "Every result also replays your keys the other way, with Hitbox on or off. Same fingers, same moment, so it’s the fairest comparison."],
] as const

export default function TypingTestPage() {
  return (
    <div className="mx-auto max-w-5xl px-5 pt-16 sm:px-8">
      <h1 className="text-4xl sm:text-5xl">Typing test</h1>
      <p className="mt-5 max-w-2xl text-xl text-muted-foreground">
        Take it twice: once without Hitbox, then once with it, and see which slips it fixes.
      </p>
      <div className="mt-10">
        <TypingTest />
      </div>
      <section aria-labelledby="scoring-title" className="mt-16">
        <h2 id="scoring-title" className="text-2xl">
          How it’s scored
        </h2>
        <dl className="mt-6 grid gap-x-8 gap-y-6 sm:grid-cols-2">
          {SCORING.map(([name, body]) => (
            <div key={name} className="grid content-start gap-1 border-t-2 border-mark pt-3">
              <dt className="font-bold">{name}</dt>
              <dd className="text-muted-foreground">{body}</dd>
            </div>
          ))}
        </dl>
      </section>
    </div>
  )
}
