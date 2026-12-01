import AppKit
import HitboxCore
import SwiftUI

final class Controller: NSObject {
    let host = EngineHost()
    lazy var processor = TapProcessor(host: host)
    lazy var tap = EventTap(processor: processor)
    let model = AppModel()
    let flash = Flash()
    private(set) var permitted = false
    private(set) var frontApp: NSRunningApplication?
    private var menuBar: MenuBar!
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var timers: [Timer] = []

    var isFrontAppOff: Bool {
        guard let id = frontApp?.bundleIdentifier else { return false }
        return Settings.shared.isOff(id, appURL: frontApp?.bundleURL)
    }

    func start() {
        model.controller = self
        host.onFix = { [weak self] word in self?.flash.show(word: word) }
        host.onLoaded = { [weak self] in self?.menuBar.refresh(); self?.model.reload() }
        processor.onHotkey = { DispatchQueue.main.async { [weak self] in self?.togglePause() } }
        host.load()
        menuBar = MenuBar(controller: self)

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(frontAppChanged(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(layoutChanged),
                                                            name: NSNotification.Name("com.apple.Carbon.TISNotifySelectedKeyboardInputSourceChanged"), object: nil)
        frontApp = NSWorkspace.shared.frontmostApplication
        applyFrontApp()
        layoutChanged()
        checkPermission()

        timers = [
            Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.checkPermission() },
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.checkSecureInput() },
            Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.host.persist() }
        ]
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.tap.stop()
            self?.host.persist()
        }
        if !Settings.shared.onboarded || !permitted { showOnboarding() }
    }

    // MARK: Permission and system state

    /// Polled twice a second. If access is withdrawn, the tap comes down before anything else happens.
    private func checkPermission() {
        let trusted = Permissions.trusted
        if !trusted && tap.isRunning { tap.stop() }
        if trusted && !tap.isRunning { tap.start() }
        let now = trusted && tap.isRunning
        if now != permitted {
            permitted = now
            model.permitted = now
            menuBar.refresh()
        }
    }

    private func checkSecureInput() {
        let on = SecureInput.on
        if (host.inactive == .secureInput) != on {
            host.set(secureInput: on)
            menuBar.refresh()
        }
    }

    @objc private func frontAppChanged(_ note: Notification) {
        frontApp = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        applyFrontApp()
    }

    private func applyFrontApp() {
        host.set(offInFront: isFrontAppOff ? (frontApp?.localizedName ?? "this app") : nil)
        menuBar?.refresh()
    }

    @objc private func layoutChanged() {
        host.set(unsupportedLayout: LayoutCheck.unsupportedName())
        menuBar?.refresh()
    }

    func gate(for preset: String) -> Gate {
        Gate(stats: host.store?.totals()["shadow-preset/\(preset)"] ?? EngineStats())
    }

    // MARK: Menu actions

    @objc func chooseShadow() { choose(mode: .shadow) }
    @objc func chooseWordEnd() { choose(mode: .wordEnd) }
    @objc func chooseKeystroke() { choose(mode: .keystroke) }

    func choose(mode: Mode) {
        host.setMode(mode)
        model.mode = mode
        menuBar.refresh()
    }

    @objc func choosePreset(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String { choose(preset: name) }
    }

    func choose(preset: String) {
        host.setPreset(preset)
        model.preset = preset
    }

    @objc func togglePause() {
        host.set(paused: host.inactive != .paused)
        menuBar.refresh()
    }

    @objc func toggleFrontApp() {
        guard let app = frontApp, let id = app.bundleIdentifier else { return }
        Settings.shared.setOff(id, !isFrontAppOff, appURL: app.bundleURL)
        applyFrontApp()
        model.reloadApps()
    }

    func setApp(_ id: String, off: Bool) {
        Settings.shared.setOff(id, off, appURL: NSWorkspace.shared.urlForApplication(withBundleIdentifier: id))
        applyFrontApp()
        model.reloadApps()
    }

    func chooseAppToTurnOff() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Turn off"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        setApp(id, off: true)
    }

    func setFlash(_ on: Bool) {
        Settings.shared.flash = on
        model.flashOn = on
        model.flashAutomatic = false
    }

    func setLaunchAtLogin(_ on: Bool) {
        LaunchAtLogin.set(on)
        model.launchAtLogin = LaunchAtLogin.enabled
    }

    func forget(word: String) { host.forget(word: word); model.reload() }
    func adopt(word: String) { host.adopt(word: word); model.reload() }

    func revealStore() {
        if let url = host.store?.url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    func exportData() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Hitbox data.json"
        panel.allowedContentTypes = [.json]
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url, let data = host.store?.export() else { return }
        do { try data.write(to: url, options: .atomic) } catch { NSAlert(error: error).runModal() }
    }

    func eraseEverything() {
        host.eraseEverything()
        choose(mode: .shadow)
        model.reload()
    }

    // MARK: Windows

    @objc func showSettings() {
        model.reload()
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            w.title = "Hitbox Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            settingsWindow = w
        }
        settingsWindow?.center()
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func showOnboarding() {
        model.reload()
        if onboardingWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: OnboardingView(model: model)))
            w.title = "Welcome to Hitbox"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            onboardingWindow = w
        }
        onboardingWindow?.center()
        NSApp.activate()
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    func requestPermission() {
        Permissions.prompt()
        Permissions.openSettings()
    }

    func finishOnboarding() {
        Settings.shared.onboarded = true
        onboardingWindow?.close()
    }

    @objc func showAbout() {
        let credits = NSMutableAttributedString(string: """
        Fixes the slips your fingers make, using where the keys sit, how fast you pressed them and what you were writing. Everything stays on this Mac.

        Language models built from Tatoeba English sentences (CC BY 2.0 FR). Benchmarked on the Aalto 136M Keystrokes dataset (Dhakal, Feit, Kristensson, Oulasvirta, CHI 2018), which is used for evaluation only.

        Open source under the Apache License 2.0.
        """, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    @objc func quit() { NSApp.terminate(nil) }
}
