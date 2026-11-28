import AppKit
import HitboxCore

/// The PRD's go/no-go gate, applied to your own typing in shadow mode.
struct Gate {
    static let words = 2_000
    static let maxWrong = 1.0
    static let minCaught = 0.40

    let stats: EngineStats
    var words: Int { stats.words }
    var caught: Double { stats.caughtShare }
    var wrong: Double { stats.confirmedWrongPerThousand }
    var unconfirmed: Double { stats.words > 0 ? Double(stats.unconfirmed) * 1000 / Double(stats.words) : 0 }
    var enoughTyping: Bool { words >= Self.words }
    var passes: Bool { enoughTyping && wrong < Self.maxWrong && caught >= Self.minCaught }
}

enum StatusIcon {
    enum State { case watching, fixing, idle, needsPermission }

    /// A keycap inside its hit area: dashed while only watching, solid while fixing.
    static func image(_ state: State) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let cap = NSBezierPath(roundedRect: NSRect(x: 5.75, y: 5.75, width: 6.5, height: 6.5), xRadius: 1.5, yRadius: 1.5)
            cap.lineWidth = 1.5
            cap.stroke()
            let halo = NSBezierPath(roundedRect: NSRect(x: 1.75, y: 1.75, width: 14.5, height: 14.5), xRadius: 4.25, yRadius: 4.25)
            halo.lineWidth = 1.25
            switch state {
            case .watching:
                halo.setLineDash([2.2, 2.2], count: 2, phase: 0)
                halo.stroke()
            case .fixing:
                halo.stroke()
            case .idle:
                break
            case .needsPermission:
                NSBezierPath(ovalIn: NSRect(x: 12.5, y: 12.5, width: 4.5, height: 4.5)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Hitbox"
        return image
    }
}

final class MenuBar: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    unowned let controller: Controller

    init(controller: Controller) {
        self.controller = controller
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        refresh()
    }

    func refresh() {
        guard let button = item.button else { return }
        let snap = controller.host.snapshot()
        let state: StatusIcon.State
        if !controller.permitted { state = .needsPermission }
        else if controller.host.inactive != nil { state = .idle }
        else { state = snap.mode == .shadow ? .watching : .fixing }
        button.image = StatusIcon.image(state)
        button.appearsDisabled = state == .idle
        button.toolTip = statusLine(snap)
    }

    func statusLine(_ snap: EngineHost.Snapshot) -> String {
        if !controller.permitted { return "Hitbox needs Accessibility permission" }
        switch controller.host.inactive {
        case .paused?: return "Hitbox is paused"
        case .app(let name)?: return "Hitbox is off in \(name)"
        case .secureInput?: return "Hitbox is off while secure input is on"
        case .layout(let name)?: return "Hitbox is off for the \(name) layout"
        case nil: break
        }
        switch snap.mode {
        case .shadow: return "Hitbox is watching. It changes nothing"
        case .wordEnd: return "Hitbox fixes slips when you finish a word"
        case .keystroke: return "Hitbox fixes slips as you type"
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        controller.host.persist()
        let snap = controller.host.snapshot()
        menu.removeAllItems()

        let header = NSMenuItem(title: statusLine(snap), action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        if !controller.permitted {
            menu.addItem(action("Allow Hitbox to see your keys…", #selector(Controller.showOnboarding)))
        } else if snap.loaded {
            let s = snap.stats
            let today: String
            if snap.mode == .shadow {
                today = s.wouldFix == 0 ? "Today: nothing it would have changed yet" : "Today: would have fixed \(s.caught) of \(s.slips) slips you corrected"
            } else {
                today = s.fixes == 0 ? "Today: no fixes yet" : "Today: \(s.fixes) \(s.fixes == 1 ? "slip" : "slips") fixed" + (s.reverts > 0 ? ", \(s.reverts) undone" : "")
            }
            let t = NSMenuItem(title: today, action: nil, keyEquivalent: "")
            t.isEnabled = false
            menu.addItem(t)
            if snap.mode == .shadow {
                let gate = controller.gate(for: snap.preset)
                let line = gate.enoughTyping
                    ? String(format: "%@: %.0f%% caught, %.1f wrong per 1,000", snap.preset.capitalized, gate.caught * 100, gate.wrong)
                    : "Watched \(gate.words.formatted()) of \(Gate.words.formatted()) words before the gate"
                let g = NSMenuItem(title: line, action: nil, keyEquivalent: "")
                g.isEnabled = false
                menu.addItem(g)
                if gate.passes {
                    menu.addItem(action("Your typing passes the gate. Turn on fixes", #selector(Controller.chooseWordEnd)))
                }
            }
        }

        menu.addItem(.separator())
        let modes: [(String, Mode, Selector)] = [
            ("Watch only (shadow mode)", .shadow, #selector(Controller.chooseShadow)),
            ("Fix at word end", .wordEnd, #selector(Controller.chooseWordEnd)),
            ("Fix as I type (experimental)", .keystroke, #selector(Controller.chooseKeystroke))
        ]
        for (title, mode, sel) in modes {
            let m = action(title, sel)
            m.state = snap.mode == mode ? .on : .off
            menu.addItem(m)
        }
        let carefulMenu = NSMenu()
        for name in EngineHost.presetOrder where controller.host.presets[name] != nil {
            let m = action(name.capitalized, #selector(Controller.choosePreset(_:)))
            m.representedObject = name
            m.state = snap.preset == name ? .on : .off
            carefulMenu.addItem(m)
        }
        let careful = NSMenuItem(title: "How careful", action: nil, keyEquivalent: "")
        careful.submenu = carefulMenu
        menu.addItem(careful)

        menu.addItem(.separator())
        let pause = action(controller.host.inactive == .paused ? "Resume Hitbox" : "Pause Hitbox", #selector(Controller.togglePause))
        pause.keyEquivalent = "k"
        pause.keyEquivalentModifierMask = [.command, .control, .option]
        menu.addItem(pause)
        if let front = controller.frontApp, front.bundleIdentifier != Bundle.main.bundleIdentifier {
            let name = front.localizedName ?? "this app"
            let off = action("Off in \(name)", #selector(Controller.toggleFrontApp))
            off.state = controller.isFrontAppOff ? .on : .off
            menu.addItem(off)
        }

        menu.addItem(.separator())
        let settings = action("Settings…", #selector(Controller.showSettings))
        settings.keyEquivalent = ","
        menu.addItem(settings)
        menu.addItem(action("About Hitbox", #selector(Controller.showAbout)))
        let quit = action("Quit Hitbox", #selector(Controller.quit))
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    private func action(_ title: String, _ selector: Selector) -> NSMenuItem {
        let m = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        m.target = controller
        return m
    }
}
