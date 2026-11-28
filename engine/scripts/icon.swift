// swift scripts/icon.swift <out.iconset>: Hitbox's app icon, drawn so it can be rebuilt exactly.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.iconset", isDirectory: true)
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let paper = NSColor(srgbRed: 0.965, green: 0.973, blue: 0.980, alpha: 1)
let ink = NSColor(srgbRed: 0.11, green: 0.13, blue: 0.16, alpha: 1)
let mark = NSColor(srgbRed: 0.42, green: 0.76, blue: 0.91, alpha: 1)
let markDeep = NSColor(srgbRed: 0.11, green: 0.50, blue: 0.72, alpha: 1)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    // The macOS icon grid: an 824-point rounded square inset in a 1024 canvas.
    let tile = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 24 * s
    shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.shadowColor = NSColor(white: 0, alpha: 0.22)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    paper.setFill()
    NSBezierPath(roundedRect: tile, xRadius: 185 * s, yRadius: 185 * s).fill()
    NSGraphicsContext.restoreGraphicsState()

    let center = NSPoint(x: 512 * s, y: 512 * s)
    // The hit area: wider than the key, the way the decoder reads a press.
    for (i, alpha) in [0.10, 0.16, 0.24].enumerated() {
        let r = (330 - CGFloat(i) * 46) * s
        mark.withAlphaComponent(alpha).setFill()
        NSBezierPath(roundedRect: NSRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r), xRadius: r * 0.42, yRadius: r * 0.42).fill()
    }
    let dash = NSBezierPath(roundedRect: NSRect(x: center.x - 330 * s, y: center.y - 330 * s, width: 660 * s, height: 660 * s), xRadius: 140 * s, yRadius: 140 * s)
    dash.lineWidth = 10 * s
    dash.setLineDash([34 * s, 26 * s], count: 2, phase: 0)
    markDeep.setStroke()
    dash.stroke()
    // The key.
    let cap = NSRect(x: center.x - 165 * s, y: center.y - 150 * s, width: 330 * s, height: 330 * s)
    NSColor(srgbRed: 0.05, green: 0.06, blue: 0.08, alpha: 1).setFill()
    NSBezierPath(roundedRect: cap.offsetBy(dx: 0, dy: -18 * s), xRadius: 58 * s, yRadius: 58 * s).fill()
    ink.setFill()
    NSBezierPath(roundedRect: cap, xRadius: 58 * s, yRadius: 58 * s).fill()
    let legend = NSAttributedString(string: "e", attributes: [
        .font: NSFont.systemFont(ofSize: 170 * s, weight: .medium),
        .foregroundColor: NSColor(white: 0.96, alpha: 1)
    ])
    let size = legend.size()
    legend.draw(at: NSPoint(x: cap.midX - size.width / 2, y: cap.midY - size.height / 2 + 6 * s))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in [("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
                   ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
                   ("icon_512x512", 512), ("icon_512x512@2x", 1024)] {
    try render(px).write(to: out.appendingPathComponent("\(name).png"))
}
