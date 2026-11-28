import AppKit
import HitboxCore

/// Preferences. Nothing here is typed text.
final class Settings {
    /// The self-test runs against its own throwaway preferences, never yours.
    static let shared = Settings(defaults: ProcessInfo.processInfo.environment["HITBOX_SELFTEST"] != nil
                                 ? UserDefaults(suiteName: "hitbox.selftest")! : .standard)
    private let d: UserDefaults

    init(defaults: UserDefaults) { d = defaults }

    var mode: Mode {
        get { Mode(rawValue: d.string(forKey: "mode") ?? "") ?? .shadow }
        set { d.set(newValue.rawValue, forKey: "mode") }
    }

    /// Careful, balanced or eager: which tuned thresholds the live modes use.
    var preset: String {
        get { d.string(forKey: "preset") ?? "careful" }
        set { d.set(newValue, forKey: "preset") }
    }

    var paused: Bool {
        get { d.bool(forKey: "paused") }
        set { d.set(newValue, forKey: "paused") }
    }

    var onboarded: Bool {
        get { d.bool(forKey: "onboarded") }
        set { d.set(newValue, forKey: "onboarded") }
    }

    /// Apps you switched off, and default-off apps you switched back on.
    var userOff: Set<String> {
        get { Set(d.stringArray(forKey: "userOff") ?? []) }
        set { d.set(Array(newValue).sorted(), forKey: "userOff") }
    }

    var userOn: Set<String> {
        get { Set(d.stringArray(forKey: "userOn") ?? []) }
        set { d.set(Array(newValue).sorted(), forKey: "userOn") }
    }

    var installedAt: Date {
        if let t = d.object(forKey: "installedAt") as? Date { return t }
        let now = Date()
        d.set(now, forKey: "installedAt")
        return now
    }

    /// nil means automatic: on for the first week, to build trust, then off.
    var flash: Bool? {
        get { d.object(forKey: "flash") as? Bool }
        set { if let newValue { d.set(newValue, forKey: "flash") } else { d.removeObject(forKey: "flash") } }
    }

    var flashActive: Bool { flash ?? (Date().timeIntervalSince(installedAt) < 7 * 86_400) }

    // MARK: Where it stays off

    struct DefaultOff { let id: String; let name: String; let why: String }

    /// Terminals, code editors, remote desktops and password managers. Games are found by category.
    static let defaultOff: [DefaultOff] = [
        .init(id: "com.apple.Terminal", name: "Terminal", why: "Terminal"),
        .init(id: "com.googlecode.iterm2", name: "iTerm", why: "Terminal"),
        .init(id: "dev.warp.Warp-Stable", name: "Warp", why: "Terminal"),
        .init(id: "com.mitchellh.ghostty", name: "Ghostty", why: "Terminal"),
        .init(id: "net.kovidgoyal.kitty", name: "kitty", why: "Terminal"),
        .init(id: "org.alacritty", name: "Alacritty", why: "Terminal"),
        .init(id: "com.github.wez.wezterm", name: "WezTerm", why: "Terminal"),
        .init(id: "com.apple.dt.Xcode", name: "Xcode", why: "Code editor"),
        .init(id: "com.microsoft.VSCode", name: "Visual Studio Code", why: "Code editor"),
        .init(id: "com.todesktop.230313mzl4w4u92", name: "Cursor", why: "Code editor"),
        .init(id: "dev.zed.Zed", name: "Zed", why: "Code editor"),
        .init(id: "com.sublimetext.4", name: "Sublime Text", why: "Code editor"),
        .init(id: "com.panic.Nova", name: "Nova", why: "Code editor"),
        .init(id: "com.barebones.bbedit", name: "BBEdit", why: "Code editor"),
        .init(id: "org.vim.MacVim", name: "MacVim", why: "Code editor"),
        .init(id: "com.apple.ScreenSharing", name: "Screen Sharing", why: "Remote desktop"),
        .init(id: "com.microsoft.rdc.macos", name: "Windows App", why: "Remote desktop"),
        .init(id: "com.parsec.www", name: "Parsec", why: "Remote desktop"),
        .init(id: "com.realvnc.vncviewer", name: "VNC Viewer", why: "Remote desktop"),
        .init(id: "com.teamviewer.TeamViewer", name: "TeamViewer", why: "Remote desktop"),
        .init(id: "com.1password.1password", name: "1Password", why: "Passwords"),
        .init(id: "com.bitwarden.desktop", name: "Bitwarden", why: "Passwords"),
        .init(id: "com.apple.keychainaccess", name: "Keychain Access", why: "Passwords")
    ]
    static let defaultOffPrefixes = ["com.jetbrains."]

    func isDefaultOff(_ id: String, appURL: URL?) -> Bool {
        if Self.defaultOff.contains(where: { $0.id == id }) || Self.defaultOffPrefixes.contains(where: { id.hasPrefix($0) }) { return true }
        if id == Bundle.main.bundleIdentifier { return true }
        if let appURL, let category = Bundle(url: appURL)?.infoDictionary?["LSApplicationCategoryType"] as? String,
           category.contains("games") { return true }
        return false
    }

    func isOff(_ id: String?, appURL: URL?) -> Bool {
        guard let id else { return false }
        if userOff.contains(id) { return true }
        if userOn.contains(id) { return false }
        return isDefaultOff(id, appURL: appURL)
    }

    func setOff(_ id: String, _ off: Bool, appURL: URL?) {
        var o = userOff, n = userOn
        if off {
            n.remove(id)
            if !isDefaultOff(id, appURL: appURL) { o.insert(id) }
        } else {
            o.remove(id)
            if isDefaultOff(id, appURL: appURL) { n.insert(id) }
        }
        userOff = o; userOn = n
    }
}
