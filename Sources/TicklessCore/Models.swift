import Foundation

public struct Project: Identifiable, Hashable {
    public var id: Int64
    public var parentID: Int64?
    public var name: String
    /// Slot in the eight-colour project palette (0...7).
    public var colorIndex: Int
    /// 0 = very distracting, 0.5 = neutral, 1 = very productive.
    public var productivity: Double
    /// Per hour; 0 means "inherit from the parent project".
    public var hourlyRate: Double
    public var sort: Int

    public init(id: Int64, parentID: Int64?, name: String, colorIndex: Int,
                productivity: Double, hourlyRate: Double, sort: Int) {
        self.id = id
        self.parentID = parentID
        self.name = name
        self.colorIndex = colorIndex
        self.productivity = productivity
        self.hourlyRate = hourlyRate
        self.sort = sort
    }
}

/// Which part of a captured activity a rule looks at.
public enum RuleField: String, CaseIterable, Identifiable {
    case any, app, title, url, path
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .any: return "Anything"
        case .app: return "App"
        case .title: return "Window title"
        case .url: return "URL"
        case .path: return "File path"
        }
    }
}

public struct Rule: Identifiable, Hashable {
    public var id: Int64
    public var projectID: Int64
    public var field: RuleField
    public var keyword: String
    public var sort: Int

    public init(id: Int64, projectID: Int64, field: RuleField, keyword: String, sort: Int) {
        self.id = id
        self.projectID = projectID
        self.field = field
        self.keyword = keyword
        self.sort = sort
    }
}

/// A stretch of time during which one app, window title, document and URL stayed in front.
public struct Activity: Identifiable, Hashable {
    public var id: Int64
    public var start: Double
    public var end: Double
    public var bundleID: String
    public var app: String
    public var title: String
    public var url: String
    public var path: String
    public var projectID: Int64?
    /// True when the user filed it by hand; rules never overwrite it.
    public var manual: Bool

    public var duration: Double { max(0, end - start) }

    public init(id: Int64, start: Double, end: Double, bundleID: String, app: String,
                title: String, url: String, path: String, projectID: Int64?, manual: Bool) {
        self.id = id
        self.start = start
        self.end = end
        self.bundleID = bundleID
        self.app = app
        self.title = title
        self.url = url
        self.path = path
        self.projectID = projectID
        self.manual = manual
    }
}

public enum BillingStatus: String, CaseIterable, Identifiable {
    case undetermined
    case notBillable = "not_billable"
    case billable
    case billed
    case paid

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .undetermined: return "Undetermined"
        case .notBillable: return "Not billable"
        case .billable: return "Billable"
        case .billed: return "Billed"
        case .paid: return "Paid"
        }
    }
}

/// A block of time the user filed deliberately: a backfilled meeting, or tracked
/// activity turned into something billable. Entries take precedence over the
/// automatic activity they overlap.
public struct TimeEntry: Identifiable, Hashable {
    public var id: Int64
    public var start: Double
    public var end: Double
    public var projectID: Int64?
    public var title: String
    public var notes: String
    public var billing: BillingStatus

    public var duration: Double { max(0, end - start) }

    public init(id: Int64, start: Double, end: Double, projectID: Int64?, title: String,
                notes: String, billing: BillingStatus) {
        self.id = id
        self.start = start
        self.end = end
        self.projectID = projectID
        self.title = title
        self.notes = notes
        self.billing = billing
    }
}

public enum ExclusionKind: String, CaseIterable, Identifiable {
    case app, domain, keyword
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .app: return "App"
        case .domain: return "Website"
        case .keyword: return "Keyword"
        }
    }
}

public struct Exclusion: Identifiable, Hashable {
    public var id: Int64
    public var kind: ExclusionKind
    public var value: String

    public init(id: Int64, kind: ExclusionKind, value: String) {
        self.id = id
        self.kind = kind
        self.value = value
    }
}

/// What the capture layer saw at one instant.
public struct Sample: Equatable {
    public var time: Double
    public var bundleID: String
    public var app: String
    public var title: String
    public var url: String
    public var path: String

    public init(time: Double, bundleID: String, app: String, title: String = "",
                url: String = "", path: String = "") {
        self.time = time
        self.bundleID = bundleID
        self.app = app
        self.title = title
        self.url = url
        self.path = path
    }
}

// MARK: - Project hierarchy

public struct ProjectTree {
    public let projects: [Project]
    public let byID: [Int64: Project]
    private let childMap: [Int64: [Project]]
    public let roots: [Project]

    public init(_ projects: [Project]) {
        let ordered = projects.sorted { ($0.sort, $0.id) < ($1.sort, $1.id) }
        self.projects = ordered
        let ids = Dictionary(uniqueKeysWithValues: ordered.map { ($0.id, $0) })
        self.byID = ids
        var map: [Int64: [Project]] = [:]
        var top: [Project] = []
        for p in ordered {
            if let parent = p.parentID, ids[parent] != nil, parent != p.id {
                map[parent, default: []].append(p)
            } else {
                top.append(p)
            }
        }
        self.childMap = map
        self.roots = top
    }

    public func children(of id: Int64) -> [Project] { childMap[id] ?? [] }

    /// Depth-first list with nesting depth, for pickers and outlines.
    public func flattened() -> [(project: Project, depth: Int)] {
        var out: [(Project, Int)] = []
        func visit(_ p: Project, _ depth: Int) {
            guard depth < 16 else { return }
            out.append((p, depth))
            for child in children(of: p.id) { visit(child, depth + 1) }
        }
        for root in roots { visit(root, 0) }
        return out
    }

    private func ancestors(of id: Int64) -> [Project] {
        var chain: [Project] = []
        var current = byID[id]
        var guardCount = 0
        while let p = current, guardCount < 16 {
            chain.append(p)
            current = p.parentID.flatMap { byID[$0] }
            guardCount += 1
        }
        return chain
    }

    /// "Work ▸ Development"
    public func path(_ id: Int64?) -> String {
        guard let id, byID[id] != nil else { return "Unassigned" }
        return ancestors(of: id).reversed().map(\.name).joined(separator: " ▸ ")
    }

    public func name(_ id: Int64?) -> String {
        guard let id, let p = byID[id] else { return "Unassigned" }
        return p.name
    }

    /// The top-level project this one sits under (itself if top-level).
    public func root(of id: Int64) -> Int64 {
        ancestors(of: id).last?.id ?? id
    }

    public func descendants(of id: Int64) -> Set<Int64> {
        var out: Set<Int64> = []
        var stack = children(of: id)
        while let p = stack.popLast() {
            if out.insert(p.id).inserted { stack.append(contentsOf: children(of: p.id)) }
        }
        return out
    }

    /// The project's own rate, or the nearest ancestor's when it has none.
    public func effectiveRate(_ id: Int64?) -> Double {
        guard let id else { return 0 }
        return ancestors(of: id).first { $0.hourlyRate > 0 }?.hourlyRate ?? 0
    }
}
