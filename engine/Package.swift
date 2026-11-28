// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Hitbox",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "HitboxCore", targets: ["HitboxCore"]),
        .executable(name: "hitbox-cli", targets: ["hitbox-cli"]),
        .executable(name: "Hitbox", targets: ["Hitbox"])
    ],
    targets: [
        // The decoder engine: pure Swift, no AppKit, no network. Shared by the app, the CLI and the tests.
        .target(name: "HitboxCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "hitbox-cli", dependencies: ["HitboxCore"]),
        // The event tap and AppKit code talk to C callbacks and a dedicated run-loop thread.
        .executableTarget(name: "Hitbox", dependencies: ["HitboxCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "HitboxCoreTests", dependencies: ["HitboxCore"])
    ]
)
