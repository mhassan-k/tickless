import Foundation
import Security
import TicklessCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The only secrets Tickless keeps: the user's own API keys, one per provider, in the login keychain.
enum Keychain {
    static let service = "app.tickless.Tickless"

    /// The keychain account that holds a provider's key, or nil for an engine that needs none.
    static func account(for engine: SummaryEngineKind) -> String? {
        switch engine {
        case .off, .device: return nil
        case .claude: return "anthropic-api-key"
        case .openai: return "openai-api-key"
        case .gemini: return "gemini-api-key"
        }
    }

    private static func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    /// Whether something is stored, without reading it. This never makes macOS ask for permission.
    static func exists(_ account: String) -> Bool {
        var q = query(account)
        q[kSecMatchLimit] = kSecMatchLimitOne
        q[kSecReturnAttributes] = true
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }

    static func read(_ account: String) -> String? {
        var q = query(account)
        q[kSecMatchLimit] = kSecMatchLimitOne
        q[kSecReturnData] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// `label` is the name the Keychain Access app shows for the item.
    @discardableResult
    static func save(_ value: String, account: String, label: String) -> Bool {
        SecItemDelete(query(account) as CFDictionary)
        var q = query(account)
        q[kSecValueData] = Data(value.utf8)
        q[kSecAttrLabel] = label
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}

/// Whether the model built into macOS can be used, and if not, why.
enum DeviceModelStatus: Equatable {
    case ready
    case unavailable(String)

    var isReady: Bool { self == .ready }
}

/// Writes a summary with the engine the user chose.
enum Summarizer {
    /// How many rows of detail an engine is given. The model built into macOS reads far less at once.
    static func rowLimit(_ engine: SummaryEngineKind) -> Int {
        engine == .device ? 24 : 60
    }

    static var deviceStatus: DeviceModelStatus {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .ready
            case .unavailable(.deviceNotEligible):
                return .unavailable(L("This Mac does not support Apple Intelligence."))
            case .unavailable(.appleIntelligenceNotEnabled):
                return .unavailable(L("Turn on Apple Intelligence in System Settings to use this."))
            case .unavailable(.modelNotReady):
                return .unavailable(L("macOS is still downloading the model. Try again later."))
            case .unavailable:
                return .unavailable(L("The model built into macOS is not available right now."))
            }
        }
        #endif
        return .unavailable(L("This needs macOS 26 or later with Apple Intelligence."))
    }

    /// The instructions as they are sent: a summary comes back in the language Tickless is shown in.
    /// The model on this Mac is only asked for a language it says it can write.
    static func instructions(_ base: String, for engine: SummaryEngineKind) -> String {
        guard L10n.language == .arabic else { return base }
        if engine == .device {
            #if canImport(FoundationModels)
            guard #available(macOS 26.0, *),
                  SystemLanguageModel.default.supportedLanguages.contains(where: { $0.languageCode == .arabic })
            else { return base }
            #else
            return base
            #endif
        }
        return base + "\n\n" + SummaryPrompt.inArabic
    }

    /// `model` is the provider's model id; the engines on this Mac ignore it.
    static func run(engine: SummaryEngineKind, model: String, table: String,
                    instructions: String = SummaryPrompt.instructions) async -> Result<String, SummaryFailure> {
        let instructions = Self.instructions(instructions, for: engine)
        switch engine {
        case .off:
            return .failure(SummaryFailure(L("No AI provider is chosen. Choose one in Integrations.")))
        case .device:
            return await onDevice(table, instructions: instructions)
        case .claude, .openai, .gemini:
            return await cloud(engine, model: model, table: table, instructions: instructions)
        }
    }

    // MARK: - On this Mac

    private static func onDevice(_ table: String, instructions: String) async -> Result<String, SummaryFailure> {
        if case .unavailable(let reason) = deviceStatus { return .failure(SummaryFailure(reason)) }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            do {
                let session = LanguageModelSession(instructions: instructions)
                let reply = try await session.respond(to: table)
                let text = reply.content.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty
                    ? .failure(SummaryFailure(L("The model sent back an empty summary. Please try again.")))
                    : .success(text)
            } catch let error as LanguageModelSession.GenerationError {
                switch error {
                case .exceededContextWindowSize:
                    return .failure(SummaryFailure(L("This period is too long for the model on this Mac. Choose a shorter one.")))
                case .guardrailViolation, .refusal:
                    return .failure(SummaryFailure(L("The model on this Mac declined to summarize this period.")))
                case .unsupportedLanguageOrLocale:
                    return .failure(SummaryFailure(L("The model on this Mac does not support the language of this activity.")))
                default:
                    return .failure(SummaryFailure(L("The model on this Mac could not write a summary.") + "\n" + error.localizedDescription))
                }
            } catch {
                return .failure(SummaryFailure(L("The model on this Mac could not write a summary.") + "\n" + error.localizedDescription))
            }
        }
        #endif
        return .failure(SummaryFailure(L("This needs macOS 26 or later with Apple Intelligence.")))
    }

    // MARK: - With your own key

    /// No cache and no cookies: a request leaves nothing behind on disk.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 120
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    /// The one request a summary makes: the instructions and the table, to the chosen provider.
    private static func request(_ engine: SummaryEngineKind, model: String, key: String, table: String,
                                instructions: String) -> URLRequest? {
        var request: URLRequest
        switch engine {
        case .off, .device:
            return nil
        case .claude:
            guard let claude = ClaudeModel(rawValue: model) else { return nil }
            request = URLRequest(url: ClaudeMessages.endpoint)
            for (field, value) in ClaudeMessages.headers(model: claude) { request.setValue(value, forHTTPHeaderField: field) }
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.httpBody = ClaudeMessages.requestBody(model: claude, instructions: instructions, table: table)
        case .openai:
            request = URLRequest(url: OpenAIResponses.endpoint)
            for (field, value) in OpenAIResponses.headers { request.setValue(value, forHTTPHeaderField: field) }
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            request.httpBody = OpenAIResponses.requestBody(model: model, instructions: instructions, table: table)
        case .gemini:
            request = URLRequest(url: GeminiGenerate.endpoint(model: model))
            for (field, value) in GeminiGenerate.headers { request.setValue(value, forHTTPHeaderField: field) }
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            request.httpBody = GeminiGenerate.requestBody(instructions: instructions, table: table)
        }
        request.httpMethod = "POST"
        return request
    }

    private static func parse(_ engine: SummaryEngineKind, status: Int, data: Data) -> Result<String, SummaryFailure> {
        switch engine {
        case .openai: return OpenAIResponses.parse(status: status, data: data)
        case .gemini: return GeminiGenerate.parse(status: status, data: data)
        default: return ClaudeMessages.parse(status: status, data: data)
        }
    }

    private static func cloud(_ engine: SummaryEngineKind, model: String, table: String,
                              instructions: String) async -> Result<String, SummaryFailure> {
        let provider = engine.provider
        guard let key = savedKey(engine) else {
            return .failure(SummaryFailure(L("Add your \(provider) API key in Integrations first.")))
        }
        guard let request = request(engine, model: model, key: key, table: table, instructions: instructions) else {
            return .failure(SummaryFailure(L("\(provider) does not know that model. Pick another one in Integrations.")))
        }
        switch await send(request, provider: provider) {
        case .success(let (status, data)): return parse(engine, status: status, data: data)
        case .failure(let failure): return .failure(failure)
        }
    }

    static func savedKey(_ engine: SummaryEngineKind) -> String? {
        guard let account = Keychain.account(for: engine), let key = Keychain.read(account), !key.isEmpty else { return nil }
        return key
    }

    /// Sends one request and hands back the status and body, or why nothing came back.
    static func send(_ request: URLRequest, provider: String) async -> Result<(Int, Data), SummaryFailure> {
        do {
            let (data, response) = try await session.data(for: request)
            return .success(((response as? HTTPURLResponse)?.statusCode ?? 0, data))
        } catch let error as URLError where error.code == .notConnectedToInternet || error.code == .networkConnectionLost {
            return .failure(SummaryFailure(L("This Mac is offline, so \(provider) could not be reached.")))
        } catch let error as URLError where error.code == .timedOut {
            return .failure(SummaryFailure(L("\(provider) took too long to answer. Please try again.")))
        } catch {
            return .failure(SummaryFailure(L("\(provider) could not be reached.") + "\n" + error.localizedDescription))
        }
    }

    /// Asks the provider whether a key works. Nil means it does.
    static func check(_ engine: SummaryEngineKind, key: String) async -> SummaryFailure? {
        guard let request = KeyCheck.request(engine, key: key) else { return nil }
        switch await send(request, provider: engine.provider) {
        case .success(let (status, data)): return KeyCheck.failure(engine, status: status, data: data)
        case .failure(let failure): return failure
        }
    }
}
