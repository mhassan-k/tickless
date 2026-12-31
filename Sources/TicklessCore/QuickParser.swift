import Foundation

/// Something a quick line asks for.
public enum QuickCommand: Equatable {
    /// A new entry. Its id is 0 until it is saved.
    case add(TimeEntry)
    case change(from: TimeEntry, to: TimeEntry)
    case delete(TimeEntry)
    case startFocus
    case setPaused(Bool)

    /// The same command with its entry under this project.
    public func filed(under projectID: Int64) -> QuickCommand {
        switch self {
        case .add(var entry):
            entry.projectID = projectID
            return .add(entry)
        case .change(let old, var new):
            new.projectID = projectID
            return .change(from: old, to: new)
        case .delete, .startFocus, .setPaused: return self
        }
    }
}

/// What a quick line means so far.
public enum QuickReading: Equatable {
    case empty
    case ready(QuickCommand)
    /// Everything but the project is clear. The choices are the projects that match.
    case whichProject(QuickCommand, choices: [Int64])
    case noProject(String)
    case noLastEntry
    case badTime
    case unknown
}

/// Turns one typed or spoken line into a command, by rules, on this Mac.
public struct QuickParser {
    private let lastEntry: TimeEntry?
    private let calendar: Calendar
    private let now: Date
    /// Every way to write a project, longest first.
    private let names: [(text: String, id: Int64)]

    public init(tree: ProjectTree, lastEntry: TimeEntry?, calendar: Calendar = .current, now: Date = Date()) {
        self.lastEntry = lastEntry
        self.calendar = calendar
        self.now = now
        names = tree.projects.flatMap { project -> [(text: String, id: Int64)] in
            let path = tree.path(project.id)
            let paths = path == project.name ? [] : [" ▸ ", " > ", " / ", "/", " "].map {
                path.replacingOccurrences(of: " ▸ ", with: $0)
            }
            return ([project.name] + paths).map { ($0.trimmingCharacters(in: .whitespaces), project.id) }
        }
        .filter { !$0.text.isEmpty }
        .sorted { ($0.text.count, $1.id) > ($1.text.count, $0.id) }
    }

    public func read(_ line: String) -> QuickReading {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty { return .empty }
        if line.hasSuffix("?") || line.hasSuffix("؟") { return .unknown }
        // Dictation ends a sentence with a full stop.
        let text = line.hasSuffix(".") && !line.lowercased().hasSuffix(".m.") ? String(line.dropLast()) : line
        return Self.command(text) ?? edit(text) ?? newEntry(text)
    }

    // MARK: Commands

    private static let commands: [(words: String, command: QuickCommand)] = [
        ("start focus", .startFocus), ("ابدأ التركيز", .startFocus),
        ("pause tracking", .setPaused(true)), ("أوقف التتبع", .setPaused(true)),
        ("resume tracking", .setPaused(false)), ("استأنف التتبع", .setPaused(false)),
    ]

    private static func command(_ text: String) -> QuickReading? {
        let said = text.folded
        for (words, command) in commands {
            if said == words.folded { return .ready(command) }
            // More was said than Tickless can do, so do not turn it into an entry.
            if said.hasPrefix(words.folded + " ") { return .unknown }
        }
        return nil
    }

    // MARK: Changing the last entry

    private static let it = #"(?:it|(?:the\s+|my\s+)?last\s+entry)"#
    private static let last = #"\s+(?:آخر\s+إدخال|اخر\s+ادخال|الإدخال\s+الأخير)"#
    private static let make = Pattern(#"^(?:(?:make|set|change)\s+"# + it + #"\s+(?:to\s+)?|(?:اجعله|اجعلها|اجعل"# + last + #")\s+)(.+)$"#)
    private static let move = Pattern(#"^(?:(?:move|file)\s+"# + it + #"\s+(?:to|under)\s+|(?:انقله|انقلها|انقل"# + last + #")\s+(?:إلى|الى)\s+)(.+)$"#)
    private static let rename = Pattern(#"^(?:rename\s+"# + it + #"\s+(?:to\s+)?|(?:سمّ?ه|سمّ?ها|سمّ?"# + last + #")\s+)(.+)$"#)
    private static let mark = Pattern(#"^(?:mark\s+"# + it + #"\s+(?:as\s+)?|(?:علّ?مه|علّ?مها|علّ?م"# + last + #")\s+)(.+)$"#)
    private static let delete = Pattern(#"^(?:(?:delete|remove)\s+"# + it + #"|احذفه|احذفها|احذف"# + last + ")$")

    /// Any other line that starts by changing "it". It must not turn into a new entry.
    private static let otherEdit = Pattern(#"^(?:(?:move|file|make|set|change|edit|rename|mark|delete|remove|extend|shorten|lengthen|push|shift|cut|end|add\s+\S+\s+to)\s+(?:it|(?:(?:the|my)\s+)?(?:last\s+)?(?:entry|one))|(?:انقل|اجعل|سم|علم|احذف|مدد|قصر|اخر|قدم|غير)(?:ها?|\s+(?:اخر\s+)?ادخال))(?!\p{L})"#)

    private func edit(_ text: String) -> QuickReading? {
        func change(_ edit: (inout TimeEntry) -> Void) -> QuickReading {
            guard let old = lastEntry else { return .noLastEntry }
            var new = old
            edit(&new)
            return .ready(.change(from: old, to: new))
        }
        if Self.delete.first(text) != nil { return lastEntry.map { .ready(.delete($0)) } ?? .noLastEntry }
        if let title = Self.rename.first(text)?[1] { return change { $0.title = title } }
        if let value = Self.mark.first(text)?[1] {
            return Self.billing(value).map { status in change { $0.billing = status } } ?? .unknown
        }
        if let value = Self.make.first(text)?[1] {
            if let status = Self.billing(value) { return change { $0.billing = status } }
            return retime(value) ?? .unknown
        }
        if let value = Self.move.first(text)?[1] {
            if let reading = retime(value) { return reading }
            guard let old = lastEntry else { return .noLastEntry }
            let command = QuickCommand.change(from: old, to: old)
            // The whole of it has to be a project. "Acme Internal" is not Acme.
            let ids = Self.unique(names.filter { $0.text.folded == value.folded }.map(\.id))
            switch ids.count {
            case 0: return .noProject(value)
            case 1: return .ready(command.filed(under: ids[0]))
            default: return .whichProject(command, choices: ids)
            }
        }
        return Self.otherEdit.first(text.folded) != nil ? .unknown : nil
    }

    /// New times for the last entry, when `value` is a time and nothing else.
    private func retime(_ value: String) -> QuickReading? {
        let started = lastEntry.map { Date(timeIntervalSince1970: $0.start) }
        let (reading, rest) = QuickTime(calendar: calendar, now: now, day: started).read(value)
        guard rest.isEmpty else { return nil }
        guard var new = lastEntry, let old = lastEntry else { return reading == .none ? nil : .noLastEntry }
        switch reading {
        case .none: return nil
        case .bad: return .badTime
        case .length(let seconds): new.end = new.start + seconds
        case .span(let start, let end): (new.start, new.end) = (start, end)
        }
        return .ready(.change(from: old, to: new))
    }

    // MARK: A new entry

    private func newEntry(_ text: String) -> QuickReading {
        let (said, unsaid) = Self.takingBilling(from: text)
        let (reading, rest) = QuickTime(calendar: calendar, now: now).read(unsaid)
        let start: Double, end: Double
        switch reading {
        case .none: return .unknown
        case .bad: return .badTime
        case .span(let from, let to): (start, end) = (from, to)
        case .length(let seconds): (start, end) = (now.timeIntervalSince1970 - seconds, now.timeIntervalSince1970)
        }
        // Without the time, "invoice paid 2-3pm" ends in "paid" too.
        let (later, unbilled) = said == nil ? Self.takingBilling(from: rest) : (nil, rest)
        let billing = said ?? later
        var title = unbilled
        let match = project(in: title)
        if let match, let cut = match.cut {
            title = QuickTime.tidy((title as NSString).replacingCharacters(in: cut, with: " "))
        }
        if let match, title.isEmpty || title.folded == match.name.folded { title = match.name }
        let entry = TimeEntry(id: 0, start: start, end: end, projectID: match?.ids.count == 1 ? match?.ids[0] : nil,
                              title: title, notes: "", billing: billing ?? .undetermined)
        if let match, match.ids.count > 1 { return .whichProject(.add(entry), choices: match.ids) }
        return .ready(.add(entry))
    }

    // MARK: Billing

    /// "Not billable" comes first, because it contains "billable".
    private static let billingWords: [(pattern: Pattern, whole: Pattern, status: BillingStatus)] = {
        func words(_ status: BillingStatus, _ english: String, anywhere: Bool) -> (Pattern, Pattern, BillingStatus) {
            let either = "(?:\(english)|\(L10n.text(status.label, in: .arabic)))"
            let end = anywhere ? #"(?![\p{L}\p{N}])"# : "$"
            return (Pattern(#"(?<![\p{L}\p{N}])"# + either + end), Pattern("^" + either + "$"), status)
        }
        return [
            words(.notBillable, #"(?:not|non|isn['’]?t|never)[-\s]*billable|unbillable"#, anywhere: true),
            words(.billable, "billable", anywhere: true),
            // "Paid ads" is a title, so these count only as the last word.
            words(.billed, "billed", anywhere: false),
            words(.paid, "paid", anywhere: false),
        ]
    }()

    private static func billing(_ text: String) -> BillingStatus? {
        billingWords.first { $0.whole.first(text) != nil }?.status
    }

    /// "Not paid" and "until paid" do not mean paid.
    private static let negation = Pattern(#"(?:(?<![\p{L}\p{N}])(?:not|non|never|no|un|until|till|unless|if|when|yet|to\s+be|get|غير|لم|لن|ليس|ليست|حتى|ما)|n['’]t)(?:[-\s]+(?:yet|been|fully|be|get|يتم|بعد))*[-\s]*$"#)

    private static func takingBilling(from text: String) -> (BillingStatus?, String) {
        for (pattern, _, status) in billingWords {
            if let found = pattern.first(text) {
                if negation.first((text as NSString).substring(to: found.range.location)) != nil { return (nil, text) }
                return (status, QuickTime.tidy((text as NSString).replacingCharacters(in: found.range, with: " ")))
            }
        }
        return (nil, text)
    }

    // MARK: Projects

    private struct ProjectMatch {
        let name: String
        let ids: [Int64]
        /// The part to take out of the title: "for Acme", but not the Acme in "Acme call".
        let cut: NSRange?
    }

    private static let connector = Pattern(#"(?:^|\s)(?:for|on|under|to|لـ|على|ضمن)\s*$"#)

    /// The project named in the text. One after "for" or "under" wins, then the longest name.
    private func project(in text: String) -> ProjectMatch? {
        let ns = text as NSString
        var best: ProjectMatch?
        for (name, _) in names {
            if best?.cut != nil { break }
            guard let range = Self.whole(name, in: ns) else { continue }
            let before = Self.connector.first(ns.substring(to: range.location))
            if best != nil && before == nil { continue }
            let ids = Self.unique(names.filter { $0.text.folded == name.folded }.map(\.id))
            let cut = before.map { NSRange(location: $0.range.location, length: NSMaxRange(range) - $0.range.location) }
            best = ProjectMatch(name: name, ids: ids, cut: cut)
        }
        return best
    }

    private static func unique(_ ids: [Int64]) -> [Int64] { ids.reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }

    /// Where the name stands as whole words, ignoring capitals and accents.
    private static func whole(_ name: String, in text: NSString) -> NSRange? {
        func joins(_ index: Int) -> Bool {
            guard index >= 0, index < text.length else { return false }
            let character = text.substring(with: text.rangeOfComposedCharacterSequence(at: index))
            return character.first.map { $0.isLetter || $0.isNumber } ?? false
        }
        var from = 0
        while from < text.length {
            let found = text.range(of: name, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                   range: NSRange(location: from, length: text.length - from))
            guard found.location != NSNotFound else { return nil }
            if !joins(found.location - 1) && !joins(NSMaxRange(found)) { return found }
            from = found.location + max(1, found.length)
        }
        return nil
    }
}
