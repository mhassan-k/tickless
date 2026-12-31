import Foundation

/// A regular expression that ignores capitals.
struct Pattern {
    private let regex: NSRegularExpression

    init(_ pattern: String) {
        regex = try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    struct Match {
        let range: NSRange
        /// The groups, the whole match first. Nil where a group took no part.
        let groups: [String?]
        subscript(_ i: Int) -> String? { groups[i] }
    }

    func matches(_ text: String) -> [Match] {
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { found in
            Match(range: found.range, groups: (0..<found.numberOfRanges).map {
                let range = found.range(at: $0)
                return range.location == NSNotFound ? nil : ns.substring(with: range)
            })
        }
    }

    func first(_ text: String) -> Match? { matches(text).first }
}

/// Finds when something happened in a typed or spoken line, in English or Arabic.
struct QuickTime {
    enum Reading: Equatable {
        case none
        case span(start: Double, end: Double)
        /// A length with no clock time: ends now for a new entry, or sets the length of an existing one.
        case length(Double)
        case bad
    }

    let calendar: Calendar
    let now: Date
    /// The day a time belongs to when the line names none.
    let day: Date

    init(calendar: Calendar, now: Date, day: Date? = nil) {
        self.calendar = calendar
        self.now = now
        self.day = day ?? now
    }

    // MARK: Patterns

    private static let words = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
    private static let word = "(?:" + words.joined(separator: "|") + ")"
    /// Nothing that would make the number part of a word, a date or a longer number.
    private static let open = #"(?<![\p{L}\p{N}]|\p{N}[-–:./])"#
    private static let shut = #"(?![\p{L}\p{N}]|[-–:./]\p{N})"#
    private static let am = "am|a\\.m\\.?|صباحًا|صباحا|ص", pm = "pm|p\\.m\\.?|مساءً|مساء|م"
    /// Three groups: hour, minute and marker.
    private static let clock = #"(?:الساعة\s+)?(\d{1,2}|"# + word + #")(?::(\d{2}))?\s*("# + am + "|" + pm + ")?"
    private static let minutes = "(?:minutes|minute|mins|min|m|دقيقة|دقائق|د)"
    private static let hours = "(?:hours|hour|hrs|hr|h|ساعات|ساعة|س)"
    /// Five groups: hours, minutes after hours (written two ways), minutes alone, and set phrases.
    private static let length = #"(?:(\d+(?:\.\d+)?|"# + word + #")\s*"# + hours
        + #"(?:\s*(?:and\s+|و\s*)?(\d{1,2})\s*"# + minutes + #"|(\d{2}))?"#
        + #"|(\d+|"# + word + #")\s*-?\s*"# + minutes
        + "|(half an hour|half hour|نصف ساعة|ربع ساعة|ساعة ونصف|ساعتين|ساعتان|an hour and a half|an hour|ساعة))"

    private static let range = Pattern(open + #"(?:(from|at|من)\s+)?"# + clock + #"\s*(?:-|–|—|to|until|till|إلى|الى|حتى)\s*"# + clock + shut)
    private static let clockThenLength = Pattern(open + #"(?:at\s+|from\s+|من\s+)?"# + clock + #"\s+(?:for|لمدة)\s+"# + length + shut)
    private static let lengthThenClock = Pattern(open + #"(?:for\s+|لمدة\s+)?"# + length + #"\s+(?:at|from|من)\s+"# + clock + shut)
    private static let lengthAlone = Pattern(open + #"(?:for\s+|لمدة\s+)?"# + length + shut)

    private static let weekdays: [(names: String, number: Int)] = [
        ("sunday|الأحد|الاحد", 1), ("monday|الاثنين|الإثنين", 2), ("tuesday|الثلاثاء", 3), ("wednesday|الأربعاء|الاربعاء", 4),
        ("thursday|الخميس", 5), ("friday|الجمعة", 6), ("saturday|السبت", 7),
    ]
    private static let dayWord = Pattern(#"(?<![\p{L}\p{N}])(?:(?:on|last|يوم)\s+)?(?:(today|اليوم)|(yesterday|أمس|امس)|(tomorrow|غدًا|غدا)|"#
        + weekdays.map { "(\($0.names))" }.joined(separator: "|") + #")(?![\p{L}\p{N}])"#)

    // MARK: Reading

    /// The reading, and the line with the time words taken out. The line is untouched when there is none.
    func read(_ line: String) -> (reading: Reading, rest: String) {
        let text = Self.westernDigits(line)
        let named = Self.dayWord.matches(text).last
        let base = named.map(date) ?? day
        guard let found = find(text) else { return (.none, line) }
        if case .length = found.reading, let named, !calendar.isDate(date(named), inSameDayAs: now) { return (.none, line) }

        let rest = NSMutableString(string: line)
        let cut = [found.range] + (named.map { [$0.range] } ?? [])
        for range in cut.sorted(by: { $0.location > $1.location }) { rest.replaceCharacters(in: range, with: " ") }
        return (resolve(found.reading, on: base), Self.tidy(rest as String))
    }

    /// Minutes after midnight, before they are tied to a day.
    private enum Found {
        case minutes(Int, Int)
        case length(Double)
        case bad
    }

    private func find(_ text: String) -> (reading: Found, range: NSRange)? {
        if let m = Self.clockThenLength.matches(text).last, let start = Self.start(m, 1) {
            return (Self.ending(start, after: Self.seconds(m, 4)), m.range)
        }
        if let m = Self.lengthThenClock.matches(text).last, let start = Self.start(m, 6) {
            return (Self.ending(start, after: Self.seconds(m, 1)), m.range)
        }
        let ranges = Self.range.matches(text).compactMap { m -> (Found, NSRange, clear: Bool)? in
            let clear = [m[1], m[3], m[4], m[6], m[7]].contains { $0 != nil }
            // "One to one" is a kind of meeting, not a time.
            if !clear, Int(m[2] ?? "") == nil || Int(m[5] ?? "") == nil { return nil }
            return Self.span(m).map { ($0, m.range, clear) }
        }
        if let clear = ranges.last(where: { $0.clear }) { return (clear.0, clear.1) }
        if let m = Self.lengthAlone.matches(text).last {
            let seconds = Self.seconds(m, 1)
            return (seconds > 0 && seconds <= 86400 ? .length(seconds) : .bad, m.range)
        }
        return ranges.last.map { ($0.0, $0.1) }
    }

    private func resolve(_ found: Found, on base: Date) -> Reading {
        switch found {
        case .bad: return .bad
        case .length(let seconds): return .length(seconds)
        case .minutes(let start, let end):
            guard let from = moment(start, on: base), let to = moment(end, on: base), to > from else { return .bad }
            return .span(start: from, end: to)
        }
    }

    /// A clock time on a day. Set by hour and minute, so a clock change that day does not move it.
    private func moment(_ minutes: Int, on base: Date) -> Double? {
        let midnight = calendar.startOfDay(for: base)
        guard let day = calendar.date(byAdding: .day, value: minutes / 1440, to: midnight) else { return nil }
        return calendar.date(bySettingHour: minutes % 1440 / 60, minute: minutes % 60, second: 0, of: day)?.timeIntervalSince1970
    }

    private func date(_ word: Pattern.Match) -> Date {
        func away(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: now) ?? now }
        if word[1] != nil { return now }
        if word[2] != nil { return away(-1) }
        if word[3] != nil { return away(1) }
        let wanted = Self.weekdays.indices.first { word[$0 + 4] != nil }.map { Self.weekdays[$0].number } ?? 1
        return away(-((calendar.component(.weekday, from: now) - wanted + 7) % 7))
    }

    // MARK: Clock times

    private static let pmMark = Pattern("^(?:" + pm + ")$")

    private static func number(_ text: String?) -> Double? {
        guard let text else { return nil }
        return Double(text) ?? words.firstIndex(of: text.lowercased()).map { Double($0 + 1) }
    }

    private struct Clock {
        let hour: Int
        let minute: Int
        /// True for pm, false for am, nil when not said.
        let pm: Bool?
        /// Written so that it can only be a 24-hour time.
        let exact: Bool

        func at(pm: Bool) -> Int { (hour % 12 + (pm ? 12 : 0)) * 60 + minute }
        var fixed: Int? { exact ? hour * 60 + minute : pm.map(at) }
    }

    private static func clock(_ m: Pattern.Match, _ i: Int) -> Clock? {
        guard let text = m[i], let hour = number(text).map({ Int($0) }), hour < 24,
              let minute = Int(m[i + 1] ?? "0"), minute < 60 else { return nil }
        return Clock(hour: hour, minute: minute, pm: m[i + 2].map { pmMark.first($0) != nil },
                     exact: hour > 12 || text.hasPrefix("0"))
    }

    /// Without am or pm, 7 to 11 is morning, and 12 to 6 is afternoon.
    private static func guess(_ clock: Clock) -> Int { clock.fixed ?? clock.at(pm: !(7...11).contains(clock.hour)) }

    private static func start(_ m: Pattern.Match, _ i: Int) -> Int? { clock(m, i).map(guess) }

    private static func ending(_ start: Int, after seconds: Double) -> Found {
        seconds >= 60 && seconds <= 86400 ? .minutes(start, start + Int(seconds / 60)) : .bad
    }

    private static func span(_ m: Pattern.Match) -> Found? {
        guard let first = clock(m, 2), let second = clock(m, 5) else { return nil }
        var start = guess(first)
        guard var end = second.fixed else {
            // The first time after the start that the clock shows this.
            let later = [second.at(pm: false), second.at(pm: true)].first { $0 > start }
            return later.map { .minutes(start, $0) } ?? .bad
        }
        if first.fixed == nil, let pm = second.pm, !second.exact {
            // "2-3pm" is all afternoon, but "11-1pm" starts in the morning.
            start = first.at(pm: pm) < end ? first.at(pm: pm) : first.at(pm: !pm)
        }
        // Past midnight, but not so far that it is more likely a slip.
        if end < start, second.pm != nil, end + 1440 - start <= 720 { end += 1440 }
        return end > start ? .minutes(start, end) : .bad
    }

    private static func seconds(_ m: Pattern.Match, _ i: Int) -> Double {
        if let hours = number(m[i]) { return hours * 3600 + (number(m[i + 1] ?? m[i + 2]) ?? 0) * 60 }
        if let minutes = number(m[i + 3]) { return minutes * 60 }
        switch m[i + 4]?.lowercased() {
        case "half an hour", "half hour", "نصف ساعة": return 1800
        case "ربع ساعة": return 900
        case "ساعة ونصف", "an hour and a half": return 5400
        case "ساعتين", "ساعتان": return 7200
        default: return 3600
        }
    }

    // MARK: Text

    /// Arabic digits as 0 to 9. The length stays the same, so ranges fit both.
    static func westernDigits(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            switch scalar.value {
            case 0x0660...0x0669: return Unicode.Scalar(scalar.value - 0x0660 + 48)!
            case 0x06F0...0x06F9: return Unicode.Scalar(scalar.value - 0x06F0 + 48)!
            default: return scalar
            }
        }))
    }

    /// One space between words, and no punctuation left hanging at the ends.
    static func tidy(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,،;:-–."))
    }
}
