import Foundation

// MARK: - What the assistant can call

/// A tool offered to the model, in the shape every provider can be given.
public struct AssistantTool {
    public let name: String
    public let description: String
    /// A JSON Schema object for the tool's arguments.
    public let schema: [String: Any]

    public init(name: String, description: String, schema: [String: Any]) {
        self.name = name
        self.description = description
        self.schema = schema
    }
}

/// One call the model asked for. The arguments stay as JSON text until a tool reads them.
public struct AssistantToolCall: Equatable {
    public let id: String
    public let name: String
    public let arguments: String

    public init(id: String, name: String, arguments: String) {
        self.id = id
        self.name = name
        self.arguments = arguments
    }

    /// The arguments as an object; empty when they are missing or not an object.
    public var argumentObject: [String: Any] {
        guard let data = arguments.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object
    }
}

/// What a tool sent back, ready to hand to the model.
/// An Error too, so a refused call can travel as the failure of a `Result`.
public struct AssistantToolOutput: Equatable, Error {
    public let call: AssistantToolCall
    public let text: String
    public let isError: Bool

    public init(call: AssistantToolCall, text: String, isError: Bool) {
        self.call = call
        self.text = text
        self.isError = isError
    }
}

/// One reply from the model: what it wrote, and the tools it wants run before it goes on.
public struct AssistantReply: Equatable {
    public var text: String
    public var calls: [AssistantToolCall]
}

// MARK: - The conversation

/// A conversation with one provider, kept in that provider's own format so that every block it
/// sends back (thinking, signatures, reasoning) goes back to it unchanged on the next request.
/// Building requests and reading replies is pure; the network call lives in the app.
public struct AssistantConversation {
    public let engine: SummaryEngineKind
    /// Messages (Claude), input items (OpenAI) or contents (Gemini).
    private(set) var items: [[String: Any]] = []

    /// The longest tool output handed back, in characters. Longer output is cut with a note.
    public static let longestToolOutput = 60_000

    public init(engine: SummaryEngineKind) {
        precondition(engine.isCloud, "Only the providers reached with a key hold conversations.")
        self.engine = engine
    }

    public var isEmpty: Bool { items.isEmpty }
    public var count: Int { items.count }

    public mutating func addUser(_ text: String) {
        switch engine {
        case .openai: items.append(["role": "user", "content": text])
        case .gemini: items.append(["role": "user", "parts": [["text": text]]])
        default: items.append(["role": "user", "content": text])
        }
    }

    /// Every output goes back in one message, as the providers expect for parallel calls.
    public mutating func addToolOutputs(_ outputs: [AssistantToolOutput]) {
        guard !outputs.isEmpty else { return }
        let cut = outputs.map { ($0, Self.clip($0.text)) }
        switch engine {
        case .openai:
            for (output, text) in cut {
                items.append(["type": "function_call_output", "call_id": output.call.id, "output": text])
            }
        case .gemini:
            let parts: [[String: Any]] = cut.map { output, text in
                var response: [String: Any] = ["name": output.call.name,
                                               "response": output.isError ? ["error": text] : ["result": text]]
                if !output.call.id.isEmpty { response["id"] = output.call.id }
                return ["functionResponse": response]
            }
            items.append(["role": "user", "parts": parts])
        default:
            let blocks: [[String: Any]] = cut.map { output, text in
                ["type": "tool_result", "tool_use_id": output.call.id, "content": text, "is_error": output.isError]
            }
            items.append(["role": "user", "content": blocks])
        }
    }

    static func clip(_ text: String) -> String {
        guard text.count > longestToolOutput else { return text }
        return String(text.prefix(longestToolOutput)) + "\n[Cut here: the result was too long. Ask for a shorter period or a lower limit.]"
    }

    // MARK: Requests

    public func endpoint(model: String) -> URL {
        switch engine {
        case .openai: return OpenAIResponses.endpoint
        case .gemini: return GeminiGenerate.endpoint(model: model)
        default: return ClaudeMessages.endpoint
        }
    }

    /// Header fields besides the key.
    public func headers(model: String) -> [String: String] {
        switch engine {
        case .openai: return OpenAIResponses.headers
        case .gemini: return GeminiGenerate.headers
        default: return ClaudeMessages.headers(model: ClaudeModel(rawValue: model) ?? .standard)
        }
    }

    public func requestBody(model: String, instructions: String, tools: [AssistantTool]) -> Data {
        let body: [String: Any]
        switch engine {
        case .openai:
            body = [
                "model": model,
                "instructions": instructions,
                "input": items,
                "tools": tools.map { tool -> [String: Any] in
                    // Function tools are strict unless told otherwise, and these schemas have optional fields.
                    ["type": "function", "name": tool.name, "description": tool.description,
                     "parameters": tool.schema, "strict": false]
                },
                "max_output_tokens": 16000,
                "reasoning": ["effort": "low"],
                "store": false,
                // Nothing is stored, so reasoning has to travel with the conversation to be reused.
                "include": ["reasoning.encrypted_content"],
            ]
        case .gemini:
            body = [
                "systemInstruction": ["parts": [["text": instructions]]],
                "contents": items,
                "tools": [["functionDeclarations": tools.map { tool -> [String: Any] in
                    var declaration: [String: Any] = ["name": tool.name, "description": tool.description]
                    if let parameters = Self.geminiSchema(tool.schema) { declaration["parameters"] = parameters }
                    return declaration
                }]],
                "generationConfig": [
                    "maxOutputTokens": 16000,
                    "thinkingConfig": ["thinkingLevel": "low"],
                ],
            ]
        default:
            let claude = ClaudeModel(rawValue: model) ?? .standard
            var claudeBody: [String: Any] = [
                "model": claude.rawValue,
                "max_tokens": 16000,
                "system": instructions,
                "messages": items,
                "tools": tools.map { ["name": $0.name, "description": $0.description, "input_schema": $0.schema] },
                // Questions about a timesheet need little deliberation.
                "output_config": ["effort": "low"],
            ]
            if claude.supportsFallbacks { claudeBody["fallbacks"] = "default" }
            body = claudeBody
        }
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
    }

    /// Gemini takes an OpenAPI subset: one type per field, `nullable` for null, and no empty objects.
    static func geminiSchema(_ schema: [String: Any]) -> [String: Any]? {
        func convert(_ node: [String: Any]) -> [String: Any] {
            var out: [String: Any] = [:]
            for (key, value) in node {
                switch key {
                case "type":
                    if let types = value as? [String] {
                        out["type"] = types.first { $0 != "null" } ?? "string"
                        if types.contains("null") { out["nullable"] = true }
                    } else {
                        out["type"] = value
                    }
                case "properties":
                    let properties = value as? [String: Any] ?? [:]
                    out["properties"] = properties.mapValues { ($0 as? [String: Any]).map(convert) ?? $0 }
                case "items":
                    out["items"] = (value as? [String: Any]).map(convert) ?? value
                case "required":
                    if let required = value as? [String], !required.isEmpty { out["required"] = required }
                default:
                    out[key] = value
                }
            }
            return out
        }
        let properties = schema["properties"] as? [String: Any] ?? [:]
        return properties.isEmpty ? nil : convert(schema)
    }

    // MARK: Replies

    /// Reads a reply and, when it is usable, adds it to the conversation exactly as it came.
    public mutating func absorb(status: Int, data: Data) -> Result<AssistantReply, SummaryFailure> {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let provider = engine.provider
        guard (200..<300).contains(status) else {
            let error = object?["error"] as? [String: Any]
            let detail = error?["message"] as? String
            let badKey = engine == .gemini && status == 400 && (detail ?? "").localizedCaseInsensitiveContains("API key")
            return .failure(SummaryFailure(SummaryFailure.message(provider: provider, status: badKey ? 401 : status,
                                                                  detail: detail)))
        }
        guard let object else { return .failure(.unreadable(provider)) }
        switch engine {
        case .openai: return absorbOpenAI(object)
        case .gemini: return absorbGemini(object)
        default: return absorbClaude(object)
        }
    }

    private mutating func absorbClaude(_ object: [String: Any]) -> Result<AssistantReply, SummaryFailure> {
        // Checked first: a declined or cut-off reply must not run tools or join the conversation.
        switch object["stop_reason"] as? String {
        case "refusal": return .failure(.declined("Claude"))
        case "max_tokens": return .failure(.cutOff)
        default: break
        }
        let blocks = object["content"] as? [[String: Any]] ?? []
        let text = blocks.filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let calls = blocks.filter { $0["type"] as? String == "tool_use" }.compactMap { block -> AssistantToolCall? in
            guard let id = block["id"] as? String, let name = block["name"] as? String else { return nil }
            return AssistantToolCall(id: id, name: name, arguments: Self.json(block["input"] ?? [:]))
        }
        guard !text.isEmpty || !calls.isEmpty else { return .failure(.empty("Claude")) }
        items.append(["role": "assistant", "content": blocks])
        return .success(AssistantReply(text: text, calls: calls))
    }

    private mutating func absorbOpenAI(_ object: [String: Any]) -> Result<AssistantReply, SummaryFailure> {
        if object["status"] as? String == "incomplete" {
            let reason = (object["incomplete_details"] as? [String: Any])?["reason"] as? String
            return .failure(reason == "content_filter" ? .declined("OpenAI") : .cutOff)
        }
        let output = object["output"] as? [[String: Any]] ?? []
        let parts = output.filter { $0["type"] as? String == "message" }.flatMap { $0["content"] as? [[String: Any]] ?? [] }
        if parts.contains(where: { $0["type"] as? String == "refusal" }) { return .failure(.declined("OpenAI")) }
        let text = parts.filter { $0["type"] as? String == "output_text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let calls = output.filter { $0["type"] as? String == "function_call" }.compactMap { item -> AssistantToolCall? in
            guard let id = item["call_id"] as? String, let name = item["name"] as? String else { return nil }
            return AssistantToolCall(id: id, name: name, arguments: item["arguments"] as? String ?? "{}")
        }
        guard !text.isEmpty || !calls.isEmpty else { return .failure(.empty("OpenAI")) }
        items.append(contentsOf: output)
        return .success(AssistantReply(text: text, calls: calls))
    }

    private mutating func absorbGemini(_ object: [String: Any]) -> Result<AssistantReply, SummaryFailure> {
        if let feedback = object["promptFeedback"] as? [String: Any], feedback["blockReason"] != nil {
            return .failure(.declined("Gemini"))
        }
        guard let candidate = (object["candidates"] as? [[String: Any]])?.first else { return .failure(.empty("Gemini")) }
        let finish = candidate["finishReason"] as? String ?? ""
        if GeminiGenerate.declinedReasons.contains(finish) { return .failure(.declined("Gemini")) }
        if finish == "MAX_TOKENS" { return .failure(.cutOff) }
        let content = candidate["content"] as? [String: Any] ?? [:]
        let parts = content["parts"] as? [[String: Any]] ?? []
        let text = parts.filter { $0["thought"] as? Bool != true }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let calls = parts.compactMap { part -> AssistantToolCall? in
            guard let call = part["functionCall"] as? [String: Any], let name = call["name"] as? String else { return nil }
            // Some models leave the id out; their answers are then matched by name and order.
            return AssistantToolCall(id: call["id"] as? String ?? "", name: name, arguments: Self.json(call["args"] ?? [:]))
        }
        guard !text.isEmpty || !calls.isEmpty else { return .failure(.empty("Gemini")) }
        var turn = content
        turn["role"] = "model"
        items.append(turn)
        return .success(AssistantReply(text: text, calls: calls))
    }

    static func json(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}

// MARK: - Instructions

public enum AssistantPrompt {
    /// The fixed part comes first and the date last, so the start of every request reads the same.
    public static func instructions(now: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE d MMMM yyyy, HH:mm"
        return """
        You are Ask Tickless, inside the Tickless time tracker on the user's Mac. Tickless records which \
        app, window, document and browser tab was in front, files it under the user's projects, and keeps \
        time entries the user added on purpose, such as meetings.

        Answer questions about the user's time with the tools. Never guess a number: look it up. Dates can \
        be today, yesterday, a date such as 2026-12-20, or an ISO 8601 time. Write durations like 4h 12m.

        Keep answers short and plain: a sentence or two with the figures, then a short list only when there \
        are several pieces. Do not mention the tools or their raw output.

        The tools that add an entry or file activity do not change anything by themselves. Tickless shows \
        the user a card with Add and Discard, and the user decides. After proposing one, say in one short \
        sentence what the card will do. If a tool says changes are not allowed, tell the user they can allow \
        them in Integrations.

        Now: \(formatter.string(from: now)), time zone \(calendar.timeZone.identifier).
        """
    }
}
