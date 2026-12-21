import Foundation
import Testing
@testable import TicklessCore
@testable import TicklessMCP

private func utc() -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}

/// 2026-03-10 00:00:00 UTC, a Tuesday.
private let day: Double = 1_773_100_800
private let hour: Double = 3600

/// A store with two projects, a morning of activity and one meeting, and a server over it
/// whose clock reads 15:00 on that day.
private final class Fixture {
    let store: DataStore
    let server: MCPServer
    var writes = 0
    let work: Int64
    let dev: Int64
    let admin: Int64
    var xcode: Int64 = 0
    var safari: Int64 = 0
    var mail: Int64 = 0

    init(enabled: Bool = true, writesAllowed: Bool = false, hide: Bool = false) throws {
        store = try DataStore.inMemory()
        work = store.addProject(name: "Work")
        dev = store.addProject(name: "Development", parentID: work)
        admin = store.addProject(name: "Admin")
        var devProject = store.projects().first { $0.name == "Development" }!
        devProject.hourlyRate = 100
        store.updateProject(devProject)

        xcode = store.insertActivity(
            start: day + 9 * hour, end: day + 11 * hour,
            sample: Sample(time: 0, bundleID: "com.apple.dt.Xcode", app: "Xcode", title: "Tracker.swift",
                           path: "/Users/someone/code/Tracker.swift"), projectID: dev)
        safari = store.insertActivity(
            start: day + 11 * hour, end: day + 11.5 * hour,
            sample: Sample(time: 0, bundleID: "com.apple.Safari", app: "Safari", title: "Pull request 42",
                           url: "https://github.com/acme/app/pull/42"), projectID: dev)
        mail = store.insertActivity(
            start: day + 13 * hour, end: day + 13.25 * hour,
            sample: Sample(time: 0, bundleID: "com.apple.mail", app: "Mail", title: "Inbox"), projectID: nil)
        store.addEntry(start: day + 14 * hour, end: day + 14.5 * hour, projectID: dev, title: "Standup",
                       billing: .billable)

        if enabled { store.setSetting(MCPSettings.enabled, "1") }
        if writesAllowed { store.setSetting(MCPSettings.allowWrites, "1") }
        if hide { store.setSetting(MCPSettings.hideDetails, "1") }

        var counter: () -> Void = {}
        server = MCPServer(store: store, calendar: utc(), now: { Date(timeIntervalSince1970: day + 15 * hour) },
                           onWrite: { counter() })
        counter = { [unowned self] in self.writes += 1 }
    }

    /// Sends one request and returns the decoded reply.
    func send(_ method: String, _ params: [String: Any] = [:], id: Any = 1) -> [String: Any] {
        let request: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
        let line = String(decoding: try! JSONSerialization.data(withJSONObject: request), as: UTF8.self)
        guard let reply = server.handle(line: line) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: Data(reply.utf8))) as? [String: Any] ?? [:]
    }

    /// Calls a tool. Returns whether it failed and the text it sent back.
    func call(_ name: String, _ arguments: [String: Any] = [:]) -> (failed: Bool, text: String) {
        let result = send("tools/call", ["name": name, "arguments": arguments])["result"] as? [String: Any] ?? [:]
        let content = result["content"] as? [[String: Any]] ?? []
        return (result["isError"] as? Bool ?? true, content.first?["text"] as? String ?? "")
    }

    /// Calls a tool that is expected to work and decodes its JSON.
    func ok(_ name: String, _ arguments: [String: Any] = [:]) -> [String: Any] {
        let (failed, text) = call(name, arguments)
        #expect(!failed, "\(name) failed: \(text)")
        return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
    }
}

private func rows(_ object: [String: Any], _ key: String) -> [[String: Any]] {
    object[key] as? [[String: Any]] ?? []
}

@Suite struct ProtocolTests {
    @Test func initializeEchoesAKnownVersionAndOffersTools() throws {
        let f = try Fixture()
        let result = f.send("initialize", ["protocolVersion": "2025-03-26", "capabilities": [:] as [String: Any]])["result"] as? [String: Any]
        #expect(result?["protocolVersion"] as? String == "2025-03-26")
        #expect((result?["capabilities"] as? [String: Any])?["tools"] != nil)
        #expect((result?["serverInfo"] as? [String: Any])?["name"] as? String == "tickless")
    }

    @Test func initializeFallsBackToTheNewestVersion() throws {
        let f = try Fixture()
        let result = f.send("initialize", ["protocolVersion": "1999-01-01"])["result"] as? [String: Any]
        #expect(result?["protocolVersion"] as? String == MCPServer.protocolVersions[0])
    }

    @Test func notificationsAndBlankLinesGetNoReply() throws {
        let f = try Fixture()
        #expect(f.server.handle(line: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        #expect(f.server.handle(line: "   ") == nil)
        #expect(f.server.handle(line: #"{"jsonrpc":"2.0","id":4,"result":{}}"#) == nil)
    }

    @Test func pingAnswersWithAnEmptyResult() throws {
        let f = try Fixture()
        let reply = f.send("ping", id: "abc")
        #expect(reply["id"] as? String == "abc")
        #expect((reply["result"] as? [String: Any])?.isEmpty == true)
    }

    @Test func protocolFaultsUseJSONRPCErrorCodes() throws {
        let f = try Fixture()
        func code(_ line: String) -> Int? {
            let reply = f.server.handle(line: line).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any]
            return (reply?["error"] as? [String: Any])?["code"] as? Int
        }
        #expect(code("not json") == -32700)
        #expect(code("[1,2]") == -32600)
        #expect(code(#"{"jsonrpc":"2.0","id":1}"#) == -32600)
        #expect(code(#"{"jsonrpc":"2.0","id":1,"method":"resources/list"}"#) == -32601)
        #expect(code(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"nope"}}"#) == -32602)
    }

    @Test func writingToolsAreListedOnlyWhenWritesAreAllowed() throws {
        func names(_ f: Fixture) -> [String] {
            rows(f.send("tools/list")["result"] as? [String: Any] ?? [:], "tools").compactMap { $0["name"] as? String }
        }
        let readOnly = names(try Fixture())
        #expect(readOnly.count == 6)
        #expect(!readOnly.contains("create_time_entry"))
        let writable = names(try Fixture(writesAllowed: true))
        #expect(writable.count == 8)
        #expect(writable.contains("create_time_entry") && writable.contains("assign_project"))
    }

    @Test func everyToolHasAnObjectSchema() throws {
        for tool in MCPServer.tools {
            let schema = tool.json["inputSchema"] as? [String: Any]
            #expect(schema?["type"] as? String == "object")
            let properties = schema?["properties"] as? [String: Any] ?? [:]
            for name in tool.required { #expect(properties[name] != nil, "\(tool.name) requires unknown \(name)") }
        }
    }
}

@Suite struct GateTests {
    @Test func nothingIsReturnedWhileTheServerIsOff() throws {
        let f = try Fixture(enabled: false)
        let (failed, text) = f.call("get_summary")
        #expect(failed)
        #expect(text.contains("turned off"))
        #expect(!text.contains("Xcode"))
    }

    @Test func aMissingDatabaseIsExplained() {
        let server = MCPServer(store: nil)
        let reply = server.handle(line: #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_projects"}}"#) ?? ""
        #expect(reply.contains("\"isError\":true"))
        #expect(reply.contains("Open Tickless once"))
        // Listing tools still works, so the assistant can see what exists.
        #expect(server.handle(line: #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)?.contains("get_summary") == true)
    }

    @Test func writesAreRefusedUntilAllowed() throws {
        let f = try Fixture()
        let (failed, text) = f.call("create_time_entry", [
            "start": "2026-03-10T16:00:00Z", "end": "2026-03-10T17:00:00Z", "title": "Call",
        ])
        #expect(failed)
        #expect(text.contains("read only"))
        #expect(f.store.entries(from: day, to: day + 24 * hour).count == 1)
        #expect(f.writes == 0)
    }

    @Test func hidingDetailsBlanksTitlesAddressesAndPaths() throws {
        let f = try Fixture(hide: true)
        let listed = rows(f.ok("list_activities"), "activities")
        #expect(listed.count == 3)
        for row in listed {
            #expect(row["title"] as? String == "")
            #expect(row["url"] as? String == "")
            #expect(row["path"] as? String == "")
        }
        #expect(listed.first?["app"] as? String == "Xcode")
        // A title must not be findable either, or search would leak it.
        #expect(f.ok("search_activities", ["query": "pull request"])["count"] as? Int == 0)
        #expect(f.ok("search_activities", ["query": "safari"])["count"] as? Int == 1)
    }
}

@Suite struct ReadingToolTests {
    @Test func summaryByProjectCountsEntriesAndActivity() throws {
        let f = try Fixture()
        let summary = f.ok("get_summary")
        // 2h + 30m + 15m of activity and a 30m entry.
        #expect(summary["total_seconds"] as? Int == 11700)
        #expect(summary["total"] as? String == "3h 15m")
        let groups = rows(summary, "groups")
        #expect(groups.first?["name"] as? String == "Work ▸ Development")
        #expect(groups.first?["seconds"] as? Int == 10800)
        #expect(groups.first?["share"] as? Double == 0.92)
        #expect(groups.last?["seconds"] as? Int == 900)
    }

    @Test func summaryByAppAndByDay() throws {
        let f = try Fixture()
        let byApp = rows(f.ok("get_summary", ["group_by": "app"]), "groups")
        // Safari and the entry tie at 30 minutes, so the name decides.
        #expect(byApp.map { $0["name"] as? String } == ["Xcode", "Safari", "Time entries", "Mail"])

        // An entry that crosses midnight is split between the two days.
        f.store.addEntry(start: day + 23 * hour, end: day + 25 * hour, projectID: nil, title: "Late call")
        let byDay = rows(f.ok("get_summary", ["from": "2026-03-10", "to": "2026-03-11", "group_by": "day"]), "groups")
        #expect(byDay.map { $0["name"] as? String } == ["2026-03-10", "2026-03-11"])
        #expect(byDay.map { $0["seconds"] as? Int } == [11700 + 3600, 3600])
    }

    @Test func summaryRejectsAnUnknownGrouping() throws {
        let f = try Fixture()
        #expect(f.call("get_summary", ["group_by": "colour"]).failed)
    }

    @Test func activitiesCanBeFilteredByProject() throws {
        let f = try Fixture()
        let all = f.ok("list_activities", ["from": "today"])
        #expect(all["count"] as? Int == 3)
        #expect(rows(all, "activities").first?["start"] as? String == "2026-03-10T09:00:00Z")

        // A parent project includes its children.
        #expect(f.ok("list_activities", ["project": "work"])["count"] as? Int == 2)
        #expect(f.ok("list_activities", ["project": "Unassigned"])["count"] as? Int == 1)
        #expect(f.ok("list_activities", ["project": "Admin"])["count"] as? Int == 0)

        let cut = f.ok("list_activities", ["limit": 2])
        #expect(cut["truncated"] as? Bool == true)
        #expect(rows(cut, "activities").count == 2)
        #expect(cut["count"] as? Int == 3)
    }

    @Test func yesterdayIsEmptyAndRangesAreChecked() throws {
        let f = try Fixture()
        #expect(f.ok("list_activities", ["from": "yesterday", "to": "yesterday"])["count"] as? Int == 0)
        #expect(f.call("list_activities", ["from": "2026-03-10", "to": "2026-03-09"]).text.contains("later than"))
        #expect(f.call("list_activities", ["from": "2020-01-01"]).text.contains("400 days"))
        #expect(f.call("list_activities", ["from": "2026-02-31"]).text.contains("not a real date"))
        #expect(f.call("list_activities", ["from": "last tuesday"]).failed)
    }

    @Test func searchLooksInEveryFieldNewestFirst() throws {
        let f = try Fixture()
        let byHost = f.ok("search_activities", ["query": "GITHUB"])
        #expect(byHost["count"] as? Int == 1)
        #expect(byHost["total"] as? String == "30m")
        #expect(f.ok("search_activities", ["query": "tracker"])["count"] as? Int == 1)
        let both = rows(f.ok("search_activities", ["query": "a"]), "activities")
        #expect(both.first?["app"] as? String == "Mail")
        #expect(f.call("search_activities", ["query": "  "]).failed)
    }

    @Test func whatWasIDoingFindsTheMomentOrTheNearestOne() throws {
        let f = try Fixture()
        let exact = f.ok("what_was_i_doing", ["at": "2026-03-10T10:00:00Z"])
        #expect(exact["kind"] as? String == "activity")
        #expect(exact["exact"] as? Bool == true)
        #expect(exact["app"] as? String == "Xcode")

        // A time entry wins over whatever else was on screen.
        let meeting = f.ok("what_was_i_doing", ["at": "2026-03-10 14:10"])
        #expect(meeting["kind"] as? String == "time_entry")
        #expect(meeting["title"] as? String == "Standup")

        let near = f.ok("what_was_i_doing", ["at": "2026-03-10T11:32:00Z"])
        #expect(near["exact"] as? Bool == false)
        #expect(near["app"] as? String == "Safari")

        // "now" is 15:00, half an hour after the last thing recorded.
        #expect(f.ok("what_was_i_doing")["found"] as? Bool == false)
    }

    @Test func projectsComeWithPathsAndInheritedRates() throws {
        let f = try Fixture()
        let projects = rows(f.ok("list_projects"), "projects")
        #expect(projects.map { $0["path"] as? String } == ["Work", "Work ▸ Development", "Admin"])
        #expect(projects[1]["hourly_rate"] as? Double == 100)
        #expect(projects[1]["parent_id"] as? Int64 == f.work)
        #expect(projects[0]["parent_id"] is NSNull)
    }

    @Test func entriesCarryHoursRateAndAmount() throws {
        let f = try Fixture()
        let listed = f.ok("list_time_entries")
        #expect(listed["count"] as? Int == 1)
        #expect(listed["total_amount"] as? Double == 50)
        let entry = rows(listed, "entries")[0]
        #expect(entry["hours"] as? Double == 0.5)
        #expect(entry["billing"] as? String == "billable")
        #expect(f.ok("list_time_entries", ["billing": "paid"])["count"] as? Int == 0)
        #expect(f.ok("list_time_entries", ["billing": "Billable"])["count"] as? Int == 1)
        #expect(f.call("list_time_entries", ["billing": "free"]).text.contains("not a billing status"))
    }
}

@Suite struct WritingToolTests {
    @Test func createsAnEntryAndTellsTheApp() throws {
        let f = try Fixture(writesAllowed: true)
        let made = f.ok("create_time_entry", [
            "start": "2026-03-10T16:00:00Z", "end": "2026-03-10T17:30:00Z", "title": " Client call ",
            "project": "development", "notes": "Scope", "billing": "billable",
        ])
        #expect(made["created"] as? Bool == true)
        #expect((made["entry"] as? [String: Any])?["amount"] as? Double == 150)
        let stored = f.store.entries(from: day + 16 * hour, to: day + 18 * hour)
        #expect(stored.count == 1)
        #expect(stored[0].title == "Client call")
        #expect(stored[0].projectID == f.dev)
        #expect(stored[0].notes == "Scope")
        #expect(stored[0].billing == .billable)
        #expect(f.writes == 1)
    }

    @Test func badEntriesAreRefusedAndNothingIsSaved() throws {
        let f = try Fixture(writesAllowed: true)
        let good: [String: Any] = ["start": "2026-03-10T16:00:00Z", "end": "2026-03-10T17:00:00Z", "title": "Call"]
        func refused(_ change: [String: Any]) -> String {
            let (failed, text) = f.call("create_time_entry", good.merging(change) { $1 })
            #expect(failed)
            return text
        }
        #expect(refused(["end": "2026-03-10T15:00:00Z"]).contains("end after"))
        #expect(refused(["end": "2026-03-12T17:00:00Z"]).contains("24 hours"))
        #expect(refused(["title": "  "]).contains("title"))
        #expect(refused(["project": "Nope"]).contains("No project is called"))
        #expect(f.call("create_time_entry", ["title": "x"]).failed)
        #expect(f.store.entries(from: day, to: day + 48 * hour).count == 1)
        #expect(f.writes == 0)
    }

    @Test func filesActivityByHandAndReportsMissingIds() throws {
        let f = try Fixture(writesAllowed: true)
        let done = f.ok("assign_project", ["activity_ids": [f.mail, 9999], "project": "Admin"])
        #expect(done["updated"] as? Int == 1)
        #expect(done["not_found"] as? [Int] == [9999])
        let mail = f.store.activities(from: day, to: day + 24 * hour).first { $0.id == f.mail }
        #expect(mail?.projectID == f.admin)
        #expect(mail?.manual == true)

        let cleared = f.ok("assign_project", ["activity_ids": [f.xcode], "project": NSNull()])
        #expect(cleared["project"] as? String == ProjectTree([]).path(nil))
        #expect(f.store.activities(from: day, to: day + 24 * hour).first { $0.id == f.xcode }?.projectID == nil)
        #expect(f.writes == 2)

        #expect(f.call("assign_project", ["activity_ids": [9999], "project": "Admin"]).text.contains("None of those"))
        #expect(f.call("assign_project", ["activity_ids": [] as [Int], "project": "Admin"]).failed)
        #expect(f.call("assign_project", ["activity_ids": [f.mail]]).failed)
    }
}

@Suite struct ProjectLookupTests {
    @Test func namesPathsAndPartialMatches() throws {
        let f = try Fixture()
        let tree = ProjectTree(f.store.projects())
        #expect(try f.server.resolveProject("Admin", tree) == f.admin)
        #expect(try f.server.resolveProject("work ▸ development", tree) == f.dev)
        #expect(try f.server.resolveProject("Work > Development", tree) == f.dev)
        #expect(try f.server.resolveProject("Work / Development", tree) == f.dev)
        #expect(try f.server.resolveProject("develop", tree) == f.dev)
        #expect(throws: ToolError.self) { try f.server.resolveProject("", tree) }
        #expect(throws: ToolError.self) { try f.server.resolveProject("Marketing", tree) }
    }

    @Test func anUnclearNameListsTheChoices() throws {
        let f = try Fixture()
        f.store.addProject(name: "Development", parentID: f.admin)
        let tree = ProjectTree(f.store.projects())
        do {
            _ = try f.server.resolveProject("Development", tree)
            Issue.record("An unclear name should not resolve.")
        } catch let error as ToolError {
            #expect(error.message.contains("Work ▸ Development"))
            #expect(error.message.contains("Admin ▸ Development"))
        }
        #expect(try f.server.resolveProject("Admin ▸ Development", tree) != f.dev)
    }
}

@Suite struct MomentsTests {
    private let moments = Moments(calendar: utc(), now: { Date(timeIntervalSince1970: day + 15 * hour) })

    @Test func wordsDatesAndTimes() throws {
        #expect(try moments.parse("today") == day)
        #expect(try moments.parse("Today", endOfDay: true) == day + 24 * hour)
        #expect(try moments.parse("yesterday") == day - 24 * hour)
        #expect(try moments.parse("now") == day + 15 * hour)
        #expect(try moments.parse(" 2026-03-11 ") == day + 24 * hour)
        #expect(try moments.parse("2026-03-10T14:30:00+02:00") == day + 12.5 * hour)
        #expect(try moments.parse("2026-03-10t09:00:00.250z") == day + 9 * hour + 0.25)
        #expect(try moments.parse("2026-03-10T09:15") == day + 9.25 * hour)
        #expect(try moments.parse("2026-03-10 09:15:30") == day + 9.25 * hour + 30)
    }

    @Test func defaultRangesAndDayKeys() throws {
        let today = try moments.range([:])
        #expect(today.from == day && today.to == day + 24 * hour)
        let month = try moments.range([:], defaultDays: 30)
        #expect(month.from == day - 29 * 24 * hour)
        #expect(moments.dayKey(day + 23 * hour) == "2026-03-10")
        #expect(moments.nextMidnight(after: day + 23 * hour) == day + 24 * hour)
        #expect(moments.iso(day) == "2026-03-10T00:00:00Z")
    }
}

@Suite struct AbilityListTests {
    @Test func theAppListsExactlyWhatTheServerOffers() {
        #expect(MCPSettings.abilities.map(\.title) == MCPServer.tools.map(\.title))
        #expect(MCPSettings.abilities.map(\.writes) == MCPServer.tools.map(\.writes))
    }
}
