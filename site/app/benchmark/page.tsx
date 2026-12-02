import type { Metadata } from "next"
import { Badge } from "@/components/ui/badge"
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table"
import { RESULTS, pct, per1000, variant, words } from "@/lib/results"
import { SITE } from "@/lib/site"

export const metadata: Metadata = {
  title: "Benchmark",
  description: "Every correction approach Hitbox tried, scored the same way on real laptop typing from the Aalto 136M Keystrokes dataset.",
}

export default function Benchmark() {
  const s = RESULTS.shadowCheck
  const careful = variant("V4")
  return (
    <article className="mx-auto max-w-6xl px-5 pt-16 sm:px-8">
      <div className="max-w-3xl">
        <h1 className="text-4xl sm:text-5xl">Benchmark</h1>
        <p className="mt-5 text-xl text-muted-foreground">
          One harness scores every approach the same way: slips fixed, wrong fixes per 1,000 words, and how long each key is held.
          These numbers come from {words(RESULTS.dataset.participants)} people typing on laptops who were never used to tune anything.
        </p>
      </div>

      {/* The sticky first column would paint over a ring on the scroller itself, so the card draws it. */}
      <div className="mt-10 overflow-hidden rounded-xl bg-card shadow-border has-[[role=region]:focus-visible]:outline-2 has-[[role=region]:focus-visible]:outline-offset-2 has-[[role=region]:focus-visible]:outline-ring has-[[role=region]:focus-visible]:outline-solid *:focus-visible:outline-none">
        <Table scrollLabel="Benchmark results, scrolls sideways">
          <TableHeader>
            <TableRow>
              <TableHead className="sticky left-0 z-10 bg-card px-4">Variant</TableHead>
              <TableHead className="max-[27rem]:hidden">Acts at</TableHead>
              {/* Headings wrap, so on a phone each column is as wide as its numbers and they stay on screen. */}
              <TableHead className="text-right whitespace-normal">Slips fixed</TableHead>
              <TableHead className="text-right whitespace-normal">Wrong / 1,000 words</TableHead>
              <TableHead className="text-right whitespace-normal">Key held, p99</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {RESULTS.variants.map((v) => (
              <TableRow key={v.id} className={v.id === "V4" ? "bg-mark-wash" : undefined}>
                <TableCell className={`sticky left-0 z-10 min-w-36 px-4 whitespace-normal ${v.id === "V4" ? "bg-mark-wash" : "bg-card"}`}>
                  {/* A gap, not a margin, so a badge that wraps starts at the left edge. */}
                  <div className="flex flex-wrap items-baseline gap-x-2">
                    <span>
                      <span className="font-mono text-sm text-muted-foreground">{v.id}</span> {v.label}
                    </span>
                    {v.id === "V4" && <Badge variant="mark">Default</Badge>}
                  </div>
                  {/* Below 27rem, which covers phones, "Acts at" moves under the name so every score fits beside it. */}
                  <span className="mt-1 block text-muted-foreground min-[27rem]:hidden">Acts at: {v.mode}</span>
                </TableCell>
                <TableCell className="max-[27rem]:hidden">{v.mode}</TableCell>
                <TableCell className="text-right">{pct(v.fixedShare)}</TableCell>
                <TableCell className="text-right">{per1000(v.wrongPer1000)}</TableCell>
                <TableCell className="text-right">{v.latencyP99us === null ? "–" : `${Math.round(v.latencyP99us)} µs`}</TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </div>
      <p className="mt-3 text-sm text-muted-foreground">
        {RESULTS.dataset.name}: {words(RESULTS.dataset.alignedSentences)} sentences, {words(careful.words)} words. Regenerate with{" "}
        <code className="font-mono">hitbox-cli bench aalto</code>.
      </p>

      <div className="mt-16 grid gap-12 lg:grid-cols-2">
        <section aria-labelledby="read">
          <h2 id="read" className="text-2xl">
            What it says
          </h2>
          <ul className="mt-4 grid list-disc gap-3 pl-5 text-muted-foreground marker:text-mark">
            <li>The careful default makes {per1000(careful.wrongPer1000)} wrong fixes per 1,000 words, under the target of 1. macOS autocorrect makes {per1000(variant("V1").wrongPer1000)}.</li>
            <li>It catches {pct(careful.fixedShare)} of slips. The go/no-go target was 40%, and it isn’t met on this data, which is why Hitbox starts by watching your own typing before it changes anything.</li>
            <li>Waiting for the whole word matters most: the character model alone, swapping keys as you type (V2), fixes {pct(variant("V2").fixedShare)} with more wrong fixes.</li>
            <li>Keystroke swaps on top of word-end fixes add {Math.round((variant("V4+K").fixedShare - careful.fixedShare) * 100)} points and nearly triple the wrong fixes. That’s the answer to whether per-key mode is worth its risk: not yet.</li>
            <li>Timing adds almost nothing here, and personal learning can’t show in 15 sentences per typist. Both need weeks of your own typing.</li>
          </ul>
        </section>
        <section aria-labelledby="method">
          <h2 id="method" className="text-2xl">
            How it was measured
          </h2>
          <ul className="mt-4 grid list-disc gap-3 pl-5 text-muted-foreground marker:text-mark">
            <li>The typists saw their text and corrected themselves, so each sentence is replayed as their fingers first produced it: every run of erased keys is put back in place of what was retyped.</li>
            <li>Participants are split in two by id. Settings were chosen on one half; every number here is from the other half.</li>
            <li>A slip is a word you typed that’s within two edits of the word you were shown. A wrong fix is any change that isn’t the word you were shown, including fixing a slip into the wrong word.</li>
            <li>Some “wrong” fixes are really right: the source sentences contain their own typos, like “importannce”.</li>
          </ul>
        </section>
      </div>

      <section aria-labelledby="shadow" className="mt-16 max-w-3xl">
        <h2 id="shadow" className="text-2xl">
          Can shadow mode be trusted?
        </h2>
        <p className="mt-4 text-muted-foreground">
          Replaying the raw logs, backspaces and all, through the app’s own shadow mode: it estimated {per1000(s.estimatedWrongPer1000)}{" "}
          confirmed wrong fixes per 1,000 words against {per1000(s.truthWrongPer1000)} in the ground truth, so its warning light is
          slightly cautious. Its catch rate, {pct(s.estimatedCaughtShare)} against {pct(s.truthCaughtShare)}, is far more cautious: it
          only counts slips you went back and fixed yourself, and never takes credit for the ones you didn’t notice.
        </p>
      </section>

      <section aria-labelledby="notrun" className="mt-16 max-w-3xl">
        <h2 id="notrun" className="text-2xl">
          Not run yet
        </h2>
        <ul className="mt-4 grid gap-3 text-muted-foreground">
          {RESULTS.notRun.map((v) => (
            <li key={v.id}>
              <span className="font-mono text-sm">{v.id}</span> <span className="font-bold text-foreground">{v.label}.</span> {v.reason}
            </li>
          ))}
        </ul>
        <p className="mt-6 text-muted-foreground">
          The harness takes any decoder through the same interface. The code, the dataset download script and the full tables are{" "}
          <a className="text-link underline" href={`${SITE.repo}/tree/main/bench`}>
            in the repository
          </a>
          .
        </p>
      </section>
    </article>
  )
}
