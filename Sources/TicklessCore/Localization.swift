import Foundation

/// A language Tickless is written in.
public enum Language: String, CaseIterable, Sendable {
    case english = "en"
    case arabic = "ar"

    public var isRightToLeft: Bool { self == .arabic }

    /// The language to use for a list of preferred ones, best first, such as macOS keeps in `AppleLanguages`.
    public static func best(for preferences: [String]) -> Language {
        let match = Bundle.preferredLocalizations(from: allCases.map(\.rawValue), forPreferences: preferences).first
        return match.flatMap(Language.init) ?? .english
    }
}

/// What the person picked in Settings: a language, or whatever macOS uses.
public enum LanguageChoice: String, CaseIterable, Identifiable, Sendable {
    case system, english, arabic
    public var id: String { rawValue }

    public var language: Language? {
        switch self {
        case .system: return nil
        case .english: return .english
        case .arabic: return .arabic
        }
    }

    /// Reads the choice back from the app's own `AppleLanguages`, which is also where System
    /// Settings keeps a language chosen for one app. Nil means none was chosen.
    public init(appLanguages: [String]?) {
        guard let first = appLanguages?.first else { self = .system; return }
        switch Locale.Language(identifier: first).languageCode?.identifier {
        case "en": self = .english
        case "ar": self = .arabic
        default: self = .system
        }
    }
}

/// Text for the screen, in the language in use. The English text is the key, so the code reads
/// as English and anything without a translation shows in English.
///
/// Only the app sets the language. The MCP server never does, so what it sends stays English,
/// as do CSV exports and feedback reports, which other people and programs read.
public enum L10n {
    private static let lock = NSLock()
    private static var storedLanguage = Language.english
    private static var storedLocale = locale(for: .english)

    public static var language: Language {
        get { lock.withLock { storedLanguage } }
        set {
            let locale = locale(for: newValue)
            lock.withLock {
                storedLanguage = newValue
                storedLocale = locale
            }
        }
    }

    /// For dates and numbers: the language in use, with the person's own region and clock.
    public static var locale: Locale { lock.withLock { storedLocale } }

    static func locale(for language: Language, current: Locale = .current) -> Locale {
        if language == .english && current.language.languageCode?.identifier == "en" { return current }
        var parts = Locale.Components(locale: current)
        parts.languageComponents = Locale.Language.Components(identifier: language.rawValue)
        parts.languageComponents.region = current.region
        parts.hourCycle = current.hourCycle
        // Durations, clocks and totals are set in one column of figures, so all use the same digits.
        parts.numberingSystem = Locale.NumberingSystem("latn")
        return Locale(components: parts)
    }

    /// The translation of a fixed English text, such as a label kept in a model.
    /// Anything after `##` tells two uses of the same English word apart, and is never shown.
    public static func text(_ english: String, in language: Language = language) -> String {
        if language == .arabic, let arabic = Arabic.table[english] { return arabic }
        guard let note = english.range(of: "##") else { return english }
        return String(english[..<note.lowerBound])
    }

    /// Puts arguments into a template at `{1}`, `{2}` and so on.
    static func fill(_ template: String, _ arguments: [String], isolate: Bool) -> String {
        guard !arguments.isEmpty else { return template }
        var out = ""
        var rest = Substring(template)
        while let open = rest.firstIndex(of: "{") {
            out += rest[..<open]
            let after = rest.index(after: open)
            if let close = rest[after...].firstIndex(of: "}"), let number = Int(rest[after..<close]),
               arguments.indices.contains(number - 1) {
                let value = arguments[number - 1]
                // A Latin name inside an Arabic sentence is set apart, so punctuation around it stays put.
                out += isolate && value.hasLatin ? "\u{2068}\(value)\u{2069}" : value
                rest = rest[rest.index(after: close)...]
            } else {
                out += "{"
                rest = rest[after...]
            }
        }
        return out + rest
    }

    /// Text takes its direction from its first letter, and one set apart does not count. Arabic that
    /// opens with a Latin name or a set-apart value gets an unseen mark, so it still runs from the right.
    public static func reading(_ text: String, in language: Language = language) -> String {
        guard language == .arabic, text.hasArabic || text.contains("\u{2068}") else { return text }
        var depth = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x2068: depth += 1
            case 0x2069: depth -= 1
            default:
                if depth == 0 && scalar.properties.isAlphabetic {
                    return String(scalar).hasArabic ? text : "\u{200F}\(text)"
                }
            }
        }
        return "\u{200F}\(text)"
    }

    // MARK: Counts

    /// Things the app counts out loud. Arabic has its own form for one, two, a few and many.
    public enum Noun: CaseIterable {
        case minutes, projects, rules, apps, websites, pages, windows, records, entries, activities
        case rounds, switches, tools, shorterItems

        var english: (one: String, other: String) {
            switch self {
            case .minutes: return ("{1} min", "{1} min")
            case .projects: return ("{1} project", "{1} projects")
            case .rules: return ("{1} rule", "{1} rules")
            case .apps: return ("{1} app", "{1} apps")
            case .websites: return ("{1} website", "{1} websites")
            case .pages: return ("{1} page", "{1} pages")
            case .windows: return ("{1} window", "{1} windows")
            case .records: return ("{1} record", "{1} records")
            case .entries: return ("{1} entry", "{1} entries")
            case .activities: return ("{1} activity", "{1} activities")
            case .rounds: return ("{1} round", "{1} rounds")
            case .switches: return ("{1} switch", "{1} switches")
            case .tools: return ("{1} tool", "{1} tools")
            case .shorterItems: return ("{1} shorter item", "{1} shorter items")
            }
        }
    }

    enum PluralForm { case one, two, few, many, other }

    /// Unicode's plural rule for Arabic whole numbers. Zero reads like a hundred here.
    static func arabicForm(_ count: Int) -> PluralForm {
        switch (count, count % 100) {
        case (1, _): return .one
        case (2, _): return .two
        case (_, 3...10): return .few
        case (_, 11...99): return .many
        default: return .other
        }
    }

    /// "1 project", "3 projects".
    public static func count(_ count: Int, _ noun: Noun, in language: Language = language) -> String {
        let template: String
        if language == .arabic {
            template = Arabic.form(noun, arabicForm(count))
        } else {
            template = count == 1 ? noun.english.one : noun.english.other
        }
        return fill(template, [String(count)], isolate: false)
    }

    // MARK: Time and numbers

    /// `Format.duration` for the screen: "2h 05m", or the same with Arabic unit letters.
    public static func duration(_ seconds: Double, in language: Language = language) -> String {
        guard language == .arabic else { return Format.duration(seconds) }
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total) ث" }
        let h = total / 3600, m = (total % 3600) / 60
        return h == 0 ? "\(m) د" : "\(h) س " + String(format: "%02d", m) + " د"
    }

    /// A duration where anything under a minute reads as none.
    public static func total(_ seconds: Double) -> String {
        seconds < 60 ? (language == .arabic ? "0 د" : "0m") : duration(seconds)
    }

    /// "9:41 AM"
    public static func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale))
    }

    /// "18 Dec 2026 at 9:41 AM"
    public static func dateAndTime(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale))
    }

    /// The start of a date style in the language in use: add the parts to show.
    public static var date: Date.FormatStyle { .dateTime.locale(locale) }

    /// A number style in the language in use.
    public static var number: FloatingPointFormatStyle<Double> { .init(locale: locale) }

    /// The person's calendar, naming days in the language in use.
    public static var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = locale
        return calendar
    }
}

/// A piece of English text with its values taken out: `"Hello \(name)"` becomes `Hello {1}`.
public struct Phrase: ExpressibleByStringInterpolation {
    public let key: String
    public let arguments: [String]

    public init(stringLiteral value: String) {
        key = value
        arguments = []
    }

    public init(stringInterpolation: StringInterpolation) {
        key = stringInterpolation.key
        arguments = stringInterpolation.arguments
    }

    func text(in language: Language) -> String {
        L10n.reading(L10n.fill(L10n.text(key, in: language), arguments, isolate: language == .arabic), in: language)
    }

    public struct StringInterpolation: StringInterpolationProtocol {
        var key = ""
        var arguments: [String] = []

        public init(literalCapacity: Int, interpolationCount: Int) {}
        public mutating func appendLiteral(_ literal: String) { key += literal }
        public mutating func appendInterpolation(_ value: String) { append(value) }
        public mutating func appendInterpolation(_ value: Int) { append(String(value)) }

        private mutating func append(_ value: String) {
            arguments.append(value)
            key += "{\(arguments.count)}"
        }
    }
}

/// Text for the screen in the language in use. A test reads the source for every `L("…")` and
/// fails when one has no Arabic.
public func L(_ phrase: Phrase) -> String {
    phrase.text(in: L10n.language)
}

public extension String {
    /// True when the text has Arabic letters, which join up and must not be spaced apart.
    var hasArabic: Bool {
        unicodeScalars.contains { (0x0600...0x06FF).contains($0.value) || (0x0750...0x077F).contains($0.value) }
    }

    internal var hasLatin: Bool {
        unicodeScalars.contains { $0.isASCII && $0.properties.isAlphabetic }
    }
}

public extension ProjectTree {
    /// A project's name for the screen.
    func shownName(_ id: Int64?) -> String {
        guard let id, byID[id] != nil else { return L("Unassigned") }
        return name(id)
    }

    /// A project's path for the screen. The arrow would point the wrong way in Arabic.
    func shownPath(_ id: Int64?) -> String {
        guard let id, byID[id] != nil else { return L("Unassigned") }
        let path = path(id)
        return L10n.language == .arabic ? path.replacingOccurrences(of: " ▸ ", with: " / ") : path
    }
}
