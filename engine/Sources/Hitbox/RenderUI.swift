import AppKit
import HitboxCore
import SwiftUI

/// `Hitbox --render-ui <dir>`: draws every window and the menu bar icon states to PNGs, offscreen,
/// with a throwaway store, so the interface can be checked without granting permissions.
enum RenderUI {
    static func run(to dir: URL) -> Int32 {
        setenv("HITBOX_SELFTEST", "1", 1)
        UserDefaults(suiteName: "hitbox.selftest")?.removePersistentDomain(forName: "hitbox.selftest")
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("hitbox-render-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let controller = Controller()
        let model = controller.model
        model.controller = controller
        // Some plausible state so the windows aren't empty, saved before the engine loads today's counts.
        controller.host.store?.addYourWord("kubernetes")
        controller.host.store?.addYourWord("natalie")
        var s = EngineStats(); s.words = 1_240; s.slips = 61; s.caught = 19; s.missed = 40; s.wouldBeWrong = 1; s.unconfirmed = 6; s.keystrokes = 7_300; s.backspaces = 412; s.activeTypingMs = 1_240 / 62.0 * 60_000
        for p in EngineHost.presetOrder { controller.host.store?.saveDay(.init(day: EngineHost.dayKey(), mode: "shadow-preset", preset: p, stats: s)) }
        controller.host.store?.saveDay(.init(day: EngineHost.dayKey(), mode: "shadow", preset: "careful", stats: s))
        controller.host.loadNow()
        model.reload()

        func render<V: View>(_ view: V, _ name: String, size: NSSize) {
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(Color(nsColor: .windowBackgroundColor)))
            host.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            window.layoutIfNeeded()
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
        }

        render(OnboardingView(model: model), "onboarding", size: NSSize(width: 460, height: 470))
        render(GeneralTab(model: model), "settings-general", size: NSSize(width: 580, height: 500))
        render(AppsTab(model: model), "settings-apps", size: NSSize(width: 580, height: 500))
        render(WordsTab(model: model), "settings-words", size: NSSize(width: 580, height: 500))
        render(NumbersTab(model: model), "settings-numbers", size: NSSize(width: 580, height: 500))
        render(PrivacyTab(model: model), "settings-privacy", size: NSSize(width: 580, height: 500))
        let icons = HStack(spacing: 18) {
            ForEach(Array([StatusIcon.State.watching, .fixing, .idle, .needsPermission].enumerated()), id: \.offset) { _, state in
                Image(nsImage: StatusIcon.image(state)).resizable().frame(width: 36, height: 36)
            }
        }.padding(16)
        render(icons, "menu-bar-icons", size: NSSize(width: 230, height: 70))
        print("Rendered to \(dir.path)")
        return 0
    }
}
