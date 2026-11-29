import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { parseModels } from "../lib/hitbox/model.ts"
import { Decoder } from "../lib/hitbox/decoder.ts"
import { TEST_WORDS } from "../lib/test-words.ts"
import { decide, erase, finish, newTest, press, type Test } from "../lib/typing-test.ts"

const blob = readFileSync(new URL("../public/model.bin", import.meta.url))
const models = parseModels(blob.buffer.slice(blob.byteOffset, blob.byteOffset + blob.byteLength))
const careful = new Decoder(models, models.presets.careful)

let clock = 0
function type(t: Test, keys: string) {
  for (const ch of keys) press(t, ch, (clock += 150))
}

test("typing a test word right never sets Hitbox off", () => {
  const changed = TEST_WORDS.filter((w) => decide(careful, [...w].map((ch, i) => ({ ch, down: i * 150 })), ["we"]) !== null)
  assert.deepEqual(changed, [])
})

test("with Hitbox, a slip is fixed and counts as right; one Backspace puts it back for good", () => {
  const t = newTest(["we", "went", "the", "other", "way"], careful)
  type(t, "we went teh ")
  assert.equal(t.words[2].fixed, "the")
  const fixed = finish(t, 60, careful)
  assert.equal(fixed.score.wordsRight, 3)
  assert.equal(fixed.other!.wordsRight, 2, "the same keys without Hitbox leave teh wrong")

  assert.equal(erase(t).kind, "undone")
  assert.equal(t.current, 2)
  type(t, " ")
  assert.equal(t.words[2].fixed, null, "a word put back is left alone")
  assert.equal(t.fixes[0].undone, true)
})

test("without Hitbox, the result says what it would have fixed", () => {
  const t = newTest(["we", "went", "the", "other", "way"])
  type(t, "we went teh ")
  const r = finish(t, 60, careful)
  assert.equal(r.score.wordsRight, 2)
  assert.equal(r.other!.wordsRight, 3)
  assert.deepEqual(
    r.fixes.map((f) => `${f.typed}>${f.fixed}`),
    ["teh>the"],
  )
})

test("Backspace steps back into a wrong word, never a right one", () => {
  const t = newTest(["we", "went", "the"])
  type(t, "we ")
  assert.equal(erase(t).kind, "none")
  type(t, "wnet ")
  assert.equal(erase(t).kind, "back")
  assert.equal(t.current, 1)
})
