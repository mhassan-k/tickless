import Foundation

// MARK: - Titles

/// Tidies a window or tab title so the same piece of work always reads the same.
/// Without this, a spinner in a terminal tab or an unread counter in a mail tab would
/// split one stretch of work into dozens of rows.
public enum TitleCleaner {
    private static let separators = [" - ", " — ", " – ", " | "]
    private static let markers: Set<Character> = ["•", "●", "◦", "·", "*", "○", "◉"]
    /// What browsers call themselves at the end of a window title, where that differs from the app name.
    private static let aliases: [String: [String]] = [
        "firefox": ["Mozilla Firefox", "Firefox Developer Edition", "Firefox Nightly"],
        "microsoft edge": ["Microsoft\u{200B} Edge"],
        "brave browser": ["Brave"],
    ]

    public static func clean(_ raw: String, app: String) -> String {
        var title = raw.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)

        // Leading activity marks: spinners, unsaved dots, "(3)" unread counters.
        var changed = true
        while changed {
            changed = false
            guard let space = title.firstIndex(of: " ") else { break }
            let head = title[..<space]
            if isMarker(head) || isCounter(head) {
                title = String(title[title.index(after: space)...]).trimmingCharacters(in: .whitespaces)
                changed = true
            }
        }

        // Trailing "- App" and, for browsers with profiles, "- App - Profile".
        let names = [app] + (aliases[app.lowercased()] ?? [])
        outer: for name in names where !name.isEmpty {
            for separator in separators {
                guard let found = title.range(of: separator + name, options: [.backwards, .caseInsensitive]) else { continue }
                let tail = title[found.upperBound...]
                let isEnd = tail.isEmpty
                let isProfile = separators.contains { tail.hasPrefix($0) } && tail.count <= 44
                if (isEnd || isProfile) && found.lowerBound > title.startIndex {
                    title = String(title[..<found.lowerBound])
                    break outer
                }
            }
        }
        return title.trimmingCharacters(in: .whitespaces)
    }

    private static func isCounter(_ word: Substring) -> Bool {
        guard word.count >= 3, word.first == "(", word.last == ")" else { return false }
        return word.dropFirst().dropLast().allSatisfy { $0.isNumber || $0 == "+" }
    }

    private static func isMarker(_ word: Substring) -> Bool {
        guard !word.isEmpty, word.count <= 2 else { return false }
        return word.allSatisfy { character in
            if markers.contains(character) { return true }
            return character.unicodeScalars.allSatisfy { scalar in
                switch scalar.properties.generalCategory {
                case .otherSymbol, .mathSymbol, .modifierSymbol, .format, .nonspacingMark: return true
                default: return false
                }
            }
        }
    }
}

// MARK: - Breakdown

/// One period's captured activity, grouped four ways: by app, by website,
/// by window or document, and by the words that keep turning up.
public struct Breakdown {
    public struct Row: Identifiable {
        public var id: String
        public var label: String
        public var detail: String
        public var seconds: Double = 0
        public var projects: Set<Int64?> = []
        public var activityIDs: [Int64] = []
        /// Pages seen on a website, or windows seen in an app.
        public var variety: Set<String> = []
    }

    public var total: Double = 0
    public var apps: [Row] = []
    public var websites: [Row] = []
    public var windows: [Row] = []
    public var keywords: [Row] = []
    /// Rows left out of each list because they were too short to matter.
    public var hidden: (websites: Int, windows: Int, keywords: Int) = (0, 0, 0)

    public init() {}

    static let stopWords: Set<String> = [
        "the", "and", "for", "with", "from", "into", "that", "this", "your", "you", "are", "was", "not", "but",
        "all", "any", "can", "how", "what", "why", "who", "our", "out", "new", "tab", "untitled", "page", "home",
        "com", "org", "net", "www", "http", "https", "html", "htm", "php", "index", "app", "of", "to", "in", "on",
        "at", "by", "or", "an", "as", "is", "it", "be", "we", "my", "me", "no", "vs", "via", "ال", "في", "من", "على",
    ]

    /// Words worth counting in a title, address or file path.
    public static func keywords(title: String, url: String, path: String) -> Set<String> {
        var source = title
        let host = hostOf(url)
        if !host.isEmpty { source += " " + host }
        if !path.isEmpty {
            source += " " + path.split(separator: "/").suffix(2).joined(separator: " ")
        }
        var words: Set<String> = []
        for piece in source.folded.split(whereSeparator: { !($0.isLetter || $0.isNumber) }) {
            let word = String(piece)
            guard word.count >= 2, word.count <= 32, !word.allSatisfy(\.isNumber), !stopWords.contains(word) else { continue }
            words.insert(word)
        }
        return words
    }

    public static func build(activities: [Activity], from: Double, to: Double, limit: Int = 60) -> Breakdown {
        var out = Breakdown()
        var apps: [String: Row] = [:]
        var sites: [String: Row] = [:]
        var windows: [String: Row] = [:]
        var words: [String: Row] = [:]

        func add(_ rows: inout [String: Row], key: String, label: String, detail: String,
                 _ a: Activity, _ seconds: Double, variety: String = "") {
            var row = rows[key] ?? Row(id: key, label: label, detail: detail)
            row.seconds += seconds
            row.projects.insert(a.projectID)
            row.activityIDs.append(a.id)
            if !variety.isEmpty { row.variety.insert(variety) }
            rows[key] = row
        }

        for a in activities {
            let seconds = min(a.end, to) - max(a.start, from)
            guard seconds > 0 else { continue }
            out.total += seconds
            let host = hostOf(a.url)
            let file = a.path.isEmpty ? "" : (a.path as NSString).lastPathComponent
            let name = !a.title.isEmpty ? a.title : file

            add(&apps, key: a.bundleID, label: a.app, detail: "", a, seconds, variety: name)
            if !host.isEmpty {
                add(&sites, key: host, label: host, detail: "", a, seconds, variety: a.title.isEmpty ? a.url : a.title)
            }
            // A browser tab is already counted under its website; everything else is a window or document.
            if host.isEmpty, !name.isEmpty {
                add(&windows, key: a.bundleID + "\u{1}" + name, label: name, detail: a.app, a, seconds)
            }
            for word in keywords(title: a.title, url: a.url, path: a.path) {
                add(&words, key: word, label: word, detail: "", a, seconds)
            }
        }

        func ranked(_ rows: [String: Row]) -> [Row] {
            rows.values.sorted { ($0.seconds, $1.label) > ($1.seconds, $0.label) }
        }
        out.apps = ranked(apps)
        let allSites = ranked(sites), allWindows = ranked(windows), allWords = ranked(words)
        out.websites = Array(allSites.prefix(limit))
        out.windows = Array(allWindows.prefix(limit))
        out.keywords = Array(allWords.prefix(limit))
        out.hidden = (allSites.count - out.websites.count, allWindows.count - out.windows.count,
                      allWords.count - out.keywords.count)
        return out
    }
}

// MARK: - Patterns

/// When the time happened: by hour of the day and by day of the week.
public struct DayPattern {
    public struct Bucket {
        /// Seconds per top-level project (nil = unassigned).
        public var byRoot: [Int64?: Double] = [:]
        var weighted = 0.0
        var weight = 0.0

        public var total: Double { byRoot.values.reduce(0, +) }
        /// Time-weighted productivity of the assigned time, 0...1. Nil when nothing is assigned.
        public var productivity: Double? { weight > 0 ? weighted / weight : nil }
    }

    /// 24 buckets, midnight first.
    public var hours = [Bucket](repeating: Bucket(), count: 24)
    /// 7 buckets in the calendar's numbering: index 0 is Sunday.
    public var weekdays = [Bucket](repeating: Bucket(), count: 7)

    public init() {}

    /// The hour with the most time, if anything was tracked.
    public var busiestHour: Int? {
        guard let best = hours.indices.max(by: { hours[$0].total < hours[$1].total }), hours[best].total > 0 else { return nil }
        return best
    }

    public static func build(segments: [Segment], tree: ProjectTree, calendar: Calendar = .current) -> DayPattern {
        var out = DayPattern()
        for s in segments where s.duration > 0 {
            let project = s.projectID.flatMap { tree.byID[$0] }
            let root: Int64? = project.map { tree.root(of: $0.id) }
            var cursor = s.start
            while cursor < s.end {
                let parts = calendar.dateComponents([.hour, .minute, .second, .nanosecond, .weekday],
                                                    from: Date(timeIntervalSince1970: cursor))
                let intoHour = Double((parts.minute ?? 0) * 60 + (parts.second ?? 0)) + Double(parts.nanosecond ?? 0) / 1e9
                let pieceEnd = min(s.end, cursor + max(1, 3600 - intoHour))
                let seconds = pieceEnd - cursor
                let hour = min(23, max(0, parts.hour ?? 0))
                let weekday = min(6, max(0, (parts.weekday ?? 1) - 1))
                out.hours[hour].byRoot[root, default: 0] += seconds
                out.weekdays[weekday].byRoot[root, default: 0] += seconds
                if let project {
                    out.hours[hour].weighted += project.productivity * seconds
                    out.hours[hour].weight += seconds
                    out.weekdays[weekday].weighted += project.productivity * seconds
                    out.weekdays[weekday].weight += seconds
                }
                cursor = pieceEnd
            }
        }
        return out
    }
}
