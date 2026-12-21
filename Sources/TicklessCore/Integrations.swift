import Foundation

/// The settings that switch the MCP server on and decide how much it may do. They live in the
/// settings table, so the app's switches take effect on the server's very next call.
public enum MCPSettings {
    public static let enabled = "mcp.enabled"
    public static let allowWrites = "mcp.allowWrites"
    public static let hideDetails = "mcp.hideDetails"
    /// Posted between processes after the server changes stored data, so the app reloads.
    public static let dataChanged = Notification.Name("app.tickless.dataChanged")

    /// The name of the server program inside the app bundle.
    public static let executableName = "tickless-mcp"

    /// What the server offers, in plain words, for the app to list. `writes` marks the ones that
    /// change data and so need the second switch. A test keeps this in step with the server's tools.
    public static let abilities: [(title: String, writes: Bool)] = [
        ("Time summary", false),
        ("List activities", false),
        ("Search activities", false),
        ("What was I doing", false),
        ("List projects", false),
        ("List time entries", false),
        ("Create a time entry", true),
        ("File activity under a project", true),
    ]

    /// The command that adds the server to Claude Code.
    public static func claudeCodeCommand(executable: String) -> String {
        "claude mcp add tickless -- " + shellQuoted(executable)
    }

    /// The block to paste into Claude Desktop's `claude_desktop_config.json`.
    public static func claudeDesktopConfig(executable: String) -> String {
        let config = ["mcpServers": ["tickless": ["command": executable]]]
        let data = (try? JSONSerialization.data(withJSONObject: config,
                                                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    static func shellQuoted(_ path: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-")
        if path.unicodeScalars.allSatisfy(safe.contains) { return path }
        return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// The settings behind AI summaries.
public enum SummarySettings {
    public static let engine = "ai.engine"
    public static let model = "ai.model"
}
