import AppKit

if CommandLine.arguments.contains("--self-test") {
    exit(SelfTest.run())
}
if let i = CommandLine.arguments.firstIndex(of: "--render-ui"), i + 1 < CommandLine.arguments.count {
    exit(RenderUI.run(to: URL(fileURLWithPath: CommandLine.arguments[i + 1], isDirectory: true)))
}

// One Hitbox at a time: a second copy would tap every key twice.
if let id = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != .current }) {
    exit(0)
}

let app = NSApplication.shared
let controller = Controller()
app.setActivationPolicy(.accessory)
DispatchQueue.main.async { controller.start() }
app.run()
