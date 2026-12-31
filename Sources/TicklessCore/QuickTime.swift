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

    /// Nothing that would make the number part of a word, a date or a longer number.
    private static let open = #"(?<![\p{L}\p{N}\p{M}.,٫،#$€£]|[\p{L}\p{N}][-–:./,])"#
    private static let shut = #"(?![\p{L}\p{N}\p{M}]|[-–:./]\p{N})"#

    private static let units = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
                                "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let tens = ["twenty": 20.0, "thirty": 30, "forty": 40, "fifty": 50]
    private static let arabicNumbers: [String: Double] = [
        "ثلاث": 3, "ثلاثة": 3, "أربع": 4, "أربعة": 4, "اربع": 4, "اربعة": 4, "خمس": 5, "خمسة": 5, "ست": 6, "ستة": 6, "سبع": 7, "سبعة": 7,
        "ثمان": 8, "ثماني": 8, "ثمانية": 8, "تسع": 9, "تسعة": 9, "عشر": 10, "عشرة": 10, "عشرين": 20, "ثلاثين": 30, "أربعين": 40,
        "اربعين": 40, "خمسين": 50,
    ]
    private static func any(_ words: some Sequence<String>) -> String {
        "(?:" + words.sorted { ($0.count, $1) > ($1.count, $0) }.joined(separator: "|") + ")"
    }
    private static let numberWord = "(?:" + any(tens.keys) + #"(?:[-\s]+"# + any(units.prefix(9)) + ")?|" + any(units) + "|"
        + any(arabicNumbers.keys) + ")"
    private static let number = #"(?:\d+(?:[.,٫،]\d{1,2})?|[.٫]\d{1,2}|"# + numberWord + ")"

    private static let morning = #"am|a\.m\.?|in\s+the\s+morning|صباحً?اً?|الصبح|الصباح|فجرً?اً?|الفجر|ص"#
    private static let night = #"at\s+night|ليلً?اً?|بالليل"#
    private static let later = #"pm|p\.m\.?|in\s+the\s+(?:afternoon|evening)|مساءً?|المساء|عصرً?اً?|العصر|ظهرً?اً?|الظهر|المغرب|م"#
    /// Three groups: hour, minute and part of the day.
    private static let clock = #"(?:الساعة\s+)?(\d{1,2}|"# + any(units.prefix(12)) + #")(?::(\d{2}))?\s*("#
        + morning + "|" + night + "|" + later + ")?"

    private static let minutes = "(?:minutes|minute|mins|min|m|دقيقة|دقائق|د)"
    private static let hours = "(?:hours|hour|hrs|hr|h|ساعات|ساعة|س)"
    /// Eight groups: hours, one hour, two hours, then what follows them (minutes, a fraction, or the 30 in "1h30"),
    /// minutes alone, and a fraction of an hour.
    private static let length = "(?:(?:(" + number + #"(?:\s+and\s+a\s+half)?)\s*-?\s*"# + hours + "|(an hour|ساعة)|(ساعتين|ساعتان))"
        + #"(?:\s*(?:,\s*|and\s+|و\s*)?("# + number + #")\s*-?\s*"# + minutes
        + #"|\s+(and\s+a\s+half|and\s+a\s+quarter|ونصف|ونص|وربع|وثلث|إلا\s+ربع|إلا\s+ثلث)|(\d{2}))?"#
        + "|(" + number + #")\s*-?\s*"# + minutes
        + #"|((?:a\s+)?half(?:\s+an)?[-\s]+hour|three\s+quarters\s+of\s+an\s+hour|(?:a\s+)?quarter\s+(?:of\s+an\s+)?hour|(?:نصف|نص|ربع|ثلث)\s+ساعة))"#

    private static let range = Pattern(open + #"(?:(from|at|من|الساعة)\s+)?"# + clock + #"\s*(?:-|–|—|to|until|till|إلى|الى|حتى)\s*"# + clock
        + shut + #"(?!\s*-?\s*(?:"# + minutes + "|" + hours + ")" + shut + ")")
    private static let oneClock = Pattern(open + #"(?:(from|at|من|الساعة)\s+)?"# + clock + shut)
    private static let aLength = Pattern(open + #"(?:for\s+|لمدة\s+)?"# + length + shut)

    private static let weekdays: [(names: String, number: Int)] = [
        ("sunday|الأحد|الاحد", 1), ("monday|الاثنين|الإثنين", 2), ("tuesday|الثلاثاء", 3), ("wednesday|الأربعاء|الاربعاء", 4),
        ("thursday|الخميس", 5), ("friday|الجمعة", 6), ("saturday|السبت", 7),
    ]
    private static let weekday = "(?:" + weekdays.map(\.names).joined(separator: "|") + ")"
    /// Groups: the word before, today, yesterday, tomorrow, then one for each weekday.
    private static let dayWord = Pattern(#"(?<![\p{L}\p{N}])(?:(on|last|يوم)\s+)?(?:(today|tonight|this\s+(?:morning|afternoon|evening)|اليوم|الليلة)"#
        + "|(yesterday|أمس|امس)|(tomorrow|غدً?اً?)|" + weekdays.map { "(\($0.names))" }.joined(separator: "|")
        + #")(?:\s+(?:الماضي|الماضية))?(?![\p{L}\p{N}\p{M}]|['’.]\p{L})"#)

    // MARK: What is left alone

    private static let month = "(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|"
        + "nov(?:ember)?|dec(?:ember)?|يناير|فبراير|مارس|أبريل|ابريل|مايو|يونيو|يوليو|أغسطس|اغسطس|سبتمبر|أكتوبر|اكتوبر|نوفمبر|ديسمبر)"
    /// Dates and days this cannot place. Reading the time alone would put the entry on the wrong day.
    private static let otherDay = Pattern(#"(?<![\p{L}\p{N}])(?:ago|last\s+night|(?:half|quarter)\s+(?:past|to)|(?:the\s+)?day\s+(?:before|after)|منذ|[أا]ول\s+(?:من\s+)?[أا]مس|بعد\s+غد"#
        + #"|(?:next|for|by|before|until)\s+"# + weekday + "|" + weekday + #"\s+(?:القادمة?|المقبلة?|الجايه?|الجاية)"#
        + #"|\d{4}-\d{1,2}-\d{1,2}|\d{1,2}[./]\d{1,2}[./]\d{2,4}|(?!24/7)\d{1,2}/\d{1,2}|\d{1,2}(?:st|nd|rd|th)?\s+(?:of\s+)?"# + month
        + "|" + month + #"\s+\d{1,2}(?:st|nd|rd|th)?)(?![\p{L}\p{N}\p{M}])"#)
    /// Words that make a length part of something longer, such as "2 to 3 hours" or "in 30 minutes".
    private static let beforeLength = Pattern(#"(?<![\p{L}\p{N}])(?:of|and|or|to|in|within|after|every|by|أرباع|ارباع|قبل|بعد|خلال|كل|و)\s*$"#)
    private static let numberBefore = Pattern("(?:" + numberWord + #"|hundred|half|quarter)[-\s]*$"#)
    private static let afterLength = Pattern(#"^\s*,?\s*(?:(?:later|earlier|from\s+now|of|إلا|الا)(?!\p{L})|(?:and\s+(?:a\s+)?|و\s*)(?:\d|half|quarter|نص|ربع|ثلث|"#
        + numberWord + #")|\d{1,2}\s*$)"#)
    /// Two numbers after or before one of these count things, not hours.
    private static let countedBefore = Pattern(#"(?<![\p{L}\p{N}])(?:pages?|pp?|chapters?|ch|phases?|sprints?|versions?|v|steps?|sections?|items?|tickets?|issues?|tasks?|weeks?|days?|lessons?|rooms?|slides?|questions?|levels?|parts?|units?|صفحات|صفحة|الصفحات|فصل|الفصل|الفصول|مرحلة|المرحلة|درس|الدرس|أسبوع|الأسبوع|الجزء)\s*$"#)
    private static let countedAfter = Pattern(#"^\s*(?:people|persons|clients|users|pages|items|tickets|tasks|times|days|weeks|أشخاص|صفحات|أيام)(?!\p{L})"#)

    // MARK: Reading

    /// The reading, and the line with the time words taken out. A line that is only partly clear reads as
    /// `none` and comes back untouched: no answer is better than a wrong one.
    func read(_ line: String) -> (reading: Reading, rest: String) {
        let text = Self.westernDigits(line)
        guard Self.otherDay.first(text) == nil else { return (.none, line) }
        let days = Self.dayWord.matches(text)
        guard let found = find(text, days: days) else { return (.none, line) }

        // "Monday" is the day next to the time or after "on". Elsewhere it belongs to the title.
        let named = days.filter { word in
            word[1] != nil || word[2] != nil || word[3] != nil || word[4] != nil
                || found.ranges.contains { Self.touch(word.range, $0, in: text) }
        }
        guard named.count < 2 else { return (.none, line) }
        // "Monday call 2-3pm" could mean either.
        if named.isEmpty, days.contains(where: { $0.range.location == 0 }) { return (.none, line) }
        let base = named.first.map(date) ?? day
        if case .length = found.reading, !named.isEmpty, !calendar.isDate(base, inSameDayAs: now) { return (.none, line) }

        let rest = NSMutableString(string: line)
        for range in (found.ranges + named.map(\.range)).sorted(by: { $0.location > $1.location }) {
            rest.replaceCharacters(in: range, with: " ")
        }
        return (resolve(found.reading, on: base), Self.tidy(rest as String))
    }

    /// Minutes after midnight, before they are tied to a day.
    private enum Found {
        case span(Int, Int)
        /// A start, and how many seconds it lasted.
        case lasting(Int, Double)
        case length(Double)
        case bad
    }

    private func find(_ text: String, days: [Pattern.Match]) -> (reading: Found, ranges: [NSRange])? {
        let ns = text as NSString
        let part = days.lazy.compactMap { $0[2].flatMap(Self.isLate) }.first
        let ranges = Self.range.matches(text).compactMap { m -> (Found, NSRange, clear: Bool)? in
            let clear = [m[1], m[3], m[4], m[6], m[7]].contains { $0 != nil }
            // "One to one" is a kind of meeting, not a time.
            if !clear, Int(m[2] ?? "") == nil || Int(m[5] ?? "") == nil { return nil }
            let marked = [m[3], m[4], m[6], m[7]].contains { $0 != nil }
            if !marked, Self.countedBefore.first(ns.substring(to: m.range.location)) != nil { return nil }
            return Self.span(m, late: part).map { ($0, m.range, clear) }
        }
        let clear = ranges.filter(\.clear)
        if clear.count > 1 { return nil }
        if let only = clear.first { return (only.0, [only.1]) }

        let lengths = Self.aLength.matches(text)
        if let m = lengths.last {
            // Of two lengths, only one that ends the line is surely the time: "buy 5m cable 1h".
            if lengths.count > 1, !Self.tidy(ns.substring(from: NSMaxRange(m.range))).isEmpty { return nil }
            let before = ns.substring(to: m.range.location), after = ns.substring(from: NSMaxRange(m.range))
            let spelled = ns.substring(with: m.range).first?.isNumber == false
            if Self.beforeLength.first(before) != nil || Self.afterLength.first(after) != nil
                || spelled && Self.numberBefore.first(before) != nil { return nil }
            let seconds = Self.seconds(m)
            guard seconds >= 60, seconds <= 86400 else { return (.bad, [m.range]) }
            let clocks = Self.oneClock.matches(text).filter {
                NSIntersectionRange($0.range, m.range).length == 0 && Self.isTime($0, before: m.range, in: ns)
            }
            guard let at = clocks.first else { return (.length(seconds), [m.range]) }
            guard clocks.count == 1, let start = Self.clock(at, 2) else { return nil }
            return (.lasting(Self.guess(start, late: part), seconds), [at.range, m.range])
        }

        // Bare numbers are a time only at an end of the line: "call 2-3", but not "phase 1-2 planning".
        guard let bare = ranges.last else { return nil }
        let blanked = NSMutableString(string: text)
        for word in days { blanked.replaceCharacters(in: word.range, with: String(repeating: " ", count: word.range.length)) }
        let before = blanked.substring(to: bare.1.location), after = blanked.substring(from: NSMaxRange(bare.1))
        guard Self.tidy(before).isEmpty || Self.tidy(after).isEmpty, Self.countedAfter.first(after) == nil else { return nil }
        return (bare.0, [bare.1])
    }

    private static func touch(_ a: NSRange, _ b: NSRange, in text: String) -> Bool {
        let from = min(NSMaxRange(a), NSMaxRange(b)), to = max(a.location, b.location)
        return to >= from && tidy((text as NSString).substring(with: NSRange(location: from, length: to - from))).isEmpty
    }

    /// True for "2pm", "9:30" and "at 2", but not for the 2 in "phase 2" or "from 2 people".
    private static func isTime(_ m: Pattern.Match, before length: NSRange, in text: NSString) -> Bool {
        if m[3] != nil || m[4] != nil || m[1] == "الساعة" { return true }
        guard m[1] != nil else { return false }
        return touch(m.range, length, in: text as String) || tidy(text.substring(from: NSMaxRange(m.range))).isEmpty
    }

    private func resolve(_ found: Found, on base: Date) -> Reading {
        switch found {
        case .bad: return .bad
        case .length(let seconds): return .length(seconds)
        case .lasting(let start, let seconds):
            guard let from = moment(start, on: base) else { return .bad }
            return .span(start: from, end: from + seconds)
        case .span(let start, let end):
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
        if word[2] != nil { return now }
        if word[3] != nil { return away(-1) }
        if word[4] != nil { return away(1) }
        let wanted = Self.weekdays.indices.first { word[$0 + 5] != nil }.map { Self.weekdays[$0].number } ?? 1
        let back = (calendar.component(.weekday, from: now) - wanted + 7) % 7
        return away(-(back == 0 && word[1]?.lowercased() == "last" ? 7 : back))
    }

    // MARK: Clock times

    private static let morningMark = Pattern("^(?:" + morning + ")$"), nightMark = Pattern("^(?:" + night + ")$")

    /// Whether "tonight" or "this morning" means the second half of the day. Nil when it does not say.
    private static func isLate(_ word: String) -> Bool? {
        switch word.lowercased().split(separator: " ").last {
        case "morning": return false
        case "tonight", "afternoon", "evening", "الليلة": return true
        default: return nil
        }
    }

    private static func number(_ text: String?) -> Double? {
        guard var text = text?.lowercased() else { return nil }
        if let half = text.range(of: #"\s+and\s+a\s+half$"#, options: .regularExpression) {
            text.removeSubrange(half)
            return number(text).map { $0 + 0.5 }
        }
        if let value = Double(text.replacingOccurrences(of: "[,٫،]", with: ".", options: .regularExpression)) { return value }
        if let value = arabicNumbers[text] { return value }
        let parts = text.split { $0 == "-" || $0.isWhitespace }.map(String.init)
        let values = parts.compactMap { part in tens[part] ?? units.firstIndex(of: part).map { Double($0 + 1) } }
        return values.isEmpty ? nil : values.reduce(0, +)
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
        let pm = m[i + 2].map { mark in
            if morningMark.first(mark) != nil { return false }
            // Four at night is before dawn, and eleven at noon is before twelve.
            if nightMark.first(mark) != nil { return (6...11).contains(hour) }
            return !(mark.contains("ظهر") && (10...11).contains(hour))
        }
        return Clock(hour: hour, minute: minute, pm: pm, exact: hour > 12 || text.hasPrefix("0"))
    }

    /// Without am or pm, 7 to 11 is morning, and 12 to 6 is afternoon.
    private static func guess(_ clock: Clock, late: Bool? = nil) -> Int {
        clock.fixed ?? clock.at(pm: late ?? !(7...11).contains(clock.hour))
    }

    private static func span(_ m: Pattern.Match, late: Bool?) -> Found? {
        guard let first = clock(m, 2), let second = clock(m, 5) else { return nil }
        var start = guess(first, late: late)
        guard var end = second.fixed else {
            // The first time after the start that the clock shows this.
            let times = [second.at(pm: false), second.at(pm: true), second.at(pm: false) + 1440]
            let next = times.first { $0 > start }
            return next.flatMap { $0 < 1440 || late == true ? .span(start, $0) : nil } ?? .bad
        }
        if first.fixed == nil, let pm = second.pm, !second.exact {
            // "2-3pm" is all afternoon, but "11-1pm" starts in the morning.
            start = first.at(pm: pm) < end ? first.at(pm: pm) : first.at(pm: !pm)
        }
        // Past midnight, but not so far that it is more likely a slip.
        let certain = second.pm != nil || first.exact && second.exact
        if end < start, certain, end + 1440 - start <= 720 { end += 1440 }
        return end > start ? .span(start, end) : .bad
    }

    private static func seconds(_ m: Pattern.Match) -> Double {
        if let minutes = number(m[7]) { return minutes * 60 }
        if let part = m[8]?.lowercased() {
            if part.contains("three") { return 2700 }
            if part.contains("quarter") || part.contains("ربع") { return 900 }
            return part.contains("ثلث") ? 1200 : 1800
        }
        let hours = m[2] != nil ? 1 : m[3] != nil ? 2 : number(m[1]) ?? 0
        var more = number(m[4] ?? m[6]) ?? 0
        if let part = m[5]?.lowercased() {
            more = part.contains("quarter") || part.contains("ربع") ? 15 : part.contains("ثلث") ? 20 : 30
            if part.hasPrefix("إلا") { more = -more }
        }
        return hours * 3600 + more * 60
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
