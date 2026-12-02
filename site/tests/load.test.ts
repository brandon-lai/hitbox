// A model download that fails once must not stay failed for the rest of the visit.
import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { loadModels } from "../lib/hitbox/load.ts"

test("a failed model download is tried again on the next call", async () => {
  const blob = readFileSync(new URL("../public/model.bin", import.meta.url))
  const responses = [new Response(null, { status: 503 }), new Response(blob)]
  const realFetch = globalThis.fetch
  globalThis.fetch = async () => {
    const next = responses.shift()
    if (!next) throw new Error("fetched more often than expected")
    return next
  }
  try {
    await assert.rejects(loadModels(), /model 503/)
    const models = await loadModels()
    assert.ok(models.presets.careful)
    assert.equal(await loadModels(), models)
    assert.equal(responses.length, 0)
  } finally {
    globalThis.fetch = realFetch
  }
})
