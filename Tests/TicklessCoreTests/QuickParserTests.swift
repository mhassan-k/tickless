import Foundation
import Testing
@testable import TicklessCore

/// 2026-03-10 00:00:00 UTC, a Tuesday.
private let day: Double = 1_773_100_800
private let acme: Int64 = 1, workSite: Int64 = 3, clientSite: Int64 = 5

private func project(_ id: Int64, _ name: String, in parent: Int64? = nil) -> Project {
    Project(id: id, parentID: parent, name: name, colorIndex: 0, productivity: 0.5, hourlyRate: 0, sort: Int(id))
}

private let kickoff = TimeEntry(id: 9, start: day - 14 * 3600, end: day - 13 * 3600, projectID: nil, title: "Kickoff",
                                notes: "n", billing: .undetermined)

private func parser(last: TimeEntry? = kickoff, projects: [Project]? = nil) -> QuickParser {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let tree = ProjectTree(projects ?? [project(acme, "Acme"), project(2, "Work"), project(workSite, "Website", in: 2),
                                        project(4, "Client"), project(clientSite, "Website", in: 4)])
    return QuickParser(tree: tree, lastEntry: last, calendar: utc, now: Date(timeIntervalSince1970: day + 15.5 * 3600))
}

@Suite struct QuickParserTests {
    private static func new(_ title: String, _ project: Int64?, _ from: Double = 14, _ to: Double = 15,
                            _ billing: BillingStatus = .undetermined) -> TimeEntry {
        TimeEntry(id: 0, start: day + from * 3600, end: day + to * 3600, projectID: project, title: title, notes: "", billing: billing)
    }

    @Test(arguments: [
        ("Acme call 2-3pm billable", new("Acme call", acme, 14, 15, .billable)),
        ("call for Acme 2-3pm", new("call", acme)),
        ("acme 30m not billable", new("Acme", acme, 15, 15.5, .notBillable)),
        ("fix header on client website 2-3pm", new("fix header", clientSite)),
        ("Acmeville trip 2-3pm", new("Acmeville trip", nil)),
        ("paid ads review 2-3pm", new("paid ads review", nil)),
        ("Hosting invoice 2-3pm paid", new("Hosting invoice", nil, 14, 15, .paid)),
        ("2-3pm", new("", nil)),
        ("مكالمة لـ Acme من 2 إلى 3", new("مكالمة", acme)),
    ])
    func addsAnEntry(_ line: String, _ entry: TimeEntry) {
        #expect(parser().read(line) == .ready(.add(entry)))
    }

    @Test func asksWhichProjectWhenTwoShareAName() {
        let command = QuickCommand.add(Self.new("Website", nil))
        #expect(parser().read("Website 2-3pm") == .whichProject(command, choices: [workSite, clientSite]))
        #expect(command.filed(under: clientSite) == .add(Self.new("Website", clientSite)))
    }

    private static func edited(_ edit: (inout TimeEntry) -> Void) -> TimeEntry {
        var entry = kickoff
        edit(&entry)
        return entry
    }

    /// Kickoff ran yesterday, 10:00 to 11:00, so a time without a day means yesterday.
    @Test(arguments: [
        ("make the last entry 30 minutes", edited { $0.end = $0.start + 1800 }),
        ("make it 2-3pm", edited { $0.start = day - 10 * 3600; $0.end = day - 9 * 3600 }),
        ("move it to 2-3pm", edited { $0.start = day - 10 * 3600; $0.end = day - 9 * 3600 }),
        ("move it to Acme", edited { $0.projectID = acme }),
        ("Move it to Acme.", edited { $0.projectID = acme }),
        ("rename it to Design review", edited { $0.title = "Design review" }),
        ("mark it billed", edited { $0.billing = .billed }),
        ("mark it as not billable", edited { $0.billing = .notBillable }),
        ("اجعل آخر إدخال ٣٠ دقيقة", edited { $0.end = $0.start + 1800 }),
        ("انقله إلى Acme", edited { $0.projectID = acme }),
        ("سمّه مراجعة التصميم", edited { $0.title = "مراجعة التصميم" }),
        ("علّمه قابل للفوترة", edited { $0.billing = .billable }),
    ])
    func changesTheLastEntry(_ line: String, _ entry: TimeEntry) {
        #expect(parser().read(line) == .ready(.change(from: kickoff, to: entry)))
    }

    @Test(arguments: ["delete it", "Delete the last entry", "احذفه", "احذف آخر إدخال"])
    func deletesTheLastEntry(_ line: String) {
        #expect(parser().read(line) == .ready(.delete(kickoff)))
        #expect(parser(last: nil).read(line) == .noLastEntry)
    }

    @Test(arguments: [
        ("start focus", QuickCommand.startFocus), ("ابدأ التركيز", .startFocus),
        ("pause tracking", .setPaused(true)), ("أوقف التتبع", .setPaused(true)),
        ("Resume tracking.", .setPaused(false)), ("استأنف التتبع", .setPaused(false)),
    ])
    func runsACommand(_ line: String, _ command: QuickCommand) {
        #expect(parser().read(line) == .ready(command))
    }

    @Test(arguments: ["where did my week go?", "what did I do 2-3pm?", "ماذا فعلت أمس؟", "Acme call", "start focus 25m", "make it nice"])
    func leavesTheRest(_ line: String) {
        #expect(parser().read(line) == .unknown)
    }

    @Test func saysWhatIsWrong() {
        #expect(parser().read("  ") == .empty)
        #expect(parser().read("call 3pm-3pm") == .badTime)
        #expect(parser().read("move it to Zebra") == .noProject("Zebra"))
        #expect(parser().read("move it to Website") == .whichProject(.change(from: kickoff, to: kickoff), choices: [workSite, clientSite]))
    }

    @Test func isQuickWithManyProjects() {
        let parser = parser(projects: (1...500).map { project(Int64($0), "Client number \($0)") })
        let took = ContinuousClock().measure {
            for _ in 0..<100 { _ = parser.read("Client number 250 call 2-3pm billable") }
        }
        #expect(took < .seconds(1))
    }
}
