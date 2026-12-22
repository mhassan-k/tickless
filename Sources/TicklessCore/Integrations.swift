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

    /// The command that adds the server to OpenAI's Codex.
    public static func codexCommand(executable: String) -> String {
        "codex mcp add tickless -- " + shellQuoted(executable)
    }

    /// The command that adds the server to the Gemini CLI, for every folder and not just this one.
    public static func geminiCommand(executable: String) -> String {
        "gemini mcp add -s user tickless " + shellQuoted(executable)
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
    /// The Claude model. The name predates the other providers.
    public static let model = "ai.model"
    public static let openAIModel = "ai.openaiModel"
    public static let geminiModel = "ai.geminiModel"
    /// Whether the chosen provider writes summaries. Unset means yes, as before the switch existed.
    public static let summaries = "ai.summaries"
    /// Whether the Ask screen may use the chosen provider. Off until switched on.
    public static let ask = "ai.ask"
    /// Whether Ask Tickless may propose new entries and filing. Each one still waits for Add.
    public static let askAllowWrites = "ai.askWrites"
    /// Whether Ask Tickless leaves window titles, addresses and file paths out of what it sends.
    public static let askHideDetails = "ai.askHide"
}

/// An assistant the MCP server can be connected to, and what to paste to connect it.
public enum MCPClient: String, CaseIterable, Identifiable {
    case claudeCode, claudeDesktop, codex, gemini

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .claudeCode: return "Claude Code"
        case .claudeDesktop: return "Claude Desktop"
        case .codex: return "Codex"
        case .gemini: return "Gemini CLI"
        }
    }

    /// True when the snippet is a command for Terminal; false when it is a block for a config file.
    public var isCommand: Bool { self != .claudeDesktop }

    public func snippet(executable: String) -> String {
        switch self {
        case .claudeCode: return MCPSettings.claudeCodeCommand(executable: executable)
        case .claudeDesktop: return MCPSettings.claudeDesktopConfig(executable: executable)
        case .codex: return MCPSettings.codexCommand(executable: executable)
        case .gemini: return MCPSettings.geminiCommand(executable: executable)
        }
    }

    /// What to do with the snippet, in a line.
    public var hint: String {
        switch self {
        case .claudeCode:
            return "Run this once in Terminal. Then ask Claude something like \u{201C}what did I work on this week?\u{201D}"
        case .claudeDesktop:
            return "Add this to claude_desktop_config.json, then restart Claude Desktop."
        case .codex:
            return "Run this once in Terminal. OpenAI\u{2019}s Codex in the terminal and in your editor share this setup."
        case .gemini:
            return "Run this once in Terminal. It adds Tickless to ~/.gemini/settings.json for every folder."
        }
    }
}
