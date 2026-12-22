import Foundation
import TicklessCore

/// How a tool is announced to the assistant.
struct ToolDefinition {
    let name: String
    let title: String
    let description: String
    let properties: [String: Any]
    var required: [String] = []
    var writes = false

    var json: [String: Any] {
        [
            "name": name,
            "title": title,
            "description": description,
            "inputSchema": ["type": "object", "properties": properties, "required": required] as [String: Any],
            "annotations": ["readOnlyHint": !writes, "destructiveHint": false, "openWorldHint": false],
        ]
    }
}

private func text(_ description: String) -> [String: Any] { ["type": "string", "description": description] }

private let fromProperty = text("Start of the period: today, yesterday, a date such as 2026-12-20, or an ISO 8601 time. Defaults to today.")
private let toProperty = text("End of the period, in the same forms. A date includes the whole of that day. Defaults to the end of today.")
private let billingValues = BillingStatus.allCases.map(\.rawValue)

extension MCPServer {
    static let tools: [ToolDefinition] = [
        ToolDefinition(
            name: "get_summary", title: "Time summary",
            description: "Total tracked time in a period, grouped by project, app or day. Start here for questions such as \"where did my week go?\".",
            properties: [
                "from": fromProperty, "to": toProperty,
                "group_by": ["type": "string", "enum": ["project", "app", "day"], "description": "How to group the time. Defaults to project."],
            ]),
        ToolDefinition(
            name: "list_activities", title: "List activities",
            description: "The apps, windows, documents and browser tabs that were in front during a period, in time order.",
            properties: [
                "from": fromProperty, "to": toProperty,
                "project": text("Only activity filed under this project or its sub-projects. Use \"unassigned\" for unfiled activity."),
                "limit": ["type": "integer", "minimum": 1, "maximum": 1000, "description": "Most rows to return. Defaults to 200."],
            ]),
        ToolDefinition(
            name: "search_activities", title: "Search activities",
            description: "Finds activity whose app, window title, address or file path contains some text, newest first. Covers the last 30 days unless told otherwise.",
            properties: [
                "query": text("The text to look for. Case and accents are ignored."),
                "from": fromProperty, "to": toProperty,
                "limit": ["type": "integer", "minimum": 1, "maximum": 500, "description": "Most rows to return. Defaults to 50."],
            ],
            required: ["query"]),
        ToolDefinition(
            name: "what_was_i_doing", title: "What was I doing",
            description: "The time entry or activity at one moment, or the nearest one within five minutes.",
            properties: ["at": text("The moment to look at: now, or an ISO 8601 time such as 2026-12-20T14:30. Defaults to now.")]),
        ToolDefinition(
            name: "list_projects", title: "List projects",
            description: "Every project with its full path, hourly rate and productivity rating.",
            properties: [:]),
        ToolDefinition(
            name: "list_time_entries", title: "List time entries",
            description: "Time entries in a period, with hours, rate, amount and billing status. Entries are the blocks the user filed on purpose, such as meetings and billable work.",
            properties: [
                "from": fromProperty, "to": toProperty,
                "billing": ["type": "string", "enum": billingValues, "description": "Only entries with this billing status."],
            ]),
        ToolDefinition(
            name: "create_time_entry", title: "Create a time entry",
            description: "Adds a time entry, for example a meeting that happened away from the computer.",
            properties: [
                "start": text("When it started, as an ISO 8601 time."),
                "end": text("When it ended, as an ISO 8601 time."),
                "title": text("A short name for the entry."),
                "project": text("The project to file it under, by name or path."),
                "notes": text("Optional notes."),
                "billing": ["type": "string", "enum": billingValues, "description": "Billing status. Defaults to undetermined."],
            ],
            required: ["start", "end", "title"], writes: true),
        ToolDefinition(
            name: "assign_project", title: "File activity under a project",
            description: "Files activities under a project by hand. Rules will no longer move them.",
            properties: [
                "activity_ids": ["type": "array", "items": ["type": "integer"], "description": "Ids from list_activities or search_activities."],
                "project": ["type": ["string", "null"], "description": "The project, by name or path. Use null to mark the activity as unassigned."],
            ],
            required: ["activity_ids", "project"], writes: true),
    ]

    // MARK: - Dispatch

    /// `hide` overrides the MCP switch for titles, addresses and paths, for callers with their own switch.
    func run(_ name: String, _ arguments: [String: Any], store: DataStore, hide: Bool? = nil) throws -> [String: Any] {
        let hide = hide ?? (store.setting(MCPSettings.hideDetails) == "1")
        let tree = ProjectTree(store.projects())
        switch name {
        case "get_summary": return try getSummary(arguments, store, tree)
        case "list_activities": return try listActivities(arguments, store, tree, hide: hide)
        case "search_activities": return try searchActivities(arguments, store, tree, hide: hide)
        case "what_was_i_doing": return try whatWasIDoing(arguments, store, tree, hide: hide)
        case "list_projects": return listProjects(tree)
        case "list_time_entries": return try listTimeEntries(arguments, store, tree)
        case "create_time_entry": return try createTimeEntry(arguments, store, tree)
        case "assign_project": return try assignProject(arguments, store, tree)
        default: throw ToolError("Unknown tool: \(name)")
        }
    }

    // MARK: - Shared pieces

    private func seconds(_ value: Double) -> Int { Int(value.rounded()) }

    private func activityRow(_ a: Activity, _ tree: ProjectTree, hide: Bool) -> [String: Any] {
        [
            "id": a.id,
            "start": moments.iso(a.start),
            "end": moments.iso(a.end),
            "seconds": seconds(a.duration),
            "duration": Format.duration(a.duration),
            "app": a.app,
            "title": hide ? "" : a.title,
            "url": hide ? "" : a.url,
            "path": hide ? "" : a.path,
            "project": tree.path(a.projectID),
        ]
    }

    private func entryRow(_ e: TimeEntry, _ tree: ProjectTree) -> [String: Any] {
        let rate = tree.effectiveRate(e.projectID)
        return [
            "id": e.id,
            "start": moments.iso(e.start),
            "end": moments.iso(e.end),
            "seconds": seconds(e.duration),
            "hours": (e.duration / 36).rounded() / 100,
            "title": e.title,
            "notes": e.notes,
            "project": tree.path(e.projectID),
            "billing": e.billing.rawValue,
            "hourly_rate": rate,
            "amount": Billing.amount(for: e, tree: tree, roundingMinutes: 0),
        ]
    }

    private func limit(_ arguments: [String: Any], standard: Int, most: Int) -> Int {
        min(most, max(1, (arguments["limit"] as? NSNumber)?.intValue ?? standard))
    }

    /// Finds one project from what the assistant called it. An exact name or path wins; otherwise
    /// a single partial match on the path. Anything unclear is an error that lists the choices.
    func resolveProject(_ raw: String, _ tree: ProjectTree) throws -> Int64 {
        func normal(_ value: String) -> String {
            value.folded
                .replacingOccurrences(of: " > ", with: " ▸ ")
                .replacingOccurrences(of: " / ", with: " ▸ ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let wanted = normal(raw)
        let all = tree.flattened().map { $0.project }
        func unclear(_ matches: [Project]) -> ToolError {
            ToolError("More than one project matches \"\(raw)\": "
                + matches.map { tree.path($0.id) }.joined(separator: "; ") + ". Use the full path.")
        }
        guard !wanted.isEmpty else { throw ToolError("The project name is empty.") }

        let byPath = all.filter { normal(tree.path($0.id)) == wanted }
        if byPath.count == 1 { return byPath[0].id }
        let byName = all.filter { normal($0.name) == wanted }
        if byName.count == 1 { return byName[0].id }
        if byName.count > 1 { throw unclear(byName) }
        let partial = all.filter { normal(tree.path($0.id)).contains(wanted) }
        if partial.count == 1 { return partial[0].id }
        if partial.count > 1 { throw unclear(partial) }
        let known = all.prefix(40).map { tree.path($0.id) }.joined(separator: "; ")
        throw ToolError("No project is called \"\(raw)\". The projects are: \(known.isEmpty ? "none yet" : known).")
    }

    // MARK: - Reading

    private func getSummary(_ arguments: [String: Any], _ store: DataStore, _ tree: ProjectTree) throws -> [String: Any] {
        let (from, to) = try moments.range(arguments)
        let grouping = arguments["group_by"] as? String ?? "project"
        guard ["project", "app", "day"].contains(grouping) else {
            throw ToolError("group_by has to be project, app or day.")
        }
        let segments = Timeline.segments(activities: store.activities(from: from, to: to),
                                         entries: store.entries(from: from, to: to), from: from, to: to)
        var totals: [String: Double] = [:]
        var total = 0.0
        for segment in segments where segment.duration > 0 {
            total += segment.duration
            switch grouping {
            case "app":
                totals[segment.isEntry ? "Time entries" : (segment.activity?.app ?? "Unknown"), default: 0] += segment.duration
            case "day":
                // Activity never crosses midnight, but an entry can.
                var cursor = segment.start
                while cursor < segment.end {
                    let pieceEnd = min(segment.end, moments.nextMidnight(after: cursor))
                    totals[moments.dayKey(cursor), default: 0] += pieceEnd - cursor
                    cursor = pieceEnd
                }
            default:
                totals[tree.path(segment.projectID), default: 0] += segment.duration
            }
        }
        let ordered = grouping == "day"
            ? totals.sorted { $0.key < $1.key }
            : totals.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
        return [
            "from": moments.iso(from),
            "to": moments.iso(to),
            "group_by": grouping,
            "total_seconds": seconds(total),
            "total": Format.duration(total),
            "groups": ordered.map { name, value in
                [
                    "name": name,
                    "seconds": seconds(value),
                    "duration": Format.duration(value),
                    "share": total > 0 ? (value / total * 100).rounded() / 100 : 0,
                ] as [String: Any]
            },
        ]
    }

    private func listActivities(_ arguments: [String: Any], _ store: DataStore, _ tree: ProjectTree,
                                hide: Bool) throws -> [String: Any] {
        let (from, to) = try moments.range(arguments)
        var activities = store.activities(from: from, to: to)
        if let raw = arguments["project"] as? String {
            if raw.folded == "unassigned" {
                activities = activities.filter { $0.projectID == nil }
            } else {
                let id = try resolveProject(raw, tree)
                let wanted = tree.descendants(of: id).union([id])
                activities = activities.filter { $0.projectID.map(wanted.contains) ?? false }
            }
        }
        let most = limit(arguments, standard: 200, most: 1000)
        let total = activities.reduce(0) { $0 + $1.duration }
        return [
            "from": moments.iso(from),
            "to": moments.iso(to),
            "count": activities.count,
            "total_seconds": seconds(total),
            "total": Format.duration(total),
            "truncated": activities.count > most,
            "activities": activities.prefix(most).map { activityRow($0, tree, hide: hide) },
        ]
    }

    private func searchActivities(_ arguments: [String: Any], _ store: DataStore, _ tree: ProjectTree,
                                  hide: Bool) throws -> [String: Any] {
        let query = (arguments["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).folded
        guard !query.isEmpty else { throw ToolError("Give some text to search for in \"query\".") }
        let (from, to) = try moments.range(arguments, defaultDays: 30)
        let matches = store.activities(from: from, to: to).filter { a in
            // With details hidden, only the app name may give a match away.
            let fields = hide ? [a.app] : [a.app, a.title, a.url, a.path]
            return fields.contains { $0.folded.contains(query) }
        }
        let most = limit(arguments, standard: 50, most: 500)
        let total = matches.reduce(0) { $0 + $1.duration }
        return [
            "from": moments.iso(from),
            "to": moments.iso(to),
            "count": matches.count,
            "total_seconds": seconds(total),
            "total": Format.duration(total),
            "truncated": matches.count > most,
            "activities": matches.reversed().prefix(most).map { activityRow($0, tree, hide: hide) },
        ]
    }

    private func whatWasIDoing(_ arguments: [String: Any], _ store: DataStore, _ tree: ProjectTree,
                               hide: Bool) throws -> [String: Any] {
        let at = try moments.parse(arguments["at"] as? String ?? "now")
        let reach = 300.0
        let entries = store.entries(from: at - reach, to: at + reach)
        let activities = store.activities(from: at - reach, to: at + reach)

        func found(kind: String, exact: Bool, _ row: [String: Any]) -> [String: Any] {
            var out = row
            out["found"] = true
            out["kind"] = kind
            out["exact"] = exact
            out["at"] = moments.iso(at)
            return out
        }
        if let entry = entries.first(where: { $0.start <= at && at < $0.end }) {
            return found(kind: "time_entry", exact: true, entryRow(entry, tree))
        }
        if let activity = activities.first(where: { $0.start <= at && at < $0.end }) {
            return found(kind: "activity", exact: true, activityRow(activity, tree, hide: hide))
        }
        func distance(_ start: Double, _ end: Double) -> Double { min(abs(at - start), abs(at - end)) }
        let nearestActivity = activities.min { distance($0.start, $0.end) < distance($1.start, $1.end) }
        let nearestEntry = entries.min { distance($0.start, $0.end) < distance($1.start, $1.end) }
        let activityGap = nearestActivity.map { distance($0.start, $0.end) } ?? .infinity
        let entryGap = nearestEntry.map { distance($0.start, $0.end) } ?? .infinity
        if let entry = nearestEntry, entryGap <= activityGap {
            return found(kind: "time_entry", exact: false, entryRow(entry, tree))
        }
        if let activity = nearestActivity {
            return found(kind: "activity", exact: false, activityRow(activity, tree, hide: hide))
        }
        return ["found": false, "at": moments.iso(at), "note": "Nothing was recorded within five minutes of that time."]
    }

    private func listProjects(_ tree: ProjectTree) -> [String: Any] {
        [
            "projects": tree.flattened().map { project, depth in
                [
                    "id": project.id,
                    "name": project.name,
                    "path": tree.path(project.id),
                    "parent_id": project.parentID.map { $0 as Any } ?? NSNull(),
                    "depth": depth,
                    "hourly_rate": tree.effectiveRate(project.id),
                    "productivity": project.productivity,
                ] as [String: Any]
            },
        ]
    }

    private func billing(_ raw: String) throws -> BillingStatus {
        let wanted = raw.folded.replacingOccurrences(of: " ", with: "_")
        guard let status = BillingStatus(rawValue: wanted) else {
            throw ToolError("\"\(raw)\" is not a billing status. Use one of: \(billingValues.joined(separator: ", ")).")
        }
        return status
    }

    private func listTimeEntries(_ arguments: [String: Any], _ store: DataStore, _ tree: ProjectTree) throws -> [String: Any] {
        let (from, to) = try moments.range(arguments)
        var entries = store.entries(from: from, to: to)
        if let raw = arguments["billing"] as? String {
            let status = try billing(raw)
            entries = entries.filter { $0.billing == status }
        }
        let total = entries.reduce(0) { $0 + $1.duration }
        let amount = entries.reduce(0) { $0 + Billing.amount(for: $1, tree: tree, roundingMinutes: 0) }
        return [
            "from": moments.iso(from),
            "to": moments.iso(to),
            "count": entries.count,
            "total_seconds": seconds(total),
            "total": Format.duration(total),
            "total_amount": (amount * 100).rounded() / 100,
            "entries": entries.map { entryRow($0, tree) },
        ]
    }

    // MARK: - Writing

    /// A time entry as the arguments describe it, checked but not saved.
    struct EntryRequest {
        let start: Double
        let end: Double
        let title: String
        let projectID: Int64?
        let notes: String
        let billing: BillingStatus
    }

    func entryRequest(_ arguments: [String: Any], _ tree: ProjectTree) throws -> EntryRequest {
        guard let rawStart = arguments["start"] as? String, let rawEnd = arguments["end"] as? String else {
            throw ToolError("A time entry needs a \"start\" and an \"end\".")
        }
        let start = try moments.parse(rawStart)
        let end = try moments.parse(rawEnd)
        guard end > start else { throw ToolError("The entry has to end after it starts.") }
        guard end - start <= 86400 else { throw ToolError("One entry cannot be longer than 24 hours.") }
        let title = (arguments["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw ToolError("A time entry needs a \"title\".") }
        let projectID = try (arguments["project"] as? String).map { try resolveProject($0, tree) }
        let status = try (arguments["billing"] as? String).map(billing) ?? .undetermined
        return EntryRequest(start: start, end: end, title: title, projectID: projectID,
                            notes: arguments["notes"] as? String ?? "", billing: status)
    }

    private func createTimeEntry(_ arguments: [String: Any], _ store: DataStore, _ tree: ProjectTree) throws -> [String: Any] {
        let entry = try entryRequest(arguments, tree)
        let id = store.addEntry(start: entry.start, end: entry.end, projectID: entry.projectID, title: entry.title,
                                notes: entry.notes, billing: entry.billing)
        guard id > 0 else { throw ToolError("Tickless could not save the entry.") }
        return [
            "created": true,
            "entry": entryRow(TimeEntry(id: id, start: entry.start, end: entry.end, projectID: entry.projectID,
                                        title: entry.title, notes: entry.notes, billing: entry.billing), tree),
        ]
    }

    /// Filing as the arguments describe it, checked but not done.
    struct AssignRequest {
        let ids: [Int64]
        let missing: [Int64]
        let projectID: Int64?
    }

    func assignRequest(_ arguments: [String: Any], _ store: DataStore, _ tree: ProjectTree) throws -> AssignRequest {
        let asked = (arguments["activity_ids"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.int64Value }
        guard !asked.isEmpty else { throw ToolError("Give at least one id in \"activity_ids\".") }
        guard asked.count <= 500 else { throw ToolError("File at most 500 activities in one call.") }

        let projectID: Int64?
        switch arguments["project"] {
        case let name as String where name.folded != "unassigned":
            projectID = try resolveProject(name, tree)
        case is String, is NSNull:
            projectID = nil
        default:
            throw ToolError("Say which \"project\" to file under, or null for unassigned.")
        }
        let ids = store.existingActivityIDs(asked)
        guard !ids.isEmpty else { throw ToolError("None of those activity ids exist.") }
        return AssignRequest(ids: ids, missing: asked.filter { !ids.contains($0) }, projectID: projectID)
    }

    private func assignProject(_ arguments: [String: Any], _ store: DataStore, _ tree: ProjectTree) throws -> [String: Any] {
        let request = try assignRequest(arguments, store, tree)
        store.assign(activityIDs: request.ids, to: request.projectID)
        return [
            "updated": request.ids.count,
            "not_found": request.missing,
            "project": tree.path(request.projectID),
        ]
    }
}
