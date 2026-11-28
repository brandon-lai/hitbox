import AppKit
import HitboxCore

extension CGEvent {
    var unicodeString: String {
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 8)
        keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &length, unicodeString: &buffer)
        return String(utf16CodeUnits: buffer, count: length)
    }

    func setUnicodeString(_ s: String) {
        var units = Array(s.utf16)
        keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
    }
}

/// Where injected events go: the real HID stream, or a list in the self-test.
protocol EventPoster: AnyObject {
    func post(_ events: [CGEvent])
}

/// Everything the event tap does to a key, with no run loop attached, so the self-test can drive it.
final class TapProcessor {
    /// Marks events Hitbox typed itself. Value: "HBXS".
    static let syntheticMarker: Int64 = 0x4842_5853
    /// Marks your own keys that were held back while a rewrite went through, then let go. "HBXR".
    static let replayMarker: Int64 = 0x4842_5852
    /// If injected events haven't come back by then, stop holding your keys.
    static let holdLimitNs: UInt64 = 150_000_000

    let host: EngineHost
    weak var poster: EventPoster?
    var onHotkey: (() -> Void)?
    private let layout = KeyboardLayout.macBookUS
    private(set) var pendingSynthetic = 0
    private var pendingSince: UInt64 = 0
    private var held: [CGEvent] = []
    private var swallowKeyUp: Set<Int64> = []
    private var remapKeyUp: [Int64: Int64] = [:]
    /// Time from the tap receiving a key to letting it go, in nanoseconds (the PRD's "added latency").
    private(set) var holdTimes: [UInt64] = []

    init(host: EngineHost) { self.host = host }

    func process(type: CGEventType, event: CGEvent) -> CGEvent? {
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            // A click can move the caret anywhere: forget the word in progress.
            host.reset()
            return event
        case .keyDown, .keyUp:
            break
        default:
            return event
        }
        let marker = event.getIntegerValueField(.eventSourceUserData)
        if marker == Self.syntheticMarker {
            if pendingSynthetic > 0 {
                pendingSynthetic -= 1
                if pendingSynthetic == 0 { releaseHeld() }
            }
            return event
        }
        releaseIfStuck()
        // Your next key arrived before our rewrite finished typing: hold it so it lands after, not inside.
        if pendingSynthetic > 0 && marker != Self.replayMarker {
            if let copy = event.copy() { held.append(copy) }
            return nil
        }
        let started = DispatchTime.now().uptimeNanoseconds
        defer { record(DispatchTime.now().uptimeNanoseconds - started) }
        let keycode = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp {
            if swallowKeyUp.remove(keycode) != nil { return nil }
            if let to = remapKeyUp.removeValue(forKey: keycode) { event.setIntegerValueField(.keyboardEventKeycode, value: to) }
            return event
        }
        let flags = event.flags
        if keycode == 0x28 && flags.contains([.maskCommand, .maskControl, .maskAlternate]) {
            onHotkey?()
            swallowKeyUp.insert(keycode)
            return nil
        }
        let key = KeyEvent(keyCode: UInt16(keycode), text: event.unicodeString, time: Double(event.timestamp) / 1e6,
                           shift: flags.contains(.maskShift), command: flags.contains(.maskCommand),
                           control: flags.contains(.maskControl), option: flags.contains(.maskAlternate),
                           isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        switch host.handle(key) {
        case .pass:
            return event
        case .replace(let text):
            if let s = text.unicodeScalars.first, let c = Alphabet.code(s) {
                let vk = Int64(layout.virtualKeycodes[Int(c)])
                remapKeyUp[keycode] = vk
                event.setIntegerValueField(.keyboardEventKeycode, value: vk)
            }
            event.setUnicodeString(text)
            return event
        case .suppress:
            swallowKeyUp.insert(keycode)
            return nil
        case .rewrite(let delete, let insert):
            swallowKeyUp.insert(keycode)
            inject(delete: delete, insert: insert, boundaryKeycode: CGKeyCode(keycode))
            return nil
        }
    }

    private func record(_ ns: UInt64) {
        holdTimes.append(ns)
        if holdTimes.count > 5_000 { holdTimes.removeFirst(2_500) }
    }

    /// Types a rewrite: backspaces, then the word and the boundary key, each as its own key event.
    func inject(delete: Int, insert: String, boundaryKeycode: CGKeyCode) {
        guard let source = CGEventSource(stateID: .privateState) else { return }
        var events: [CGEvent] = []
        func key(_ vk: CGKeyCode, _ text: String?, shift: Bool) {
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: source, virtualKey: vk, keyDown: down) else { continue }
                e.flags = shift ? .maskShift : []
                if let text { e.setUnicodeString(text) }
                e.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
                events.append(e)
            }
        }
        for _ in 0..<delete { key(0x33, nil, shift: false) }
        let chars = Array(insert)
        for (i, ch) in chars.enumerated() {
            let vk: CGKeyCode
            if let s = ch.unicodeScalars.first, let c = Alphabet.code(s) { vk = layout.virtualKeycodes[Int(c)] }
            else if ch == " " { vk = 0x31 }
            else if i == chars.count - 1 { vk = boundaryKeycode }
            else { vk = 0x31 }
            key(vk, String(ch), shift: ch.isUppercase)
        }
        pendingSynthetic += events.count
        pendingSince = DispatchTime.now().uptimeNanoseconds
        poster?.post(events)
    }

    private func releaseHeld() {
        let events = held
        held.removeAll()
        guard !events.isEmpty else { return }
        for e in events { e.setIntegerValueField(.eventSourceUserData, value: Self.replayMarker) }
        poster?.post(events)
    }

    /// Never hold your keys for long: if our own events got lost, let yours through.
    func releaseIfStuck() {
        guard pendingSynthetic > 0, DispatchTime.now().uptimeNanoseconds - pendingSince > Self.holdLimitNs else { return }
        pendingSynthetic = 0
        releaseHeld()
    }

    var p99HoldMicroseconds: Double {
        let s = holdTimes.sorted()
        guard !s.isEmpty else { return 0 }
        return Double(s[min(s.count - 1, Int(Double(s.count) * 0.99))]) / 1000
    }
}

/// The live event tap, on its own high-priority thread with its own run loop.
final class EventTap: EventPoster {
    let processor: TapProcessor
    private var port: CFMachPort?
    private var runLoop: CFRunLoop?
    private let stateLock = NSLock()

    init(processor: TapProcessor) {
        self.processor = processor
        processor.poster = self
    }

    var isRunning: Bool { stateLock.lock(); defer { stateLock.unlock() }; return port != nil }

    /// Starts the tap. Fails (returns false) without Accessibility permission.
    @discardableResult
    func start() -> Bool {
        if isRunning { return true }
        let ready = DispatchSemaphore(value: 0)
        var ok = false
        let thread = Thread { [self] in
            let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
                | (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.rightMouseDown.rawValue)
                | (1 << CGEventType.otherMouseDown.rawValue)
            let callback: CGEventTapCallBack = { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                return Unmanaged<EventTap>.fromOpaque(refcon).takeUnretainedValue().handle(type: type, event: event)
            }
            guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                               eventsOfInterest: mask, callback: callback,
                                               userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
                ready.signal()
                return
            }
            let loop = CFRunLoopGetCurrent()
            let source = CFMachPortCreateRunLoopSource(nil, port, 0)
            CFRunLoopAddSource(loop, source, .commonModes)
            // Releases held keys if our injected events are ever lost.
            let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + 0.05, 0.05, 0, 0) { [weak self] _ in
                self?.processor.releaseIfStuck()
            }
            CFRunLoopAddTimer(loop, timer, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            stateLock.lock(); self.port = port; self.runLoop = loop; stateLock.unlock()
            ok = true
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Hitbox event tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return ok
    }

    /// Tears the tap down. Done before anything else when permission goes away, because a tap left
    /// running after Accessibility is revoked has been reported to hang typing system-wide.
    func stop() {
        stateLock.lock()
        let port = self.port, loop = runLoop
        self.port = nil; runLoop = nil
        stateLock.unlock()
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        if let loop { CFRunLoopStop(loop) }
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // macOS switches off a tap that ran long; switch it back on and start the word over.
            stateLock.lock(); let port = self.port; stateLock.unlock()
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            processor.host.reset()
            return Unmanaged.passUnretained(event)
        }
        guard let out = processor.process(type: type, event: event) else { return nil }
        return Unmanaged.passUnretained(out)
    }

    func post(_ events: [CGEvent]) {
        for e in events { e.post(tap: .cghidEventTap) }
    }
}
