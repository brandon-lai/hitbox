import { CENTERS, code } from "@/lib/hitbox/layout.ts"

/**
 * A still of the demo keyboard: after “th”, a press on w. The numbers are what the decoder in the
 * page computes for that press (careful preset).
 */
const SHOWN = ["q", "w", "e", "r", "t", "a", "s", "d", "f", "z", "x", "c", "v"]
const AREAS: Record<string, number> = { e: 0.78, a: 0.22, w: 0.004 }

export function HitAreaFigure() {
  return (
    <figure className="my-8 grid gap-3">
      <div className="kb-wrap rounded-xl bg-well p-4" data-still="" aria-hidden="true">
        <div
          className="kb"
          style={{ "--u": "min(2.6rem, calc((100cqi - 2px) / 6))", width: "calc(var(--u) * 6)", height: "calc(var(--u) * 3)" } as React.CSSProperties}
        >
          {(["halo", "cap"] as const).map((layer) =>
            SHOWN.map((l) => {
              const c = code(l)!
              const [x, y] = CENTERS[c]
              const p = AREAS[l] ?? 0
              return (
                <div
                  key={layer + l}
                  className="kb-key"
                  data-pressed={l === "w" ? "" : undefined}
                  data-meant={l === "e" ? "" : undefined}
                  style={{ "--x": x - 1.5, "--y": y - 1, "--w": 1 } as React.CSSProperties}
                >
                  {layer === "halo" ? (
                    <span className="kb-halo" style={{ "--p": p > 0 ? Math.min(0.85, Math.sqrt(p)) : 0 } as React.CSSProperties} />
                  ) : (
                    <span className="kb-cap">{l}</span>
                  )}
                </div>
              )
            }),
          )}
        </div>
      </div>
      <figcaption className="text-sm text-muted-foreground">
        After “th”, a press on <strong className="text-foreground">w</strong> is read as e 78%, a 22%, and w under 1%. The dashed
        outline marks the key it most likely meant.
      </figcaption>
    </figure>
  )
}
