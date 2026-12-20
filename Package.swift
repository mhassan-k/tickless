// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Tickless",
    platforms: [.macOS(.v14)],
    targets: [
        // Storage, rules, recording and reporting logic. No UI, fully testable.
        .target(
            name: "TicklessCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        // The macOS app: capture (Accessibility, AppleScript, idle) and SwiftUI views.
        .executableTarget(
            name: "Tickless",
            dependencies: ["TicklessCore"]
        ),
        .testTarget(
            name: "TicklessCoreTests",
            dependencies: ["TicklessCore"]
        ),
    ]
)
