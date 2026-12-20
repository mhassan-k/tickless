import Foundation
import Security
import TicklessCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The one secret Tickless keeps: the user's own Claude API key, in the login keychain.
enum Keychain {
    static let service = "app.tickless.Tickless"
    static let claudeKey = "anthropic-api-key"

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

    @discardableResult
    static func save(_ value: String, account: String) -> Bool {
        SecItemDelete(query(account) as CFDictionary)
        var q = query(account)
        q[kSecValueData] = Data(value.utf8)
        q[kSecAttrLabel] = "Tickless: Claude API key"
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
                return .unavailable("This Mac does not support Apple Intelligence.")
            case .unavailable(.appleIntelligenceNotEnabled):
                return .unavailable("Turn on Apple Intelligence in System Settings to use this.")
            case .unavailable(.modelNotReady):
                return .unavailable("macOS is still downloading the model. Try again later.")
            case .unavailable:
                return .unavailable("The model built into macOS is not available right now.")
            }
        }
        #endif
        return .unavailable("This needs macOS 26 or later with Apple Intelligence.")
    }

    static func run(engine: SummaryEngineKind, model: ClaudeModel, table: String) async -> Result<String, SummaryFailure> {
        switch engine {
        case .off:
            return .failure(SummaryFailure("AI summaries are turned off. Choose an engine in Privacy & Settings."))
        case .device:
            return await onDevice(table)
        case .claude:
            return await claude(model: model, table: table)
        }
    }

    // MARK: - On this Mac

    private static func onDevice(_ table: String) async -> Result<String, SummaryFailure> {
        if case .unavailable(let reason) = deviceStatus { return .failure(SummaryFailure(reason)) }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            do {
                let session = LanguageModelSession(instructions: SummaryPrompt.instructions)
                let reply = try await session.respond(to: table)
                let text = reply.content.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty
                    ? .failure(SummaryFailure("The model sent back an empty summary. Please try again."))
                    : .success(text)
            } catch let error as LanguageModelSession.GenerationError {
                switch error {
                case .exceededContextWindowSize:
                    return .failure(SummaryFailure("This period is too long for the model on this Mac. Choose a shorter one."))
                case .guardrailViolation, .refusal:
                    return .failure(SummaryFailure("The model on this Mac declined to summarize this period."))
                case .unsupportedLanguageOrLocale:
                    return .failure(SummaryFailure("The model on this Mac does not support the language of this activity."))
                default:
                    return .failure(SummaryFailure("The model on this Mac could not write a summary.\n\(error.localizedDescription)"))
                }
            } catch {
                return .failure(SummaryFailure("The model on this Mac could not write a summary.\n\(error.localizedDescription)"))
            }
        }
        #endif
        return .failure(SummaryFailure("This needs macOS 26 or later with Apple Intelligence."))
    }

    // MARK: - Claude

    /// No cache and no cookies: a request leaves nothing behind on disk.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 120
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private static func claude(model: ClaudeModel, table: String) async -> Result<String, SummaryFailure> {
        guard let key = Keychain.read(Keychain.claudeKey), !key.isEmpty else {
            return .failure(SummaryFailure("Add your Claude API key in Privacy & Settings first."))
        }
        var request = URLRequest(url: ClaudeMessages.endpoint)
        request.httpMethod = "POST"
        for (field, value) in ClaudeMessages.headers(model: model) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.httpBody = ClaudeMessages.requestBody(model: model, instructions: SummaryPrompt.instructions, table: table)
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return ClaudeMessages.parse(status: status, data: data)
        } catch let error as URLError where error.code == .notConnectedToInternet || error.code == .networkConnectionLost {
            return .failure(SummaryFailure("This Mac is offline, so Claude could not be reached."))
        } catch let error as URLError where error.code == .timedOut {
            return .failure(SummaryFailure("Claude took too long to answer. Please try again."))
        } catch {
            return .failure(SummaryFailure("Claude could not be reached.\n\(error.localizedDescription)"))
        }
    }
}
