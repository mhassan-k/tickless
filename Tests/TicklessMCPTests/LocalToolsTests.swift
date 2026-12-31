import Foundation
import Testing
@testable import TicklessCore
@testable import TicklessMCP

/// 2026-03-10 00:00:00 UTC.
private let day: Double = 1_773_100_800
private let hour: Double = 3600

private func utc() -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}

private func fixture() throws -> (DataStore, LocalTools, Int64, Int64) {
    let store = try DataStore.inMemory()
    let work = store.addProject(name: "Work")
    let site = store.addProject(name: "Website", parentID: work)
    let activity = store.insertActivity(
        start: day + 9 * hour, end: day + 10 * hour,
        sample: Sample(time: 0, bundleID: "com.apple.Safari", app: "Safari", title: "Pricing page",
                       url: "https://tickless.app/pricing"), projectID: nil)
    let tools = LocalTools(store: store, calendar: utc(), now: { Date(timeIntervalSince1970: day + 15 * hour) })
    return (store, tools, site, activity)
}

private func call(_ name: String, _ arguments: String) -> AssistantToolCall {
    AssistantToolCall(id: "c1", name: name, arguments: arguments)
}

@Suite struct LocalToolsTests {
    @Test func writingToolsAreOfferedOnlyWhenAllowed() {
        let reading = LocalTools.tools(allowWrites: false).map(\.name)
        #expect(!reading.contains("create_time_entry") && !reading.contains("assign_project"))
        #expect(reading.contains("get_summary"))
        #expect(LocalTools.tools(allowWrites: true).count == MCPServer.tools.count)
        #expect(LocalTools.writes("assign_project") && !LocalTools.writes("get_summary"))
        #expect(LocalTools.title("what_was_i_doing") == "What was I doing")
    }

    @Test func readingToolsRunAndWritingOnesAreRefused() throws {
        let (_, tools, _, _) = try fixture()
        let summary = tools.read(call("get_summary", #"{"from":"2026-03-10","to":"2026-03-10"}"#), hideDetails: false)
        #expect(!summary.isError)
        #expect(summary.text.contains("\"total\":\"1h 00m\"") || summary.text.contains("\"total_seconds\":3600"))
        let refused = tools.read(call("create_time_entry", "{}"), hideDetails: false)
        #expect(refused.isError)
    }

    @Test func hidingDetailsAppliesWhateverTheMCPSwitchSays() throws {
        let (_, tools, _, _) = try fixture()
        let arguments = #"{"query":"pricing","from":"2026-03-10","to":"2026-03-10"}"#
        let shown = tools.read(call("search_activities", arguments), hideDetails: false)
        #expect(shown.text.contains("\"count\":1"))
        let hidden = tools.read(call("search_activities", arguments), hideDetails: true)
        #expect(hidden.text.contains("\"count\":0"))
    }

    @Test func aProposedEntryChangesNothingUntilCommitted() throws {
        let (store, tools, site, _) = try fixture()
        let asked = call("create_time_entry", """
        {"start":"2026-03-10T15:00:00Z","end":"2026-03-10T15:30:00Z","title":"Design review","project":"Website"}
        """)
        let proposal = try tools.propose(asked).get()
        #expect(proposal.kind == .newEntry)
        #expect(proposal.headline == "Design review")
        #expect(proposal.projectID == site)
        #expect(proposal.fields.map(\.label) == ["Title", "When", "Project", "Billing"])
        #expect(store.entries(from: day, to: day + 86400).isEmpty)

        let done = tools.commit(proposal)
        #expect(!done.output.isError)
        #expect(store.entries(from: day, to: day + 86400).map(\.title) == ["Design review"])
        #expect(store.apply(done.change.reversed))
        #expect(store.entries(from: day, to: day + 86400).isEmpty)
    }

    @Test func aProposedFilingSaysHowMuchAndWhere() throws {
        let (store, tools, site, activity) = try fixture()
        let proposal = try tools.propose(call("assign_project", #"{"activity_ids":[\#(activity)],"project":"Website"}"#)).get()
        #expect(proposal.kind == .fileActivity)
        #expect(proposal.headline.hasPrefix("File 1h 00m on "))
        #expect(proposal.headline.hasSuffix("under Work ▸ Website"))
        #expect(proposal.detail == "1 activity in Safari. Rules will no longer move them.")
        #expect(store.activities(ids: [activity]).first?.projectID == nil)
        let done = tools.commit(proposal)
        #expect(store.activities(ids: [activity]).first?.projectID == site)
        #expect(store.apply(done.change.reversed))
        #expect(store.activities(ids: [activity]).first?.projectID == nil)
    }

    @Test func aBadProposalComesBackAsAToolError() throws {
        let (_, tools, _, _) = try fixture()
        let result = tools.propose(call("create_time_entry", #"{"start":"2026-03-10T15:00:00Z","end":"2026-03-10T14:00:00Z","title":"x"}"#))
        guard case .failure(let output) = result else {
            Issue.record("Expected a refusal")
            return
        }
        #expect(output.isError)
        #expect(output.text == "The entry has to end after it starts.")
    }
}
