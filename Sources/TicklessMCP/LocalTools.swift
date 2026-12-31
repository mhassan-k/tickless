import Foundation
import TicklessCore

/// What saving a proposal gave back, and the change it made, so it can be undone.
public struct CommitResult {
    public let output: AssistantToolOutput
    public let change: StoredChange
}

/// A change a tool would make, described for a card the user can Add or Discard.
public struct WriteProposal: Equatable {
    public struct Field: Equatable {
        public let label: String
        public let value: String
    }

    public enum Kind: Equatable {
        case newEntry
        case fileActivity
    }

    public let kind: Kind
    public let headline: String
    public let detail: String
    public let fields: [Field]
    /// The project the change files under, for its colour.
    public let projectID: Int64?
    /// What goes back to the tool when the user presses Add.
    public let call: AssistantToolCall
}

/// The MCP server's tools, for the assistant inside the app. Reading tools run at once on this
/// Mac. Writing tools never run when asked: they come back as a proposal, and run only on commit.
public final class LocalTools {
    private let server: MCPServer
    private let store: DataStore

    public init(store: DataStore, calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        self.store = store
        server = MCPServer(store: store, calendar: calendar, now: now, watchErrors: false)
    }

    /// The tools to offer. Writing tools are left out unless changes are allowed.
    public static func tools(allowWrites: Bool) -> [AssistantTool] {
        MCPServer.tools.filter { allowWrites || !$0.writes }.map { definition in
            AssistantTool(name: definition.name, description: definition.description, schema: [
                "type": "object", "properties": definition.properties, "required": definition.required,
            ])
        }
    }

    public static func writes(_ name: String) -> Bool {
        MCPServer.tools.first { $0.name == name }?.writes ?? false
    }

    /// The tool's name as the app shows it.
    public static func title(_ name: String) -> String {
        MCPServer.tools.first { $0.name == name }?.title ?? name
    }

    /// Runs a reading tool. A writing tool is refused here: use `propose` and `commit`.
    public func read(_ call: AssistantToolCall, hideDetails: Bool) -> AssistantToolOutput {
        guard MCPServer.tools.contains(where: { $0.name == call.name }) else {
            return AssistantToolOutput(call: call, text: "There is no tool called \(call.name).", isError: true)
        }
        guard !Self.writes(call.name) else {
            return AssistantToolOutput(call: call, text: "This tool changes data and needs the user's approval.", isError: true)
        }
        return attempt(call) { try server.run(call.name, call.argumentObject, store: store, hide: hideDetails) }
    }

    /// Checks a writing call and describes it, changing nothing.
    public func propose(_ call: AssistantToolCall) -> Result<WriteProposal, AssistantToolOutput> {
        let tree = ProjectTree(store.projects())
        let arguments = call.argumentObject
        do {
            switch call.name {
            case "create_time_entry":
                let entry = try server.entryRequest(arguments, tree)
                var fields = [
                    WriteProposal.Field(label: "Title", value: entry.title),
                    WriteProposal.Field(label: "When", value: span(entry.start, entry.end)),
                    WriteProposal.Field(label: "Project", value: entry.projectID == nil ? L("None") : tree.shownPath(entry.projectID)),
                    WriteProposal.Field(label: "Billing", value: L10n.text(entry.billing.label)),
                ]
                if !entry.notes.isEmpty { fields.append(WriteProposal.Field(label: "Notes", value: entry.notes)) }
                return .success(WriteProposal(kind: .newEntry, headline: entry.title,
                                              detail: L("\(L10n.duration(entry.end - entry.start)) as a time entry"),
                                              fields: fields, projectID: entry.projectID, call: call))
            case "assign_project":
                let request = try server.assignRequest(arguments, store, tree)
                let activities = store.activities(ids: request.ids)
                let seconds = activities.reduce(0) { $0 + $1.duration }
                var apps: [String] = []
                for activity in activities where !apps.contains(activity.app) { apps.append(activity.app) }
                let shownApps = apps.count > 3
                    ? L("\(apps.prefix(3).joined(separator: ", ")) and others") : apps.joined(separator: ", ")
                let target = tree.shownPath(request.projectID)
                let days = activities.first.map { first in
                    let last = activities.last ?? first
                    return Calendar.current.isDate(Date(timeIntervalSince1970: first.start),
                                                   inSameDayAs: Date(timeIntervalSince1970: last.start))
                        ? " " + L("on \(day(first.start))") : " " + L("from \(day(first.start)) to \(day(last.start))")
                } ?? ""
                let count = L10n.count(activities.count, .activities)
                return .success(WriteProposal(
                    kind: .fileActivity,
                    headline: request.projectID == nil
                        ? L("Mark \(L10n.duration(seconds) + days) as unassigned")
                        : L("File \(L10n.duration(seconds) + days) under \(target)"),
                    detail: L("\(count) in \(shownApps). Rules will no longer move them."),
                    fields: [], projectID: request.projectID, call: call))
            default:
                return .failure(AssistantToolOutput(call: call, text: "There is no writing tool called \(call.name).", isError: true))
            }
        } catch let error as ToolError {
            return .failure(AssistantToolOutput(call: call, text: error.message, isError: true))
        } catch {
            return .failure(AssistantToolOutput(call: call, text: "Tickless hit an unexpected error: \(error)", isError: true))
        }
    }

    /// Makes the change a proposal described. Only the user's Add calls this.
    public func commit(_ proposal: WriteProposal) -> CommitResult {
        let call = proposal.call
        let filed = (call.argumentObject["activity_ids"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.int64Value }
        var output: AssistantToolOutput?
        let change = store.recording(entryIDs: [], activityIDs: filed) {
            var created: [Int64] = []
            output = attempt(call) {
                let result = try server.run(call.name, call.argumentObject, store: store)
                if let id = ((result["entry"] as? [String: Any])?["id"] as? NSNumber)?.int64Value { created = [id] }
                return result
            }
            return created
        }
        return CommitResult(output: output!, change: change)
    }

    private func attempt(_ call: AssistantToolCall, _ body: () throws -> [String: Any]) -> AssistantToolOutput {
        do {
            return AssistantToolOutput(call: call, text: MCPServer.encode(try body()), isError: false)
        } catch let error as ToolError {
            return AssistantToolOutput(call: call, text: error.message, isError: true)
        } catch {
            return AssistantToolOutput(call: call, text: "Tickless hit an unexpected error: \(error)", isError: true)
        }
    }

    private func day(_ t: Double) -> String {
        Date(timeIntervalSince1970: t).formatted(L10n.date.day().month(.abbreviated))
    }

    private func span(_ start: Double, _ end: Double) -> String {
        let from = Date(timeIntervalSince1970: start), to = Date(timeIntervalSince1970: end)
        let time = L10n.date.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
        return day(start) + " · " + from.formatted(time) + "–" + to.formatted(time)
    }
}
