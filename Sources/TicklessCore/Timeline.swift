import Foundation

/// A slice of time attributed to one project, from either automatic activity or a time entry.
public struct Segment: Identifiable {
    public var start: Double
    public var end: Double
    public var projectID: Int64?
    public var activity: Activity?
    public var entry: TimeEntry?

    public var duration: Double { max(0, end - start) }
    public var isEntry: Bool { entry != nil }
    public var id: String { "\(isEntry ? "e" : "a")\(entry?.id ?? activity?.id ?? 0)-\(start)" }
}

/// A run of related activity, offered to the user as a ready-made time entry.
public struct Block: Identifiable {
    public var start: Double
    public var end: Double
    /// Seconds actually tracked inside the block (gaps excluded).
    public var active: Double
    public var projectID: Int64?
    public var segments: [Segment]

    public var id: Double { start }
    public var activityIDs: [Int64] { Array(Set(segments.compactMap { $0.activity?.id })) }

    /// Apps in the block, most used first.
    public var topApps: [(name: String, seconds: Double)] {
        var totals: [String: Double] = [:]
        for s in segments { if let a = s.activity { totals[a.app, default: 0] += s.duration } }
        return totals.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { ($0.key, $0.value) }
    }

    /// Window titles in the block, most used first.
    public var topTitles: [(title: String, seconds: Double)] {
        var totals: [String: Double] = [:]
        for s in segments {
            if let a = s.activity, !a.title.isEmpty { totals[a.title, default: 0] += s.duration }
        }
        return totals.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { ($0.key, $0.value) }
    }
}

public enum Timeline {
    /// Merges automatic activity and time entries inside [from, to) into non-double-counted
    /// segments. Where an entry overlaps activity, the entry wins and the activity is cut away.
    public static func segments(activities: [Activity], entries: [TimeEntry], from: Double, to: Double) -> [Segment] {
        // Entry intervals, clipped and merged into a disjoint cover.
        var cover: [(start: Double, end: Double)] = []
        for e in entries.sorted(by: { $0.start < $1.start }) {
            let s = max(e.start, from), t = min(e.end, to)
            guard t > s else { continue }
            if let last = cover.last, s <= last.end {
                cover[cover.count - 1].end = max(last.end, t)
            } else {
                cover.append((s, t))
            }
        }

        var out: [Segment] = []
        var j = 0
        for a in activities.sorted(by: { $0.start < $1.start }) {
            let s = max(a.start, from), t = min(a.end, to)
            guard t > s else { continue }
            while j < cover.count && cover[j].end <= s { j += 1 }
            var cursor = s
            var k = j
            while k < cover.count && cover[k].start < t {
                if cover[k].start > cursor {
                    out.append(Segment(start: cursor, end: cover[k].start, projectID: a.projectID, activity: a))
                }
                cursor = max(cursor, cover[k].end)
                k += 1
            }
            if cursor < t {
                out.append(Segment(start: cursor, end: t, projectID: a.projectID, activity: a))
            }
        }
        for e in entries {
            let s = max(e.start, from), t = min(e.end, to)
            guard t > s else { continue }
            out.append(Segment(start: s, end: t, projectID: e.projectID, entry: e))
        }
        return out.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    /// Groups activity segments into blocks: a break longer than `maxGap` or a sustained
    /// switch to another project starts a new block; detours shorter than `minRun` are absorbed.
    public static func blocks(from segments: [Segment], maxGap: Double = 300, minRun: Double = 120) -> [Block] {
        let activity = segments.filter { !$0.isEntry }.sorted { $0.start < $1.start }

        // 1. Runs of one project with no long break.
        var runs: [Block] = []
        for s in activity {
            if var last = runs.last, last.projectID == s.projectID, s.start - last.end <= maxGap {
                last.end = max(last.end, s.end)
                last.active += s.duration
                last.segments.append(s)
                runs[runs.count - 1] = last
            } else {
                runs.append(Block(start: s.start, end: s.end, active: s.duration, projectID: s.projectID, segments: [s]))
            }
        }

        // 2. Fold short detours into the block before them, then re-join what that reunites.
        var blocks: [Block] = []
        for run in runs {
            if var last = blocks.last, run.start - last.end <= maxGap,
               run.projectID == last.projectID || run.end - run.start < minRun {
                last.end = max(last.end, run.end)
                last.active += run.active
                last.segments.append(contentsOf: run.segments)
                blocks[blocks.count - 1] = last
            } else {
                blocks.append(run)
            }
        }
        return blocks
    }
}

// MARK: - Reports

public struct Report {
    public struct Day: Identifiable {
        public var day: Double
        /// Seconds per top-level project (nil = unassigned).
        public var byRoot: [Int64?: Double]
        public var id: Double { day }
        public var total: Double { byRoot.values.reduce(0, +) }
    }

    public var total: Double = 0
    /// Seconds filed directly under each project (nil = unassigned).
    public var byProject: [Int64?: Double] = [:]
    public var days: [Day] = []
    public var byApp: [(app: String, seconds: Double)] = []
    /// Time-weighted productivity of assigned time, 0...1. Nil when nothing is assigned.
    public var productivity: Double?
    public var entrySeconds: Double = 0

    public init() {}

    /// Seconds that belong to no project.
    public var unassigned: Double { byProject[Int64?.none] ?? 0 }
    public var assigned: Double { total - unassigned }

    /// Seconds per project including all of its sub-projects.
    public func rolledUp(_ tree: ProjectTree) -> [Int64: Double] {
        var out: [Int64: Double] = [:]
        for (id, seconds) in byProject {
            guard var current = id else { continue }
            var hops = 0
            while hops < 16 {
                out[current, default: 0] += seconds
                guard let parent = tree.byID[current]?.parentID, tree.byID[parent] != nil else { break }
                current = parent
                hops += 1
            }
        }
        return out
    }

    public static func build(segments: [Segment], tree: ProjectTree, from: Double, to: Double,
                             calendar: Calendar = .current) -> Report {
        var report = Report()
        var apps: [String: Double] = [:]
        var days: [Double: [Int64?: Double]] = [:]
        var weighted = 0.0
        var weight = 0.0

        // Every day in range appears, even with nothing tracked.
        var cursor = calendar.startOfDay(for: Date(timeIntervalSince1970: from))
        let endDate = Date(timeIntervalSince1970: to)
        while cursor < endDate {
            days[cursor.timeIntervalSince1970] = [:]
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }

        for s in segments {
            let d = s.duration
            guard d > 0 else { continue }
            let project = s.projectID.flatMap { tree.byID[$0] }
            report.total += d
            report.byProject[project?.id, default: 0] += d
            if s.isEntry { report.entrySeconds += d }
            if let a = s.activity { apps[a.app, default: 0] += d }
            if let project {
                weighted += project.productivity * d
                weight += d
            }
            // A segment may cross midnight (manual entries can): split it per day.
            let root: Int64? = project.map { tree.root(of: $0.id) }
            var pieceStart = s.start
            while pieceStart < s.end {
                let dayStart = calendar.startOfDay(for: Date(timeIntervalSince1970: pieceStart))
                let nextDay = (calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400))
                    .timeIntervalSince1970
                let pieceEnd = min(s.end, nextDay)
                days[dayStart.timeIntervalSince1970, default: [:]][root, default: 0] += pieceEnd - pieceStart
                pieceStart = pieceEnd
            }
        }

        report.days = days.keys.sorted().map { Day(day: $0, byRoot: days[$0] ?? [:]) }
        report.byApp = apps.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { ($0.key, $0.value) }
        report.productivity = weight > 0 ? weighted / weight : nil
        return report
    }
}

// MARK: - Billing

public enum Billing {
    /// Rounds a duration up to the next multiple of `incrementMinutes` (0 = no rounding).
    public static func rounded(_ seconds: Double, incrementMinutes: Int) -> Double {
        guard incrementMinutes > 0, seconds > 0 else { return max(0, seconds) }
        let step = Double(incrementMinutes) * 60
        return ((seconds - 0.001) / step).rounded(.up) * step
    }

    public static func amount(seconds: Double, hourlyRate: Double) -> Double {
        (seconds / 3600 * hourlyRate * 100).rounded() / 100
    }

    /// What an entry is worth after rounding. Entries marked not billable are worth nothing.
    public static func amount(for entry: TimeEntry, tree: ProjectTree, roundingMinutes: Int) -> Double {
        guard entry.billing != .notBillable else { return 0 }
        return amount(seconds: rounded(entry.duration, incrementMinutes: roundingMinutes),
                      hourlyRate: tree.effectiveRate(entry.projectID))
    }
}
