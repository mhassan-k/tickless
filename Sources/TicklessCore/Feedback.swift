import Foundation

/// What a person is writing in about.
public enum FeedbackKind: String, CaseIterable, Identifiable {
    case problem, idea, other

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .problem: return "Something is wrong"
        case .idea: return "An idea"
        case .other: return "Something else"
        }
    }

    /// The repository label for the issue. GitHub applies it only when the sender may set labels.
    public var issueLabel: String {
        switch self {
        case .problem: return "bug"
        case .idea: return "enhancement"
        case .other: return "question"
        }
    }

    /// The issue title when the message gives none.
    var defaultTitle: String {
        switch self {
        case .problem: return "Problem report"
        case .idea: return "Idea"
        case .other: return "Feedback"
        }
    }
}

/// Counts that describe how Tickless is set up and used. It holds nothing that was recorded:
/// no window titles, addresses, app names, file paths, project names or rule keywords.
public struct UsageSummary: Equatable {
    public var projects = 0
    public var rules = 0
    public var exclusions = 0
    /// Recorded blocks of activity.
    public var activities = 0
    /// Blocks the person filed under a project themselves.
    public var filedByHand = 0
    public var entries = 0
    /// Time entries given any billing status other than Undetermined.
    public var entriesWithBilling = 0
    /// Distinct local days with recorded activity in the 30 days before the summary was taken.
    public var daysTrackedLast30 = 0
    /// Start of the oldest recorded activity, in seconds since 1970.
    public var firstTracked: Double?
    /// How often each screen was opened, keyed by the screen's identifier.
    public var screensOpened: [String: Int] = [:]

    public init() {}
}

/// Facts about this Mac and this copy of Tickless that only the app can know.
public struct FeedbackContext: Equatable {
    public var appVersion: String
    public var macOS: String
    public var architecture: String
    public var paused: Bool
    public var idleMinutes: Int
    public var countMediaAsActive: Bool
    public var opensAtLogin: Bool
    public var accessibilityGranted: Bool
    /// One line per browser seen this session, such as "Safari reading addresses".
    public var browsers: [String]
    /// Screens in the order they appear in the app, with their display names.
    public var screens: [(id: String, label: String)]
    /// When Tickless last quit unexpectedly, in seconds since 1970, if it did so recently.
    public var lastCrash: Double?

    public init(appVersion: String, macOS: String, architecture: String, paused: Bool, idleMinutes: Int,
                countMediaAsActive: Bool, opensAtLogin: Bool, accessibilityGranted: Bool, browsers: [String],
                screens: [(id: String, label: String)], lastCrash: Double?) {
        self.appVersion = appVersion
        self.macOS = macOS
        self.architecture = architecture
        self.paused = paused
        self.idleMinutes = idleMinutes
        self.countMediaAsActive = countMediaAsActive
        self.opensAtLogin = opensAtLogin
        self.accessibilityGranted = accessibilityGranted
        self.browsers = browsers
        self.screens = screens
        self.lastCrash = lastCrash
    }

    public static func == (a: FeedbackContext, b: FeedbackContext) -> Bool {
        a.appVersion == b.appVersion && a.macOS == b.macOS && a.architecture == b.architecture
            && a.paused == b.paused && a.idleMinutes == b.idleMinutes
            && a.countMediaAsActive == b.countMediaAsActive && a.opensAtLogin == b.opensAtLogin
            && a.accessibilityGranted == b.accessibilityGranted && a.browsers == b.browsers
            && a.screens.map(\.id) == b.screens.map(\.id) && a.screens.map(\.label) == b.screens.map(\.label)
            && a.lastCrash == b.lastCrash
    }
}

/// A message written in the app, ready to be sent by the person through GitHub or any other way.
/// Tickless itself sends nothing: the app only opens a link or copies text.
public struct FeedbackReport {
    /// Messages longer than this are cut when typed.
    public static let maxMessageLength = 4000
    /// Above roughly 8 KB GitHub refuses the address, so links are kept under this.
    public static let maxURLLength = 7500
    public static let repository = "mhassan-k/tickless"

    public var kind: FeedbackKind
    public var message: String
    public var includeDetails: Bool
    public var context: FeedbackContext
    public var usage: UsageSummary
    /// The moment the report is made, in seconds since 1970. Days are counted from here.
    public var now: Double

    public init(kind: FeedbackKind, message: String, includeDetails: Bool = true, context: FeedbackContext,
                usage: UsageSummary, now: Double = Date().timeIntervalSince1970) {
        self.kind = kind
        self.message = message
        self.includeDetails = includeDetails
        self.context = context
        self.usage = usage
        self.now = now
    }

    private var trimmedMessage: String { message.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// True once there is something to send.
    public var canSend: Bool { !trimmedMessage.isEmpty }

    /// The details exactly as they are shown in the app and as they appear in the report.
    public var detailsText: String {
        let c = context
        let u = usage
        var lines: [String] = []
        lines.append("Tickless \(c.appVersion) · macOS \(c.macOS) · \(c.architecture)")

        var tracking = [c.paused ? "Tracking: paused" : "Tracking: on", "idle after \(c.idleMinutes) min"]
        tracking.append(c.countMediaAsActive ? "video and calls count" : "video and calls do not count")
        tracking.append(c.opensAtLogin ? "opens at login" : "does not open at login")
        lines.append(tracking.joined(separator: " · "))

        lines.append("Window titles: " + (c.accessibilityGranted ? "allowed" : "not allowed"))
        lines.append("Browsers: " + (c.browsers.isEmpty ? "none seen this session" : c.browsers.joined(separator: ", ")))
        lines.append("Set up: \(Self.count(u.projects, "project")), \(Self.count(u.rules, "rule")), "
                     + Self.count(u.exclusions, "never-track item"))

        if let first = u.firstTracked {
            let days = max(1, Int(((now - first) / 86400).rounded(.up)))
            lines.append("Used: \(Self.count(days, "day")) since the first recorded activity, "
                         + "tracked on \(u.daysTrackedLast30) of the last 30 days")
        } else {
            lines.append("Used: no activity recorded yet")
        }
        lines.append("Activity: \(Self.count(u.activities, "block")), \(u.filedByHand) filed by hand")
        lines.append("Time entries: \(u.entries), \(u.entriesWithBilling) with a billing status")

        let screens = c.screens.map { "\($0.label) \(u.screensOpened[$0.id] ?? 0)" }
        if !screens.isEmpty { lines.append("Screens opened: " + screens.joined(separator: ", ")) }

        if let crash = c.lastCrash {
            lines.append("Last unexpected quit: " + Self.isoDay(crash))
        } else {
            lines.append("Last unexpected quit: none in the last 30 days")
        }
        return lines.joined(separator: "\n")
    }

    /// The first line of the message, shortened, or a plain title for the kind.
    public var title: String {
        let firstLine = trimmedMessage.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let words = firstLine.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return kind.defaultTitle }
        return words.count > 72 ? String(words.prefix(71)) + "…" : words
    }

    /// The issue body: the message, then the details if the person chose to include them.
    public var body: String { body(message: trimmedMessage) }

    private func body(message: String) -> String {
        var text = message
        if includeDetails {
            text += "\n\n---\n\n<details><summary>Details from the app</summary>\n\n```\n"
            text += detailsText
            text += "\n```\n\n</details>"
        }
        return text
    }

    /// Everything, for the clipboard: the title on top, then the body.
    public var plainText: String { title + "\n\n" + body }

    /// A link that opens a new GitHub issue with the title, body and label filled in.
    /// When the message is too long for a link, it is cut and `truncated` is true:
    /// the caller should put `plainText` on the clipboard and say so.
    public func issueURL() -> (url: URL, truncated: Bool) {
        let full = issueURL(message: trimmedMessage)
        if full.absoluteString.count <= Self.maxURLLength { return (full, false) }

        let note = "\n\n(The message was too long for a link. The full text is on the clipboard: paste it here.)"
        let characters = Array(trimmedMessage)
        var low = 0, high = characters.count
        // The longest beginning of the message that still fits.
        while low < high {
            let mid = (low + high + 1) / 2
            let candidate = issueURL(message: String(characters.prefix(mid)) + note)
            if candidate.absoluteString.count <= Self.maxURLLength { low = mid } else { high = mid - 1 }
        }
        return (issueURL(message: String(characters.prefix(low)) + note), true)
    }

    private func issueURL(message: String) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "github.com"
        components.path = "/\(Self.repository)/issues/new"
        components.percentEncodedQueryItems = [
            URLQueryItem(name: "title", value: Self.encode(title)),
            URLQueryItem(name: "body", value: Self.encode(body(message: message))),
            URLQueryItem(name: "labels", value: Self.encode(kind.issueLabel)),
        ]
        return components.url!
    }

    /// Characters safe in a query value. `+`, `&`, `=` and `#` are encoded, unlike in `urlQueryAllowed`.
    private static let queryValueAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: Unicode.Scalar(0)..<Unicode.Scalar(128)))
        set.insert(charactersIn: "-._~")
        return set
    }()

    private static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? ""
    }

    private static func count(_ n: Int, _ noun: String) -> String {
        "\(n) \(noun)\(n == 1 ? "" : "s")"
    }

    /// A day as 2026-12-18 in the local time zone: the same in every language.
    private static func isoDay(_ t: Double) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date(timeIntervalSince1970: t))
    }
}
