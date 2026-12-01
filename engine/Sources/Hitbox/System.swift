import AppKit
import ApplicationServices
import Carbon
import ServiceManagement

enum Permissions {
    static var trusted: Bool { AXIsProcessTrusted() }

    /// Shows macOS's own prompt, which adds Hitbox to the Accessibility list.
    static func prompt() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

/// When an app turns on Secure Keyboard Entry (password fields, some terminals), macOS hides keys from
/// event taps anyway. Hitbox also stands down, so a word half-seen before it never gets "fixed".
enum SecureInput {
    static var on: Bool { IsSecureEventInputEnabled() }
}

/// v1 knows the MacBook US key geometry. Other QWERTY Englishes share it; anything else is left alone.
/// That includes input methods (Pinyin, Japanese, Korean): they compose text over an English layout, and
/// a rewrite in the middle of that would scramble it.
enum LayoutCheck {
    static let supported: Set<String> = [
        "com.apple.keylayout.US", "com.apple.keylayout.ABC", "com.apple.keylayout.USExtended",
        "com.apple.keylayout.USInternational-PC", "com.apple.keylayout.British", "com.apple.keylayout.British-PC",
        "com.apple.keylayout.Australian", "com.apple.keylayout.Canadian", "com.apple.keylayout.Irish",
        "com.apple.keylayout.IrishExtended"
    ]

    /// The input source you picked in the menu bar: a plain layout, or an input method's mode.
    static func current() -> (id: String, name: String) {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return ("", "") }
        func property(_ key: CFString) -> String {
            guard let ptr = TISGetInputSourceProperty(source, key) else { return "" }
            return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
        }
        return (property(kTISPropertyInputSourceID), property(kTISPropertyLocalizedName))
    }

    /// nil when supported, else the layout's or input method's name.
    static func unsupportedName() -> String? {
        let c = current()
        return supported.contains(c.id) ? nil : (c.name.isEmpty ? "current" : c.name)
    }
}

enum LaunchAtLogin {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Hitbox: launch at login: \(error)")
        }
    }
}

/// A faint underline under a word that was just fixed, for the first week, so you learn to trust it.
final class Flash {
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    func show(word: String) {
        guard Settings.shared.flashActive else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let rect = Self.wordRect(length: word.count) else { return }
            DispatchQueue.main.async { self.present(rect) }
        }
    }

    /// The fixed word sits just before the boundary that follows it. Accessibility gives its bounds in
    /// apps that support it; elsewhere there is simply no underline.
    static func wordRect(length: Int) -> CGRect? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.08)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.08)
        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let rangeRef, CFGetTypeID(rangeRef) == AXValueGetTypeID() else { return nil }
        var caret = CFRange()
        AXValueGetValue(rangeRef as! AXValue, .cfRange, &caret)
        var word = CFRange(location: max(0, caret.location - length - 1), length: length)
        guard let wordValue = AXValueCreate(.cfRange, &word) else { return nil }
        var boundsRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, wordValue, &boundsRef) == .success,
              let boundsRef, CFGetTypeID(boundsRef) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        AXValueGetValue(boundsRef as! AXValue, .cgRect, &rect)
        return rect.width > 1 && rect.height > 1 ? rect : nil
    }

    private func present(_ axRect: CGRect) {
        guard let primary = NSScreen.screens.first else { return }
        // Accessibility measures from the top-left of the main screen; AppKit from the bottom-left.
        let frame = NSRect(x: axRect.minX, y: primary.frame.maxY - axRect.maxY - 3, width: axRect.width, height: 3)
        let panel = self.panel ?? {
            let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
            p.contentView = UnderlineView()
            self.panel = p
            return p
        }()
        panel.setFrame(frame, display: true)
        hideWork?.cancel()
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = reduce ? 1 : 0
        panel.orderFrontRegardless()
        if !reduce {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
        }
        let work = DispatchWorkItem { [weak panel] in
            guard let panel else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; panel.animator().alphaValue = 0 }) { panel.orderOut(nil) }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: work)
    }

    private final class UnderlineView: NSView {
        override func draw(_ dirtyRect: NSRect) {
            Brand.mark.withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 0.5), xRadius: 1, yRadius: 1).fill()
        }
    }
}

/// Hitbox's one colour: non-photo blue, the pencil editors used for marks a camera would never see.
enum Brand {
    static let mark = NSColor(name: "hitbox.mark") { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.45, green: 0.78, blue: 0.93, alpha: 1)
            : NSColor(srgbRed: 0.11, green: 0.50, blue: 0.72, alpha: 1)
    }
}
