import Link from "next/link"
import { ArrowRight, Download } from "lucide-react"
import { buttonVariants } from "@/components/ui/button"
import { TypingDemo } from "@/components/typing-demo"
import { ProofMark, type SlipKind } from "@/components/proof-mark"
import { SITE } from "@/lib/site"
import { autocorrectRatio, pct, per1000, variant, words, RESULTS } from "@/lib/results"
import { cn } from "@/lib/utils"

const SLIPS: { kind: SlipKind; name: string; typed: string; meant: string; why: string }[] = [
  { kind: "swap", name: "Swapped pair", typed: "teh", meant: "the", why: "Two keys land in the wrong order, usually one from each hand." },
  { kind: "replace", name: "Neighbour key", typed: "morninf", meant: "morning", why: "A finger lands on the key next door." },
  { kind: "delete", name: "Extra key", typed: "thhe", meant: "the", why: "A key bounces, or a finger grazes the one beside it." },
  { kind: "insert", name: "Dropped key", typed: "repot", meant: "report", why: "A press doesn’t register, often in a double letter." },
]

const RULES: { title: string; body: string }[] = [
  { title: "Only the keys next door", body: "A key is only ever read as itself or a physical neighbour. A distant key is never swapped in." },
  { title: "One backspace undoes it", body: "Press Backspace right after a fix and you get exactly what you typed, and that word is left alone." },
  { title: "Your words win", body: "Names, slang and jargon you type often are learned and never changed. So is anything macOS’s spell checker knows." },
  { title: "Hands off shortcuts", body: "Nothing happens while ⌘, ⌃ or ⌥ is held, and it starts fresh whenever you click or move the cursor." },
  { title: "Stays out of the way", body: "Off in password fields, terminals, code editors, games and remote desktops. One shortcut pauses it." },
  { title: "Nothing leaves your Mac", body: "No network connections and no stored text. It keeps counts, so it can show you how it’s doing." },
]

export default function Home() {
  const careful = variant("V4")
  const autocorrect = variant("V1")
  return (
    <>
      <section className="mx-auto max-w-6xl px-5 pt-16 pb-10 sm:px-8 sm:pt-24">
        <div className="max-w-3xl">
          <h1 className="rise text-[clamp(2.5rem,7vw,4.5rem)]" style={{ "--i": 0 } as React.CSSProperties}>
            Slipped a key? Hitbox noticed.
          </h1>
          <p className="rise mt-6 max-w-2xl text-xl text-muted-foreground sm:text-2xl" style={{ "--i": 1 } as React.CSSProperties}>
            It fixes the slips it’s sure of, and leaves your words alone.
          </p>
          <div className="rise mt-8 flex flex-wrap items-center gap-3" style={{ "--i": 2 } as React.CSSProperties}>
            <Link href="/download" className={buttonVariants({ size: "lg" })}>
              <Download aria-hidden="true" />
              Download for Mac
            </Link>
            <a href="#try" className={cn(buttonVariants({ size: "lg", variant: "ghost" }), "max-sm:px-0")}>
              Try it on this page
            </a>
          </div>
          <p className="rise mt-5 text-sm text-muted-foreground" style={{ "--i": 2 } as React.CSSProperties}>
            Free and open source. macOS 14 or later. Runs entirely on your Mac.
          </p>
        </div>
      </section>

      <section id="try" aria-labelledby="try-title" className="mx-auto max-w-6xl px-5 sm:px-8">
        <div className="rounded-2xl bg-card p-2 shadow-float">
          <div className="grid grid-cols-[minmax(0,1fr)] gap-6 rounded-lg border border-border/60 p-5 sm:p-8">
            <div className="grid gap-2">
              <h2 id="try-title" className="text-2xl sm:text-3xl">
                Go on, type badly
              </h2>
              <p className="max-w-2xl text-muted-foreground">
                This is the decoder from the Mac app, running in your browser with 20,000 words instead of 43,000. The app also asks
                macOS’s spell checker before changing a word, which a web page can’t.
              </p>
              {/* One run of text, so when it wraps the arrow stays after the last word. */}
              <Link href="/test" className={cn(buttonVariants({ variant: "link" }), "w-fit whitespace-normal")}>
                <span>
                  Or take a typing test, with Hitbox and{" "}
                  <span className="whitespace-nowrap">
                    without
                    <ArrowRight aria-hidden="true" className="ms-2 inline align-[-0.2em]" />
                  </span>
                </span>
              </Link>
            </div>
            <TypingDemo />
          </div>
        </div>
      </section>

      <section aria-labelledby="slips-title" className="mx-auto mt-24 max-w-6xl px-5 sm:px-8">
        <div className="grid gap-10 lg:grid-cols-[1fr_1.4fr]">
          <div className="grid content-start gap-4">
            <h2 id="slips-title" className="text-3xl sm:text-4xl">
              Four slips, four proofreader’s marks
            </h2>
            <p className="text-muted-foreground">
              A key press carries no position, only which key went down and when. So Hitbox reads it the way an editor reads a
              proof: as one of four slips a finger makes, each with its mark. Editors made these marks in non-photo blue, a pencil
              the printer’s camera couldn’t see. Hitbox’s fixes are meant to be just as invisible.
            </p>
          </div>
          <dl className="divide-y divide-border rounded-xl bg-card shadow-border">
            {SLIPS.map((s) => (
              <div key={s.kind} className="grid grid-cols-[3.5rem_1fr] items-start gap-4 p-5 sm:grid-cols-[3.5rem_10rem_1fr]">
                <ProofMark kind={s.kind} className="mt-1 h-7 w-12" />
                <dt className="font-bold">
                  {s.name}
                  <span className="mt-1 block font-mono text-sm font-normal text-muted-foreground">
                    {s.typed} → {s.meant}
                  </span>
                </dt>
                <dd className="col-span-2 text-muted-foreground sm:col-span-1">{s.why}</dd>
              </div>
            ))}
          </dl>
        </div>
      </section>

      <section aria-labelledby="watch-title" className="mx-auto mt-24 max-w-6xl px-5 sm:px-8">
        <div className="grid gap-10 rounded-2xl bg-well p-6 sm:p-10 lg:grid-cols-2">
          <div className="grid content-start gap-4">
            <h2 id="watch-title" className="text-3xl sm:text-4xl">
              It watches before it touches anything
            </h2>
            <p className="text-muted-foreground">
              For your first couple of weeks Hitbox changes nothing. It counts the slips you fix yourself, checks what it would have
              done, and shows you in the menu bar whether it’s worth turning on for the way you type.
            </p>
            <p className="text-muted-foreground">
              The bar it has to clear: at least 40% of your slips caught, and fewer than one wrong fix in every 1,000 words.
            </p>
          </div>
          <figure className="grid content-start gap-3 self-start rounded-xl bg-card p-5 shadow-border">
            <figcaption className="text-sm font-bold text-muted-foreground">The menu bar, after a week of watching</figcaption>
            <div className="grid gap-1 rounded-lg bg-background p-3 text-sm">
              <p>Hitbox is watching. It changes nothing</p>
              <p className="text-muted-foreground">Today: would have fixed 9 of 31 slips you corrected</p>
              <p className="text-muted-foreground">Careful: 29% caught, 0.6 wrong per 1,000</p>
            </div>
            <p className="text-sm text-muted-foreground">
              An illustration. Your numbers are yours, and they never leave your Mac.
            </p>
          </figure>
        </div>
      </section>

      <section aria-labelledby="numbers-title" className="mx-auto mt-24 max-w-6xl px-5 sm:px-8">
        <div className="grid gap-8 lg:grid-cols-[1fr_1.2fr]">
          <div className="grid content-start gap-4">
            <h2 id="numbers-title" className="text-3xl sm:text-4xl">
              Measured on {words(careful.words)} words of real typing
            </h2>
            <p className="text-muted-foreground">
              {words(RESULTS.dataset.participants)} people typing on laptops, from a public study of 168,000 typists. Hitbox never
              saw these people while it was being tuned. It caught about one slip in five, fewer than macOS autocorrect, and made{" "}
              {autocorrectRatio()} times fewer wrong fixes. Your own number while watching will read lower: it only counts slips you go
              back and fix yourself.
            </p>
            <Link href="/benchmark" className={cn(buttonVariants({ variant: "link" }), "w-fit whitespace-normal")}>
              <span>
                Every variant, and how it was{" "}
                <span className="whitespace-nowrap">
                  measured
                  <ArrowRight aria-hidden="true" className="ms-2 inline align-[-0.2em]" />
                </span>
              </span>
            </Link>
          </div>
          <div
            role="region"
            aria-label="Hitbox against macOS autocorrect, scrolls sideways"
            tabIndex={0}
            className="self-start overflow-x-auto overscroll-x-contain rounded-xl bg-card shadow-border"
          >
            {/* Below 24rem, a little less room per cell keeps the last digit of each figure on screen. */}
            <table className="w-full text-left max-[24rem]:[&_td]:p-3 max-[24rem]:[&_td]:text-xl max-[24rem]:[&_th]:p-3">
              <caption className="sr-only">Hitbox against macOS autocorrect on the held-out test typists</caption>
              <thead className="text-sm text-muted-foreground">
                <tr className="border-b border-border">
                  <th scope="col" className="p-4 font-normal">
                    On real typing
                  </th>
                  <th scope="col" className="p-4 text-right font-normal">
                    Slips fixed
                  </th>
                  <th scope="col" className="p-4 text-right font-normal">
                    Wrong fixes per 1,000 words
                  </th>
                </tr>
              </thead>
              <tbody>
                <tr className="border-b border-border">
                  <th scope="row" className="p-4">
                    Hitbox, careful
                  </th>
                  <td className="p-4 text-right text-2xl font-bold">{pct(careful.fixedShare)}</td>
                  <td className="p-4 text-right text-2xl font-bold">{per1000(careful.wrongPer1000)}</td>
                </tr>
                <tr>
                  <th scope="row" className="p-4 font-normal">
                    macOS autocorrect
                  </th>
                  <td className="p-4 text-right text-2xl text-muted-foreground">{pct(autocorrect.fixedShare)}</td>
                  <td className="p-4 text-right text-2xl text-muted-foreground">{per1000(autocorrect.wrongPer1000)}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>
      </section>

      <section aria-labelledby="rules-title" className="mx-auto mt-24 max-w-6xl px-5 sm:px-8">
        <h2 id="rules-title" className="text-3xl sm:text-4xl">
          Rules it never breaks
        </h2>
        <ul className="mt-8 grid gap-x-10 gap-y-8 sm:grid-cols-2 lg:grid-cols-3">
          {RULES.map((r) => (
            <li key={r.title} className="grid content-start gap-2 border-t-2 border-mark pt-4">
              <h3 className="text-lg">{r.title}</h3>
              <p className="text-muted-foreground">{r.body}</p>
            </li>
          ))}
        </ul>
      </section>

      <section aria-labelledby="get-title" className="mx-auto mt-24 max-w-6xl px-5 sm:px-8">
        <div className="grid items-center gap-6 rounded-2xl bg-card p-6 shadow-float sm:p-10 md:grid-cols-[1fr_auto]">
          <div className="grid gap-2">
            <h2 id="get-title" className="text-3xl">
              Start by watching
            </h2>
            <p className="text-muted-foreground">
              Version {SITE.version}. It changes nothing until you turn fixing on, and shows you first how it would have done.
            </p>
          </div>
          <Link href="/download" className={buttonVariants({ size: "lg" })}>
            <Download aria-hidden="true" />
            Download for Mac
          </Link>
        </div>
      </section>
    </>
  )
}
