import { parseModels, type Models } from "./model.ts"

let modelsPromise: Promise<Models> | null = null

/** Fetch and parse /model.bin once per page, however many components ask. A failure is forgotten, so the next call retries. */
export function loadModels(): Promise<Models> {
  modelsPromise ??= fetch("/model.bin")
    .then((r) => {
      if (!r.ok) throw new Error(`model ${r.status}`)
      return r.arrayBuffer().then(parseModels)
    })
    .catch((error: unknown) => {
      modelsPromise = null
      throw error
    })
  return modelsPromise
}
