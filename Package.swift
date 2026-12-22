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
        // The Model Context Protocol server: the protocol and its tools, with no process around them.
        .target(
            name: "TicklessMCP",
            dependencies: ["TicklessCore"]
        ),
        // The program an AI assistant starts. It ships inside the app bundle.
        .executableTarget(
            name: "tickless-mcp",
            dependencies: ["TicklessCore", "TicklessMCP"]
        ),
        // The macOS app: capture (Accessibility, AppleScript, idle) and SwiftUI views. It uses the
        // MCP tools too, for Ask Tickless.
        .executableTarget(
            name: "Tickless",
            dependencies: ["TicklessCore", "TicklessMCP"]
        ),
        .testTarget(
            name: "TicklessCoreTests",
            dependencies: ["TicklessCore"]
        ),
        .testTarget(
            name: "TicklessMCPTests",
            dependencies: ["TicklessCore", "TicklessMCP"]
        ),
    ]
)
