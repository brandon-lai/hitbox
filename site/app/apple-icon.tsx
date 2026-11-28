import { ImageResponse } from "next/og"
import { IMAGE_TOKENS as T } from "@/lib/design"

export const size = { width: 180, height: 180 }
export const contentType = "image/png"

export default function AppleIcon() {
  return new ImageResponse(
    (
      <div style={{ width: "100%", height: "100%", display: "flex", alignItems: "center", justifyContent: "center", background: T.paper }}>
        <div
          style={{
            width: 136,
            height: 136,
            borderRadius: 36,
            background: T.pencilSoft,
            border: `5px dashed ${T.copy}`,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
          }}
        >
          <div style={{ width: 64, height: 64, borderRadius: 14, background: T.ink }} />
        </div>
      </div>
    ),
    size,
  )
}
