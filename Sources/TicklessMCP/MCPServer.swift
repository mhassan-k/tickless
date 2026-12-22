import Foundation
import TicklessCore

/// A failure the assistant can read and act on. It travels as a tool result, not a protocol error.
struct ToolError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

/// A Model Context Protocol server over Tickless data. One JSON-RPC message goes in as a line
/// of text and at most one comes back, so the whole protocol can be tested without a process.
public final class MCPServer {
    public static let serverVersion = "0.2.4"
    /// Newest first. The server answers in the client's version when it knows it.
    static let protocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    let store: DataStore?
    let moments: Moments
    let onWrite: () -> Void
    var lastStoreError: String?

    /// `store` is nil when Tickless has never run and there is no database to read.
    /// `watchErrors` takes over the store's error handler, which a server inside the app must leave alone.
    public init(store: DataStore?, calendar: Calendar = .current, now: @escaping () -> Date = Date.init,
                onWrite: @escaping () -> Void = {}, watchErrors: Bool = true) {
        self.store = store
        self.moments = Moments(calendar: calendar, now: now)
        self.onWrite = onWrite
        if watchErrors { store?.onError = { [weak self] message in self?.lastStoreError = message } }
    }

    // MARK: - JSON-RPC

    /// Handles one incoming line. Returns the reply as one line, or nil when none is due.
    public func handle(line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let data = trimmed.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) else {
            return Self.encode(Self.failure(id: NSNull(), code: -32700, message: "Parse error: the line is not JSON."))
        }
        guard let message = parsed as? [String: Any] else {
            return Self.encode(Self.failure(id: NSNull(), code: -32600, message: "Invalid request: expected one JSON object."))
        }
        guard let method = message["method"] as? String else {
            // A reply to something the server asked. It asks nothing, so there is nothing to do.
            if message["result"] != nil || message["error"] != nil { return nil }
            return Self.encode(Self.failure(id: message["id"] ?? NSNull(), code: -32600, message: "Invalid request: no method."))
        }
        // No id means a notification, which never gets a reply.
        guard let id = message["id"], !(id is NSNull) else { return nil }
        let params = message["params"] as? [String: Any] ?? [:]

        switch method {
        case "initialize":
            return Self.encode(Self.success(id: id, result: initialize(params)))
        case "ping":
            return Self.encode(Self.success(id: id, result: [:]))
        case "tools/list":
            return Self.encode(Self.success(id: id, result: ["tools": listedTools()]))
        case "tools/call":
            guard let name = params["name"] as? String, Self.tools.contains(where: { $0.name == name }) else {
                let asked = params["name"] as? String ?? ""
                return Self.encode(Self.failure(id: id, code: -32602, message: "Unknown tool: \(asked)"))
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            return Self.encode(Self.success(id: id, result: callTool(name, arguments)))
        default:
            return Self.encode(Self.failure(id: id, code: -32601, message: "Method not found: \(method)"))
        }
    }

    private func initialize(_ params: [String: Any]) -> [String: Any] {
        let asked = params["protocolVersion"] as? String ?? ""
        let version = Self.protocolVersions.contains(asked) ? asked : Self.protocolVersions[0]
        return [
            "protocolVersion": version,
            "capabilities": ["tools": [:] as [String: Any]],
            "serverInfo": ["name": "tickless", "title": "Tickless", "version": Self.serverVersion],
            "instructions": """
            Tickless records what the user works on, on this computer, with no timer. Use these tools to \
            answer questions about where their time went. Dates can be "today", "yesterday", a date such \
            as 2026-12-20, or an ISO 8601 time. Durations come back in seconds and in words. If a tool \
            says the server is turned off, tell the user how to turn it on and stop.
            """,
        ]
    }

    // MARK: - Tools

    private var writesAllowed: Bool { store?.setting(MCPSettings.allowWrites) == "1" }

    /// Writing tools are only offered once the user has allowed writes.
    private func listedTools() -> [[String: Any]] {
        let allowed = writesAllowed
        return Self.tools.filter { allowed || !$0.writes }.map(\.json)
    }

    private func callTool(_ name: String, _ arguments: [String: Any]) -> [String: Any] {
        do {
            guard let store else {
                throw ToolError("Tickless has not recorded anything on this Mac yet. Open Tickless once, then try again.")
            }
            guard store.setting(MCPSettings.enabled) == "1" else {
                throw ToolError("""
                The Tickless MCP server is turned off. To turn it on, open Tickless, go to Integrations, \
                and switch on AI assistants.
                """)
            }
            let tool = Self.tools.first { $0.name == name }!
            if tool.writes && !writesAllowed {
                throw ToolError("""
                Tickless is read only for AI assistants. To allow changes, open Tickless, go to \
                Integrations, and switch on "Let assistants add entries and file activity".
                """)
            }
            lastStoreError = nil
            let result = try run(name, arguments, store: store)
            if let problem = lastStoreError {
                throw ToolError("Tickless could not read its database: \(problem)")
            }
            if tool.writes { onWrite() }
            return Self.toolResult(text: Self.encode(result), isError: false)
        } catch let error as ToolError {
            return Self.toolResult(text: error.message, isError: true)
        } catch {
            return Self.toolResult(text: "Tickless hit an unexpected error: \(error)", isError: true)
        }
    }

    // MARK: - Encoding

    static func toolResult(text: String, isError: Bool) -> [String: Any] {
        ["content": [["type": "text", "text": text]], "isError": isError]
    }

    static func success(id: Any, result: [String: Any]) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    static func failure(id: Any, code: Int, message: String) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]]
    }

    /// One line of JSON. Keys are sorted so the same data always reads the same.
    static func encode(_ object: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}
