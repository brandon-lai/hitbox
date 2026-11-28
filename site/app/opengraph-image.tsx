import { ImageResponse } from "next/og"
import { IMAGE_TOKENS as T } from "@/lib/design"

export const alt = "Hitbox: the word “teh” with a proofreader’s transpose mark, corrected to “the”, and the line: slipped a key? Hitbox noticed."
export const size = { width: 1200, height: 630 }
export const contentType = "image/png"

export default function OpenGraphImage() {
  return new ImageResponse(
    (
      <div style={{ width: "100%", height: "100%", display: "flex", flexDirection: "column", justifyContent: "space-between", background: T.paper, padding: 72, fontFamily: "sans-serif" }}>
        <div style={{ display: "flex", alignItems: "center", gap: 18 }}>
          <div style={{ width: 56, height: 56, borderRadius: 16, background: T.pencilSoft, border: `3px dashed ${T.copy}`, display: "flex", alignItems: "center", justifyContent: "center" }}>
            <div style={{ width: 24, height: 24, borderRadius: 6, background: T.ink }} />
          </div>
          <div style={{ fontSize: 40, fontWeight: 700, color: T.ink }}>hitbox</div>
        </div>
        <div style={{ display: "flex", alignItems: "flex-end", gap: 40 }}>
          <div style={{ display: "flex", flexDirection: "column", position: "relative" }}>
            <svg aria-hidden="true" width="300" height="80" viewBox="0 0 48 28" style={{ position: "absolute", top: -64, left: 10 }}>
              <path d="M5 18c4-10 10-10 19-2s15 8 19-4M5 18l3 4M43 12l-3-4" fill="none" stroke={T.pencil} strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round" />
            </svg>
            <div style={{ fontSize: 190, fontWeight: 700, color: T.ink, letterSpacing: -6, lineHeight: 1 }}>teh</div>
          </div>
          <div style={{ fontSize: 120, color: T.muted, lineHeight: 1, marginBottom: 20 }}>→</div>
          <div style={{ fontSize: 190, fontWeight: 700, color: T.copy, letterSpacing: -6, lineHeight: 1 }}>the</div>
        </div>
        <div style={{ display: "flex", flexDirection: "column", gap: 8 }}>
          <div style={{ fontSize: 52, fontWeight: 700, color: T.ink }}>Slipped a key? Hitbox noticed.</div>
          <div style={{ fontSize: 30, color: T.muted }}>A Mac menu bar app that fixes typing slips, on your Mac.</div>
        </div>
      </div>
    ),
    size,
  )
}
