import AppKit
import HitboxCore

/// Collects the events the processor would post, so the test can deliver them in order.
final class CollectingPoster: EventPoster {
    var queue: [CGEvent] = []
    func post(_ events: [CGEvent]) { queue.append(contentsOf: events) }
}

/// `Hitbox --self-test [--out results.json] [--shot window.png]`
///
/// Plays real CGEvents through the same TapProcessor the live tap uses and delivers what comes out into
/// a text view in a window this process owns. With Accessibility granted it also runs the live tap end to
/// end. It uses throwaway preferences and a throwaway store, never yours.
enum SelfTest {
    struct Result: Codable {
        var name: String
        var passed: Bool
        var detail: String
    }

    static func run() -> Int32 {
        setenv("HITBOX_SELFTEST", "1", 1)
        UserDefaults(suiteName: "hitbox.selftest")?.removePersistentDomain(forName: "hitbox.selftest")
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("hitbox-selftest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let host = EngineHost(storeURL: tmp.appendingPathComponent("hitbox.sqlite"))
        host.loadNow()
        guard host.snapshot().loaded else {
            print("Models not found in \(EngineHost.modelDirectory().path)")
            return 2
        }
        host.setMode(.wordEnd)
        let processor = TapProcessor(host: host)
        let poster = CollectingPoster()
        processor.poster = poster

        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 560, height: 220), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Hitbox self-test"
        let scroll = NSScrollView(frame: window.contentView!.bounds)
        scroll.autoresizingMask = [.width, .height]
        let text = NSTextView(frame: scroll.bounds)
        text.font = .systemFont(ofSize: 15)
        text.isRichText = false
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.textContainerInset = NSSize(width: 12, height: 12)
        scroll.documentView = text
        window.contentView = scroll

        let layout = KeyboardLayout.macBookUS
        var clock = DispatchTime.now().uptimeNanoseconds

        func keycode(_ ch: Character) -> CGKeyCode {
            if let s = ch.unicodeScalars.first, let c = Alphabet.code(s) { return layout.virtualKeycodes[Int(c)] }
            switch ch {
            case " ": return 0x31
            case "\r", "\n": return 0x24
            case ".": return 0x2F
            case ",": return 0x2B
            default: return 0x31
            }
        }

        func make(_ ch: Character?, code: CGKeyCode, flags: CGEventFlags = [], gapMs: Double) -> [CGEvent] {
            clock += UInt64(gapMs * 1_000_000)
            let source = CGEventSource(stateID: .hidSystemState)
            return [true, false].compactMap { down in
                guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return nil }
                e.flags = flags.union(ch?.isUppercase == true ? .maskShift : [])
                if let ch { e.setUnicodeString(ch == "\n" ? "\r" : String(ch)) }
                e.timestamp = CGEventTimestamp(clock + (down ? 0 : 60_000_000))
                return e
            }
        }

        func deliver(_ e: CGEvent) {
            guard e.type == .keyDown else { return }
            if e.getIntegerValueField(.keyboardEventKeycode) == 0x33 {
                text.deleteBackward(nil)
            } else {
                text.insertText(e.unicodeString, replacementRange: NSRange(location: NSNotFound, length: 0))
            }
        }

        func feed(_ e: CGEvent) {
            if let out = processor.process(type: e.type, event: e) { deliver(out) }
        }

        func drain() {
            while !poster.queue.isEmpty { feed(poster.queue.removeFirst()) }
        }

        func type(_ s: String, gapMs: Double = 140) {
            for ch in s {
                for e in make(ch, code: keycode(ch), gapMs: gapMs) { feed(e) }
                drain()
            }
        }

        func backspace() {
            for e in make(nil, code: 0x33, gapMs: 140) { feed(e) }
            drain()
        }

        func clear() {
            text.string = ""
            host.reset()
            host.sync()
        }

        var results: [Result] = []
        func check(_ name: String, _ expected: String, _ detail: String = "") {
            let got = text.string.replacingOccurrences(of: "\r", with: "\n")
            let ok = got == expected
            results.append(Result(name: name, passed: ok, detail: ok ? detail : "expected \(expected.debugDescription), got \(got.debugDescription)"))
        }

        clear(); type("\nI think teh report is ready ")
        check("A slip is fixed when the word ends", "\nI think the report is ready ")

        clear(); type("\nTeh ")
        check("The fix keeps your capital letter", "\nThe ")

        clear(); type("\nwe went teh "); backspace()
        check("One backspace right after puts back what you typed", "\nwe went teh")
        type(" ")
        check("…and that word is left alone after", "\nwe went teh ")

        clear(); type("\nI think teh")
        for e in make(" ", code: 0x31, gapMs: 140) { feed(e) }
        // Your next key lands while our rewrite is still being typed: it must come out after it, in order.
        for e in make("r", code: keycode("r"), gapMs: 2) { feed(e) }
        drain()
        type("eport ")
        check("A key pressed during a rewrite lands after it", "\nI think the report ")

        clear(); type("\nhi ")
        for e in make("a", code: keycode("a"), flags: .maskCommand, gapMs: 140) { feed(e) }
        drain()
        text.string = "\n"
        type("teh ")
        check("Hands off while ⌘ is held: the next word starts unknown", "\nteh ")

        clear(); host.set(offInFront: "Terminal"); type("\nteh ")
        check("Off in an excluded app", "\nteh ")
        host.set(offInFront: nil)

        clear(); host.setMode(.shadow); type("\nI think teh report ")
        host.sync()
        check("Shadow mode changes nothing", "\nI think teh report ")
        host.setMode(.wordEnd)

        let p99 = processor.p99HoldMicroseconds
        results.append(Result(name: "Each key is held under 2 ms (p99)", passed: p99 < 2_000, detail: String(format: "%.0f µs", p99)))

        results.append(live(host: host))

        if let i = CommandLine.arguments.firstIndex(of: "--shot"), i + 1 < CommandLine.arguments.count {
            clear(); type("\nI think teh qiuck brwon fox jumped over the lazy dog becuase it wsa hungry. ")
            window.orderFrontRegardless()
            window.displayIfNeeded()
            if let rep = window.contentView?.bitmapImageRepForCachingDisplay(in: window.contentView!.bounds) {
                window.contentView!.cacheDisplay(in: window.contentView!.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            }
        }

        for r in results { print("\(r.passed ? "PASS" : (r.detail.hasPrefix("skipped") ? "SKIP" : "FAIL"))  \(r.name)\(r.detail.isEmpty ? "" : "  (\(r.detail))")") }
        if let i = CommandLine.arguments.firstIndex(of: "--out"), i + 1 < CommandLine.arguments.count {
            let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted]
            try? enc.encode(results).write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
        }
        let failed = results.filter { !$0.passed && !$0.detail.hasPrefix("skipped") }
        return failed.isEmpty ? 0 : 1
    }

    /// The real tap, end to end: keys posted into the system go through Hitbox and land in our own window.
    static func live(host: EngineHost) -> Result {
        let name = "Live event tap, end to end"
        guard Permissions.trusted else {
            return Result(name: name, passed: false, detail: "skipped: Accessibility permission isn't granted to this build")
        }
        let processor = TapProcessor(host: host)
        let tap = EventTap(processor: processor)
        guard tap.start() else { return Result(name: name, passed: false, detail: "the tap could not be created") }
        defer { tap.stop() }
        let window = NSWindow(contentRect: NSRect(x: 240, y: 240, width: 480, height: 160), styleMask: [.titled], backing: .buffered, defer: false)
        let text = NSTextView(frame: window.contentView!.bounds)
        window.contentView = text
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(text)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        host.reset()
        let source = CGEventSource(stateID: .hidSystemState)
        let layout = KeyboardLayout.macBookUS
        for ch in "\rteh " {
            let code: CGKeyCode = ch == " " ? 0x31 : ch == "\r" ? 0x24 : layout.virtualKeycodes[Int(Alphabet.code(ch.unicodeScalars.first!)!)]
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
                e?.post(tap: .cghidEventTap)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        let got = text.string
        return Result(name: name, passed: got == "\nthe ", detail: got == "\nthe " ? "" : "got \(got.debugDescription)")
    }
}
