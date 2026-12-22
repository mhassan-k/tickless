import Foundation

// MARK: - What an engine is given

/// A period of tracked time boiled down to a small table, ready to hand to a language model.
/// Addresses are cut to the site and file paths to the file name, so the table says what the
/// time went on without carrying the whole log.
public struct SummaryInput: Equatable {
    public struct Row: Equatable {
        public var seconds: Double
        public var project: String
        public var app: String
        public var what: String
    }

    public var from: Double
    public var to: Double
    public var total: Double
    /// Seconds per project path, largest first.
    public var byProject: [Row]
    /// The longest rows, largest first.
    public var rows: [Row]
    /// Seconds in rows that were too short or too many to list.
    public var otherSeconds: Double
    /// The exact text an engine receives.
    public var text: String

    public var isEmpty: Bool { total < 60 }

    /// What a segment was spent on, in a few words.
    static func subject(of activity: Activity) -> String {
        let host = hostOf(activity.url)
        if !host.isEmpty { return host }
        if !activity.title.isEmpty { return activity.title }
        if !activity.path.isEmpty { return (activity.path as NSString).lastPathComponent }
        return ""
    }

    public static func build(activities: [Activity], entries: [TimeEntry], tree: ProjectTree,
                             from: Double, to: Double, calendar: Calendar = .current,
                             limit: Int = 60) -> SummaryInput {
        let segments = Timeline.segments(activities: activities, entries: entries, from: from, to: to)

        var projects: [String: Double] = [:]
        var grouped: [String: Row] = [:]
        var total = 0.0
        for segment in segments where segment.duration > 0 {
            total += segment.duration
            let project = tree.path(segment.projectID)
            projects[project, default: 0] += segment.duration

            let app: String, what: String
            if let entry = segment.entry {
                app = "Time entry"
                what = entry.title
            } else if let activity = segment.activity {
                app = activity.app
                what = subject(of: activity)
            } else {
                continue
            }
            let key = [project, app, what].joined(separator: "\u{1}")
            var row = grouped[key] ?? Row(seconds: 0, project: tree.name(segment.projectID), app: app, what: what)
            row.seconds += segment.duration
            grouped[key] = row
        }

        func ranked(_ rows: [Row]) -> [Row] {
            rows.sorted { ($0.seconds, $1.project, $1.app, $1.what) > ($1.seconds, $0.project, $0.app, $0.what) }
        }
        let long = ranked(grouped.values.filter { $0.seconds >= 60 })
        let rows = Array(long.prefix(max(0, limit)))
        let listed = rows.reduce(0) { $0 + $1.seconds }
        let byProject = ranked(projects.map { Row(seconds: $0.value, project: $0.key, app: "", what: "") })

        var out = SummaryInput(from: from, to: to, total: total, byProject: byProject, rows: rows,
                               otherSeconds: max(0, total - listed), text: "")
        out.text = out.render(calendar: calendar)
        return out
    }

    private func render(calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE d MMMM yyyy"
        let first = Date(timeIntervalSince1970: from)
        let last = Date(timeIntervalSince1970: max(from, to - 1))
        let period = calendar.isDate(first, inSameDayAs: last)
            ? formatter.string(from: first)
            : formatter.string(from: first) + " to " + formatter.string(from: last)

        var lines = ["Period: " + period, "Tracked: " + Format.duration(total), "", "By project"]
        for row in byProject {
            lines.append(Format.duration(row.seconds) + "  " + row.project)
        }
        lines += ["", "Detail (minutes | project | app | what)"]
        for row in rows {
            let minutes = max(1, Int((row.seconds / 60).rounded()))
            lines.append("\(minutes) | \(row.project) | \(row.app) | \(Self.oneLine(row.what))")
        }
        if otherSeconds >= 60 {
            lines.append("\(Int((otherSeconds / 60).rounded())) | other short activity")
        }
        return lines.joined(separator: "\n")
    }

    /// Keeps a title on one line and at a sensible length.
    static func oneLine(_ text: String) -> String {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return flat.count > 120 ? String(flat.prefix(117)) + "..." : flat
    }
}

// MARK: - Engines and models

public enum SummaryEngineKind: String, CaseIterable, Identifiable {
    case off, device, claude, openai, gemini
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .off: return "Off"
        case .device: return "On this Mac"
        case .claude, .openai, .gemini: return provider + ", with your own key"
        }
    }

    /// `label` in the language on screen.
    public var shownLabel: String {
        isCloud ? L("\(provider), with your own key") : L10n.text(label)
    }

    /// The engines that send the table to a provider's API with the user's own key.
    public static let cloud: [SummaryEngineKind] = [.claude, .openai, .gemini]
    public var isCloud: Bool { Self.cloud.contains(self) }

    /// The provider's name as people say it. Empty for the engines that stay on the Mac.
    public var provider: String {
        switch self {
        case .off, .device: return ""
        case .claude: return "Claude"
        case .openai: return "OpenAI"
        case .gemini: return "Gemini"
        }
    }

    /// The models offered for this engine, most capable first.
    public var models: [SummaryModel] {
        switch self {
        case .off, .device: return []
        case .claude: return ClaudeModel.allCases.map { SummaryModel(id: $0.rawValue, label: $0.label) }
        case .openai: return OpenAIModel.allCases.map { SummaryModel(id: $0.rawValue, label: $0.label) }
        case .gemini: return GeminiModel.allCases.map { SummaryModel(id: $0.rawValue, label: $0.label) }
        }
    }

    /// The model used until the user picks another: the one each provider says to start with.
    public var standardModel: String {
        switch self {
        case .off, .device: return ""
        case .claude: return ClaudeModel.standard.rawValue
        case .openai: return OpenAIModel.standard.rawValue
        case .gemini: return GeminiModel.standard.rawValue
        }
    }

    /// A stored model id, or the standard one when it is missing or no longer offered.
    public func model(_ stored: String?) -> String {
        guard let stored, models.contains(where: { $0.id == stored }) else { return standardModel }
        return stored
    }

    public func modelLabel(_ id: String) -> String? {
        models.first { $0.id == id }?.label
    }

    /// The settings key that holds this engine's chosen model.
    public var modelSetting: String {
        switch self {
        case .openai: return SummarySettings.openAIModel
        case .gemini: return SummarySettings.geminiModel
        default: return SummarySettings.model
        }
    }
}

/// One model an engine can use, as the app lists it.
public struct SummaryModel: Identifiable, Hashable {
    public let id: String
    public let label: String
}

public enum ClaudeModel: String, CaseIterable, Identifiable {
    case opus = "claude-opus-5-5"
    case sonnet = "claude-sonnet-5-5"
    case haiku = "claude-haiku-5-5"

    public static let standard: ClaudeModel = .opus
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .opus: return "Claude Opus 5.5"
        case .sonnet: return "Claude Sonnet 5.5"
        case .haiku: return "Claude Haiku 5.5"
        }
    }
    /// Whether the API can hand a declined request to another model inside the same call.
    var supportsFallbacks: Bool { self != .haiku }
}

public enum OpenAIModel: String, CaseIterable, Identifiable {
    case astra = "gpt-6.3-astra"
    case sol = "gpt-6.2-sol"
    case luna = "gpt-6-luna"

    public static let standard: OpenAIModel = .astra
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .astra: return "GPT-6.3 Astra"
        case .sol: return "GPT-6.2 Sol"
        case .luna: return "GPT-6 Luna"
        }
    }
}

public enum GeminiModel: String, CaseIterable, Identifiable {
    case carbon = "gemini-4-carbon"
    case helium = "gemini-helium"
    case flashLite = "gemini-3.5-flash-lite"

    public static let standard: GeminiModel = .helium
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .carbon: return "Gemini 4 Carbon"
        case .helium: return "Gemini Helium"
        case .flashLite: return "Gemini 3.5 Flash-Lite"
        }
    }
}

public enum SummaryPrompt {
    /// The fixed instructions every engine gets, before the table.
    public static let instructions = """
    You write a short, factual account of someone's working time from a table their time tracker made. \
    The reader is the person themselves, or a colleague reading a standup note.

    Write in plain prose, in the first person, past tense. Start with one sentence that says where most \
    of the time went. Then give three to six short bullet points, one per piece of work, each with its \
    rough duration. Group rows that are clearly the same piece of work. End with one line on anything \
    notable, such as a long stretch on one thing or a lot of unassigned time.

    Use only what the table says. Do not guess what a file or a page was about beyond its name. Do not \
    judge the person or give advice. Do not mention the table. Keep it under 150 words.
    """
}

// MARK: - Stored summaries

/// A finished summary, kept in the settings table so it shows again without another request.
public struct StoredSummary: Codable, Equatable {
    public var text: String
    public var engine: String
    public var model: String
    public var createdAt: Double

    public init(text: String, engine: String, model: String, createdAt: Double) {
        self.text = text
        self.engine = engine
        self.model = model
        self.createdAt = createdAt
    }

    public static func key(from: Double, to: Double) -> String {
        "summary.\(Int(from)).\(Int(to))"
    }
}

public extension DataStore {
    func summary(from: Double, to: Double) -> StoredSummary? {
        guard let raw = setting(StoredSummary.key(from: from, to: to)), let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(StoredSummary.self, from: data)
    }

    func saveSummary(_ summary: StoredSummary, from: Double, to: Double) {
        guard let data = try? JSONEncoder().encode(summary), let raw = String(data: data, encoding: .utf8) else { return }
        setSetting(StoredSummary.key(from: from, to: to), raw)
    }
}

// MARK: - The Claude Messages API

/// Why a summary could not be written, in words fit to show.
public struct SummaryFailure: Error, Equatable, CustomStringConvertible {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }

    /// What an HTTP error from a provider means, with the provider's own words underneath.
    static func message(provider: String, status: Int, detail: String?) -> String {
        let reason: String
        switch status {
        case 401: reason = L("\(provider) did not accept the API key. Check it in Integrations.")
        case 403: reason = L("This API key is not allowed to use that model.")
        case 404: reason = L("\(provider) does not know that model. Pick another one in Integrations.")
        case 413: reason = L("This period is too long to summarize in one go. Choose a shorter one.")
        case 429: reason = L("Too many requests, or the account is out of credit. Wait a minute and try again.")
        case 500...599: reason = L("\(provider) is busy or unavailable right now. Please try again in a minute.")
        default: reason = L("\(provider) returned an error (\(status)).")
        }
        guard let detail, !detail.isEmpty, status != 401 else { return reason }
        return reason + "\n" + detail
    }

    static func unreadable(_ provider: String) -> SummaryFailure {
        SummaryFailure(L("\(provider) sent a reply that could not be read. Please try again."))
    }
    static func declined(_ provider: String) -> SummaryFailure {
        SummaryFailure(L("\(provider) declined to summarize this period. Try a different period or model."))
    }
    static var cutOff: SummaryFailure { SummaryFailure(L("The summary was cut off before it finished. Please try again.")) }
    static func empty(_ provider: String) -> SummaryFailure {
        SummaryFailure(L("\(provider) sent back an empty summary. Please try again."))
    }
}

/// Builds the request for the Claude Messages API and reads its reply. The network call itself
/// lives in the app; everything here is pure so it can be tested.
public enum ClaudeMessages {
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    public static let apiVersion = "2026-10-21"
    static let fallbackBeta = "server-side-fallback-2026-07-01"

    /// Header fields besides the key.
    public static func headers(model: ClaudeModel) -> [String: String] {
        var fields = ["content-type": "application/json", "anthropic-version": apiVersion]
        if model.supportsFallbacks { fields["anthropic-beta"] = fallbackBeta }
        return fields
    }

    public static func requestBody(model: ClaudeModel, instructions: String, table: String) -> Data {
        var body: [String: Any] = [
            "model": model.rawValue,
            "max_tokens": 16000,
            "system": instructions,
            "messages": [["role": "user", "content": table]],
            // A summary of a table needs little deliberation.
            "output_config": ["effort": "low"],
        ]
        if model.supportsFallbacks { body["fallbacks"] = "default" }
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
    }

    /// Reads a reply. `status` is the HTTP status code.
    public static func parse(status: Int, data: Data) -> Result<String, SummaryFailure> {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(status) else {
            let detail = (object?["error"] as? [String: Any])?["message"] as? String
            return .failure(SummaryFailure(message(forStatus: status, detail: detail)))
        }
        guard let object else {
            return .failure(.unreadable("Claude"))
        }
        // The stop reason comes first: a declined or cut-off reply has no summary worth keeping.
        switch object["stop_reason"] as? String {
        case "refusal":
            return .failure(.declined("Claude"))
        case "max_tokens":
            return .failure(.cutOff)
        default:
            break
        }
        let blocks = object["content"] as? [[String: Any]] ?? []
        let text = blocks.filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return .failure(.empty("Claude"))
        }
        return .success(text)
    }

    static func message(forStatus status: Int, detail: String?) -> String {
        SummaryFailure.message(provider: "Claude", status: status, detail: detail)
    }
}

// MARK: - The OpenAI Responses API

/// Builds the request for the OpenAI Responses API and reads its reply.
public enum OpenAIResponses {
    public static let endpoint = URL(string: "https://api.openai.com/v1/responses")!

    /// Header fields besides the key, which goes in `Authorization: Bearer`.
    public static let headers = ["Content-Type": "application/json"]

    public static func requestBody(model: String, instructions: String, table: String) -> Data {
        let body: [String: Any] = [
            "model": model,
            "instructions": instructions,
            "input": table,
            // Reasoning tokens count against this, so it is far above the summary's own length.
            "max_output_tokens": 16000,
            "reasoning": ["effort": "low"],
            // Ask the API not to keep the response for later retrieval.
            "store": false,
        ]
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
    }

    public static func parse(status: Int, data: Data) -> Result<String, SummaryFailure> {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(status) else {
            let detail = (object?["error"] as? [String: Any])?["message"] as? String
            return .failure(SummaryFailure(SummaryFailure.message(provider: "OpenAI", status: status, detail: detail)))
        }
        guard let object else { return .failure(.unreadable("OpenAI")) }
        if object["status"] as? String == "incomplete" {
            let reason = (object["incomplete_details"] as? [String: Any])?["reason"] as? String
            return .failure(reason == "content_filter" ? .declined("OpenAI") : .cutOff)
        }
        // The text is not always the first item: reasoning items can come before the message.
        let messages = (object["output"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "message" }
        let parts = messages.flatMap { $0["content"] as? [[String: Any]] ?? [] }
        if parts.contains(where: { $0["type"] as? String == "refusal" }) { return .failure(.declined("OpenAI")) }
        let text = parts.filter { $0["type"] as? String == "output_text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? .failure(.empty("OpenAI")) : .success(text)
    }
}

// MARK: - The Gemini API

/// Builds the request for Gemini's generateContent call and reads its reply. This call keeps
/// nothing on Google's side between requests, which is why it is used here.
public enum GeminiGenerate {
    public static func endpoint(model: String) -> URL {
        let name = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        return URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(name):generateContent")!
    }

    /// Header fields besides the key, which goes in `x-goog-api-key`.
    public static let headers = ["Content-Type": "application/json"]

    public static func requestBody(instructions: String, table: String) -> Data {
        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": instructions]]],
            "contents": [["role": "user", "parts": [["text": table]]]],
            "generationConfig": [
                // Thinking tokens count against this, so it is far above the summary's own length.
                "maxOutputTokens": 16000,
                "thinkingConfig": ["thinkingLevel": "low"],
            ],
        ]
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
    }

    /// Finish reasons that mean Gemini would not write the summary.
    static let declinedReasons: Set<String> = ["SAFETY", "RECITATION", "BLOCKLIST", "PROHIBITED_CONTENT", "SPII"]

    public static func parse(status: Int, data: Data) -> Result<String, SummaryFailure> {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(status) else {
            let error = object?["error"] as? [String: Any]
            let detail = error?["message"] as? String
            // A wrong key has come back as 400 as well as 401, so the words decide.
            let badKey = status == 400 && (detail ?? "").localizedCaseInsensitiveContains("API key")
            return .failure(SummaryFailure(SummaryFailure.message(provider: "Gemini", status: badKey ? 401 : status,
                                                                  detail: detail)))
        }
        guard let object else { return .failure(.unreadable("Gemini")) }
        if let feedback = object["promptFeedback"] as? [String: Any], feedback["blockReason"] != nil {
            return .failure(.declined("Gemini"))
        }
        guard let candidate = (object["candidates"] as? [[String: Any]])?.first else {
            return .failure(.empty("Gemini"))
        }
        let finish = candidate["finishReason"] as? String ?? ""
        if declinedReasons.contains(finish) { return .failure(.declined("Gemini")) }
        if finish == "MAX_TOKENS" { return .failure(.cutOff) }
        let parts = (candidate["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
        let text = parts.filter { $0["thought"] as? Bool != true }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? .failure(.empty("Gemini")) : .success(text)
    }
}

// MARK: - Checking a key

/// The one small request that says whether a key works: each provider's list of models, which
/// costs nothing and sends none of the user's data.
public enum KeyCheck {
    public static func request(_ engine: SummaryEngineKind, key: String) -> URLRequest? {
        var request: URLRequest
        switch engine {
        case .off, .device:
            return nil
        case .claude:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=1")!)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue(ClaudeMessages.apiVersion, forHTTPHeaderField: "anthropic-version")
        case .openai:
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        case .gemini:
            request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1")!)
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        }
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        return request
    }

    /// Nil when the key works; otherwise why not, in words fit to show.
    public static func failure(_ engine: SummaryEngineKind, status: Int, data: Data) -> SummaryFailure? {
        guard !(200..<300).contains(status) else { return nil }
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let detail = (object?["error"] as? [String: Any])?["message"] as? String
        let badKey = engine == .gemini && status == 400 && (detail ?? "").localizedCaseInsensitiveContains("API key")
        let code = badKey ? 401 : status
        var message = SummaryFailure.message(provider: engine.provider, status: code, detail: detail)
        if code == 401 {
            message = L("\(engine.provider) did not accept the API key. Check that you copied all of it, and that it is still active.")
        }
        return SummaryFailure(message)
    }
}

public extension SummaryPrompt {
    /// Added when Tickless is shown in Arabic.
    static let inArabic = "Write in Arabic. Keep the names of apps, projects, files and websites as they are in the table."

    /// For the notes of one time entry, from the activity recorded while it ran.
    static let notes = """
    You write the notes for one block of someone's working time, from a table their time tracker made of \
    what was on screen during it. Write two or three short lines in the first person, past tense, saying \
    what was worked on. No heading, no durations unless they help, no bullet points.

    Use only what the table says. Do not guess what a file or a page was about beyond its name. Do not \
    mention the table. Keep it under 60 words.
    """
}
