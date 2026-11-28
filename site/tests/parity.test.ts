// The browser decoder must make exactly the decisions the Swift decoder makes with the same models.
// Fixtures come from `hitbox-cli export-web --fixtures tests/parity.json`.
import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { parseModels } from "../lib/hitbox/model.ts"
import { Decoder } from "../lib/hitbox/decoder.ts"
import { codes, text } from "../lib/hitbox/layout.ts"

const blob = readFileSync(new URL("../public/model.bin", import.meta.url))
const models = parseModels(blob.buffer.slice(blob.byteOffset, blob.byteOffset + blob.byteLength))
const fixtures = JSON.parse(readFileSync(new URL("./parity.json", import.meta.url), "utf8")) as {
  cases: { preset: string; typed: string; times: number[]; previous: number; left: number[]; fix: string | null }[]
}

test("every Swift decision is reproduced in the browser", () => {
  const decoders = new Map<string, Decoder>()
  const mismatches: string[] = []
  for (const c of fixtures.cases) {
    let d = decoders.get(c.preset)
    if (!d) {
      d = new Decoder(models, models.presets[c.preset])
      decoders.set(c.preset, d)
    }
    const keys = codes(c.typed)!.map((code, i) => ({ code, down: c.times[i] }))
    const fix = d.decodeWord(keys, { previous: c.previous, left: c.left, capitalizedMidSentence: false })
    const got = fix ? text(fix.word) : null
    if (got !== c.fix) mismatches.push(`${c.preset} ${c.typed}: swift ${c.fix}, web ${got}`)
  }
  assert.equal(fixtures.cases.filter((c) => c.fix !== null).length > 100, true, "fixtures include real fixes")
  assert.deepEqual(mismatches.slice(0, 10), [])
})

test("textbook slips", () => {
  const d = new Decoder(models, models.presets.careful)
  const fix = (w: string, prev: string) => {
    const keys = codes(w)!.map((code, i) => ({ code, down: i * 150 }))
    const f = d.decodeWord(keys, { previous: models.words.id(codes(prev)!) ?? -1, left: [27], capitalizedMidSentence: false })
    return f ? text(f.word) : null
  }
  assert.equal(fix("teh", "think"), "the")
  assert.equal(fix("becuase", "hungry"), "because")
  assert.equal(fix("form", "away"), null)
})
