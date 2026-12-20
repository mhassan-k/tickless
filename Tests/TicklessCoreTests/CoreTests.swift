import Foundation
import Testing
@testable import TicklessCore

private func utc() -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}

/// 2026-03-10 00:00:00 UTC
private let day: Double = 1_773_100_800

private func sample(_ t: Double, _ app: String, title: String = "", url: String = "") -> Sample {
    Sample(time: t, bundleID: "test." + app.lowercased(), app: app, title: title, url: url)
}

@Suite struct RulesTests {
    @Test func matchingIgnoresCaseAndAccents() {
        let engine = RulesEngine(rules: [Rule(id: 1, projectID: 7, field: .title, keyword: "café RÉSUMÉ", sort: 1)])
        #expect(engine.project(bundleID: "b", app: "Pages", title: "My Cafe Resume.pages", url: "", path: "") == 7)
        #expect(engine.project(bundleID: "b", app: "Pages", title: "Something else", url: "", path: "") == nil)
    }

    @Test func firstRuleWinsAndFieldsAreRespected() {
        let engine = RulesEngine(rules: [
            Rule(id: 2, projectID: 2, field: .any, keyword: "github", sort: 2),
            Rule(id: 1, projectID: 1, field: .url, keyword: "github.com/acme", sort: 1),
            Rule(id: 3, projectID: 3, field: .app, keyword: "com.apple.dt.Xcode", sort: 3),
        ])
        #expect(engine.project(bundleID: "b", app: "Safari", title: "", url: "https://github.com/acme/api", path: "") == 1)
        #expect(engine.project(bundleID: "b", app: "Safari", title: "GitHub", url: "https://example.com", path: "") == 2)
        #expect(engine.project(bundleID: "com.apple.dt.Xcode", app: "Xcode", title: "", url: "", path: "") == 3)
        // A URL rule must not fire on a title.
        #expect(RulesEngine(rules: [Rule(id: 1, projectID: 1, field: .url, keyword: "acme", sort: 1)])
            .project(bundleID: "b", app: "Notes", title: "acme notes", url: "", path: "") == nil)
    }

    @Test func blankKeywordsNeverMatch() {
        let engine = RulesEngine(rules: [Rule(id: 1, projectID: 1, field: .any, keyword: "   ", sort: 1)])
        #expect(engine.project(bundleID: "b", app: "Safari", title: "x", url: "", path: "") == nil)
    }
}

@Suite struct ExclusionTests {
    @Test func appDomainAndKeyword() {
        let matcher = ExclusionMatcher([
            Exclusion(id: 1, kind: .app, value: "1Password"),
            Exclusion(id: 2, kind: .domain, value: "www.MyBank.com"),
            Exclusion(id: 3, kind: .keyword, value: "payslip"),
        ])
        #expect(matcher.excludes(sample(0, "1Password")))
        #expect(matcher.excludes(sample(0, "Safari", url: "https://online.mybank.com/accounts")))
        #expect(matcher.excludes(sample(0, "Safari", url: "https://mybank.com")))
        #expect(!matcher.excludes(sample(0, "Safari", url: "https://notmybank.com")))
        #expect(matcher.excludes(sample(0, "Preview", title: "Payslip March.pdf")))
        #expect(!matcher.excludes(sample(0, "Preview", title: "Invoice.pdf")))
    }
}

@Suite struct RecorderTests {
    @Test func mergesSameWindowAndSplitsOnChange() throws {
        let store = try DataStore.inMemory()
        let rec = ActivityRecorder(store: store, engine: RulesEngine(rules: []), calendar: utc())
        let t = day + 9 * 3600
        #expect(rec.record(sample(t, "Xcode", title: "A.swift")))
        #expect(!rec.record(sample(t + 2, "Xcode", title: "A.swift")))
        #expect(!rec.record(sample(t + 4, "Xcode", title: "A.swift")))
        #expect(rec.record(sample(t + 6, "Safari", title: "Docs")))
        rec.record(sample(t + 8, "Safari", title: "Docs"))
        rec.close(at: t + 10)

        let rows = store.activities(from: day, to: day + 86400)
        #expect(rows.count == 2)
        #expect(rows[0].app == "Xcode" && rows[0].start == t && rows[0].end == t + 6)
        #expect(rows[1].app == "Safari" && rows[1].start == t + 6 && rows[1].end == t + 10)
        #expect(store.trackedSeconds(from: day, to: day + 86400) == 10)
    }

    @Test func aLongGapIsNotCounted() throws {
        let store = try DataStore.inMemory()
        let rec = ActivityRecorder(store: store, engine: RulesEngine(rules: []), calendar: utc())
        let t = day + 9 * 3600
        rec.record(sample(t, "Xcode"))
        rec.record(sample(t + 2, "Xcode"))
        // The Mac slept for an hour; same window still in front afterwards.
        #expect(rec.record(sample(t + 3600, "Xcode")))
        rec.record(sample(t + 3602, "Xcode"))
        rec.close()
        let rows = store.activities(from: day, to: day + 86400)
        #expect(rows.count == 2)
        #expect(rows.map(\.duration) == [2, 2])
    }

    @Test func goingIdleTrimsBackToLastInput() throws {
        let store = try DataStore.inMemory()
        let rec = ActivityRecorder(store: store, engine: RulesEngine(rules: []), calendar: utc())
        let t = day + 9 * 3600
        for i in stride(from: 0.0, through: 60, by: 2) { rec.record(sample(t + i, "Xcode")) }
        rec.record(sample(t + 62, "Music", title: "Next track"))  // changed on its own while away
        rec.record(sample(t + 64, "Music", title: "Next track"))
        rec.goIdle(lastActive: t + 20)
        let rows = store.activities(from: day, to: day + 86400)
        #expect(rows.count == 1)
        #expect(rows[0].end == t + 20)
    }

    @Test func rowsNeverSpanMidnight() throws {
        let store = try DataStore.inMemory()
        let rec = ActivityRecorder(store: store, engine: RulesEngine(rules: []), calendar: utc())
        let midnight = day + 86400
        rec.record(sample(midnight - 3, "Xcode"))
        rec.record(sample(midnight - 1, "Xcode"))
        rec.record(sample(midnight + 1, "Xcode"))
        rec.record(sample(midnight + 3, "Xcode"))
        rec.close()
        let rows = store.activities(from: day, to: midnight + 86400)
        #expect(rows.count == 2)
        #expect(rows[0].end == midnight && rows[1].start == midnight)
        #expect(rows.map(\.duration).reduce(0, +) == 6)
    }

    @Test func rulesFileNewActivityAndReapplyRespectsManualChoices() throws {
        let store = try DataStore.inMemory()
        let dev = store.addProject(name: "Dev")
        let other = store.addProject(name: "Other")
        store.addRule(projectID: dev, field: .app, keyword: "xcode")
        let rec = ActivityRecorder(store: store, engine: RulesEngine(rules: store.rules()), calendar: utc())
        let t = day + 3600
        rec.record(sample(t, "Xcode"))
        rec.record(sample(t + 10, "Safari", title: "News"))
        rec.record(sample(t + 20, "Notes", title: "Shopping"))
        rec.close(at: t + 30)

        var rows = store.activities(from: day, to: day + 86400)
        #expect(rows.map(\.projectID) == [dev, nil, nil])

        store.assign(activityIDs: [rows[2].id], to: other)
        store.addRule(projectID: dev, field: .title, keyword: "news")
        store.addRule(projectID: dev, field: .title, keyword: "shopping")
        #expect(store.reapplyRules() == 1)
        rows = store.activities(from: day, to: day + 86400)
        #expect(rows.map(\.projectID) == [dev, dev, other])

        // Deleting a project hands its activity back to the rules.
        store.deleteProject(id: other)
        rows = store.activities(from: day, to: day + 86400)
        #expect(rows.map(\.projectID) == [dev, dev, dev])
        #expect(rows.allSatisfy { !$0.manual })
    }
}

@Suite struct TimelineTests {
    private func activity(_ id: Int64, _ start: Double, _ end: Double, project: Int64? = nil, app: String = "App") -> Activity {
        Activity(id: id, start: start, end: end, bundleID: "b", app: app, title: "", url: "", path: "", projectID: project, manual: false)
    }

    @Test func entriesOverrideOverlappingActivity() {
        let acts = [activity(1, 0, 100, project: 1), activity(2, 100, 200, project: 2)]
        let entry = TimeEntry(id: 1, start: 50, end: 150, projectID: 9, title: "Meeting", notes: "", billing: .billable)
        let segs = Timeline.segments(activities: acts, entries: [entry], from: 0, to: 200)
        #expect(segs.count == 3)
        #expect(segs.map(\.duration).reduce(0, +) == 200)
        #expect(segs.first { $0.isEntry }?.duration == 100)
        #expect(segs.filter { !$0.isEntry }.map { [$0.start, $0.end] } == [[0, 50], [150, 200]])
    }

    @Test func anEntryInTheMiddleSplitsOneActivity() {
        let segs = Timeline.segments(
            activities: [activity(1, 0, 100)],
            entries: [TimeEntry(id: 1, start: 40, end: 60, projectID: nil, title: "", notes: "", billing: .undetermined)],
            from: 0, to: 100)
        #expect(segs.filter { !$0.isEntry }.map { [$0.start, $0.end] } == [[0, 40], [60, 100]])
    }

    @Test func rangesClip() {
        let segs = Timeline.segments(activities: [activity(1, 0, 100)], entries: [], from: 30, to: 70)
        #expect(segs.count == 1 && segs[0].start == 30 && segs[0].end == 70)
    }

    @Test func blocksAbsorbShortDetoursAndSplitOnBreaks() {
        let acts = [
            activity(1, 0, 600, project: 1),
            activity(2, 600, 630, project: 2),      // 30 s peek at something else
            activity(3, 630, 1200, project: 1),
            activity(4, 1200, 1800, project: 2),    // a real switch
            activity(5, 3000, 3300, project: 2),    // after a 20 min break
        ]
        let segs = Timeline.segments(activities: acts, entries: [], from: 0, to: 4000)
        let blocks = Timeline.blocks(from: segs)
        #expect(blocks.count == 3)
        #expect(blocks[0].projectID == 1 && blocks[0].start == 0 && blocks[0].end == 1200)
        #expect(blocks[0].active == 1200)
        #expect(blocks[1].projectID == 2 && blocks[1].start == 1200 && blocks[1].end == 1800)
        #expect(blocks[2].start == 3000)
    }

    @Test func reportTotalsRollUpAndScore() {
        let tree = ProjectTree([
            Project(id: 1, parentID: nil, name: "Work", colorIndex: 0, productivity: 1, hourlyRate: 100, sort: 1),
            Project(id: 2, parentID: 1, name: "Dev", colorIndex: 1, productivity: 1, hourlyRate: 0, sort: 2),
            Project(id: 3, parentID: nil, name: "Fun", colorIndex: 2, productivity: 0, hourlyRate: 0, sort: 3),
        ])
        let acts = [
            activity(1, day + 3600, day + 7200, project: 2, app: "Xcode"),
            activity(2, day + 7200, day + 9000, project: 3, app: "Safari"),
            activity(3, day + 9000, day + 9900, project: nil, app: "Finder"),
        ]
        // An entry across midnight: one hour on each side.
        let entry = TimeEntry(id: 1, start: day + 82800, end: day + 90000, projectID: 1, title: "Late call", notes: "", billing: .billable)
        let segs = Timeline.segments(activities: acts, entries: [entry], from: day, to: day + 2 * 86400)
        let report = Report.build(segments: segs, tree: tree, from: day, to: day + 2 * 86400, calendar: utc())

        #expect(report.total == 13500.0)
        #expect(report.byProject[2] == 3600)
        #expect(report.byProject[nil] == 900)
        #expect(report.rolledUp(tree)[1] == 10800.0)
        #expect(report.days.count == 2)
        #expect(report.days[0].byRoot[1] == 7200.0)
        #expect(report.days[1].byRoot[1] == 3600)
        #expect(report.byApp.first?.app == "Xcode")
        // Productive 10800 s, distracting 1800 s, unassigned ignored.
        #expect(abs((report.productivity ?? 0) - 10800.0 / 12600.0) < 1e-9)
        #expect(tree.effectiveRate(2) == 100)
        #expect(tree.path(2) == "Work ▸ Dev")
    }
}

@Suite struct BillingAndExportTests {
    @Test func roundingGoesUpToTheIncrement() {
        #expect(Billing.rounded(60, incrementMinutes: 15) == 900)
        #expect(Billing.rounded(900, incrementMinutes: 15) == 900)
        #expect(Billing.rounded(901, incrementMinutes: 15) == 1800)
        #expect(Billing.rounded(1234, incrementMinutes: 0) == 1234)
        #expect(Billing.rounded(360, incrementMinutes: 6) == 360)
        #expect(Billing.amount(seconds: 5400, hourlyRate: 120) == 180)
    }

    @Test func notBillableEntriesAreWorthNothing() {
        let tree = ProjectTree([Project(id: 1, parentID: nil, name: "Work", colorIndex: 0, productivity: 1, hourlyRate: 100, sort: 1)])
        let billable = TimeEntry(id: 1, start: 0, end: 2400, projectID: 1, title: "", notes: "", billing: .billable)
        var free = billable
        free.billing = .notBillable
        #expect(Billing.amount(for: billable, tree: tree, roundingMinutes: 0) == 66.67)
        #expect(Billing.amount(for: billable, tree: tree, roundingMinutes: 60) == 100)
        #expect(Billing.amount(for: free, tree: tree, roundingMinutes: 60) == 0)
    }

    @Test func csvEscapesAndNeutralisesFormulas() {
        #expect(CSV.field("plain") == "plain")
        #expect(CSV.field("a,b") == "\"a,b\"")
        #expect(CSV.field("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(CSV.field("=HYPERLINK(\"http://x\")") == "\"'=HYPERLINK(\"\"http://x\"\")\"")
        #expect(CSV.field("-12", text: false) == "-12")
    }

    @Test func billingStatusRoundTripsThroughTheStore() throws {
        let store = try DataStore.inMemory()
        let a = store.addEntry(start: day, end: day + 3600, projectID: nil, title: "A")
        let b = store.addEntry(start: day + 3600, end: day + 7200, projectID: nil, title: "B", billing: .billable)
        store.setBilling(.billed, entryIDs: [a, b])
        #expect(store.entries(from: day, to: day + 86400).map(\.billing) == [.billed, .billed])
        store.setBilling(.paid, entryIDs: [b])
        #expect(store.entries(from: day, to: day + 86400).map(\.billing) == [.billed, .paid])
        store.deleteEntries(ids: [a])
        #expect(store.entries(from: day, to: day + 86400).count == 1)
    }

    @Test func aFreshStoreIsSeededAndSettingsPersist() throws {
        let store = try DataStore(path: ":memory:")
        #expect(store.projects().count >= 4)
        #expect(!store.rules().isEmpty)
        #expect(store.setting("idle") == nil)
        store.setSetting("idle", "5")
        store.setSetting("idle", "7")
        #expect(store.setting("idle") == "7")
    }

    @Test func durationsFormat() {
        #expect(Format.duration(45) == "45s")
        #expect(Format.duration(125) == "2m")
        #expect(Format.duration(7500) == "2h 05m")
    }
}

@Suite struct InsightsTests {
    private func activity(_ id: Int64, _ start: Double, _ end: Double, app: String, title: String = "",
                          url: String = "", path: String = "", project: Int64? = nil) -> Activity {
        Activity(id: id, start: start, end: end, bundleID: "test." + app.lowercased(), app: app,
                 title: title, url: url, path: path, projectID: project, manual: false)
    }

    @Test func titlesLoseSpinnersCountersAndAppNames() {
        #expect(TitleCleaner.clean("✳ Website checks - Claude Code", app: "Claude") == "Website checks - Claude Code")
        #expect(TitleCleaner.clean("⠂ Website checks - Claude Code", app: "Claude") == "Website checks - Claude Code")
        #expect(TitleCleaner.clean("(12) Inbox - Mail", app: "Mail") == "Inbox")
        #expect(TitleCleaner.clean("● notes.md — Editor", app: "Editor") == "notes.md")
        #expect(TitleCleaner.clean("Pull requests - Google Chrome - Work", app: "Google Chrome") == "Pull requests")
        #expect(TitleCleaner.clean("Docs — Mozilla Firefox", app: "Firefox") == "Docs")
        // A title that is only the app name, and ordinary words in brackets, are left alone.
        #expect(TitleCleaner.clean("Slack", app: "Slack") == "Slack")
        #expect(TitleCleaner.clean("(draft) Plan", app: "Notes") == "(draft) Plan")
        #expect(TitleCleaner.clean("C++ primer", app: "Books") == "C++ primer")
    }

    @Test func breakdownGroupsByWebsiteWindowAndKeyword() {
        let rows = [
            activity(1, day, day + 600, app: "Chrome", title: "Pull requests", url: "https://www.github.com/acme/api", project: 1),
            activity(2, day + 600, day + 900, app: "Chrome", title: "Issues", url: "https://github.com/acme/api/issues", project: 2),
            activity(3, day + 900, day + 1000, app: "Chrome", title: "Inbox", url: "https://mail.example.com/"),
            activity(4, day + 1000, day + 1300, app: "Editor", title: "Lakehouse plan", path: "/Users/x/docs/plan.md"),
            activity(5, day + 1300, day + 1400, app: "Finder"),
        ]
        let b = Breakdown.build(activities: rows, from: day, to: day + 1350)
        #expect(b.total == 1350)
        #expect(b.websites.map(\.label) == ["github.com", "mail.example.com"])
        #expect(b.websites[0].seconds == 900)
        #expect(b.websites[0].variety.count == 2)
        #expect(b.websites[0].projects == [1, 2])
        #expect(b.apps.first?.label == "Chrome")
        // Browser tabs are not repeated under windows; the clipped Finder row has no title to list.
        #expect(b.windows.map(\.label) == ["Lakehouse plan"])
        let words = Dictionary(uniqueKeysWithValues: b.keywords.map { ($0.label, $0.seconds) })
        #expect(words["github"] == 900)
        #expect(words["lakehouse"] == 300)
        #expect(words["plan"] == 300)
        #expect(words["com"] == nil)
    }

    @Test func patternSplitsTimeAcrossHoursAndWeekdays() {
        let tree = ProjectTree([Project(id: 1, parentID: nil, name: "Work", colorIndex: 0, productivity: 1, hourlyRate: 0, sort: 1)])
        // 2026-03-10 is a Tuesday. 09:30–11:15 UTC, then 23:30 to 00:30 the next day.
        let segments = Timeline.segments(activities: [
            activity(1, day + 9.5 * 3600, day + 11.25 * 3600, app: "Editor", project: 1),
            activity(2, day + 23.5 * 3600, day + 24.5 * 3600, app: "Chrome"),
        ], entries: [], from: day, to: day + 2 * 86400)
        let pattern = DayPattern.build(segments: segments, tree: tree, calendar: utc())
        #expect(pattern.hours[9].total == 1800)
        #expect(pattern.hours[10].total == 3600)
        #expect(pattern.hours[11].total == 900)
        #expect(pattern.hours[23].total == 1800)
        #expect(pattern.hours[0].total == 1800)
        #expect(pattern.hours[10].productivity == 1)
        #expect(pattern.hours[23].productivity == nil)
        #expect(pattern.weekdays[2].total == 6300 + 1800)
        #expect(pattern.weekdays[3].total == 1800)
        #expect(pattern.busiestHour == 10)
    }
}

@Suite struct SummaryInputTests {
    private func activity(_ id: Int64, _ start: Double, _ minutes: Double, _ app: String, title: String = "",
                          url: String = "", path: String = "", project: Int64? = nil) -> Activity {
        Activity(id: id, start: start, end: start + minutes * 60, bundleID: "test." + app, app: app,
                 title: title, url: url, path: path, projectID: project, manual: false)
    }

    private var tree: ProjectTree {
        ProjectTree([
            Project(id: 1, parentID: nil, name: "Work", colorIndex: 0, productivity: 0.5, hourlyRate: 0, sort: 1),
            Project(id: 2, parentID: 1, name: "Development", colorIndex: 1, productivity: 0.9, hourlyRate: 0, sort: 2),
        ])
    }

    @Test func groupsRowsAndCutsAddressesAndPaths() {
        let h = 3600.0
        let input = SummaryInput.build(
            activities: [
                activity(1, day + 9 * h, 50, "Safari", title: "Pull request 42", url: "https://github.com/acme/app/pull/42?token=secret", project: 2),
                activity(2, day + 10 * h, 25, "Safari", title: "Issue 7", url: "https://github.com/acme/app/issues/7", project: 2),
                activity(3, day + 11 * h, 30, "Xcode", path: "/Users/someone/private/Tracker.swift", project: 2),
                activity(4, day + 12 * h, 0.5, "Finder", title: "Downloads"),
                activity(5, day + 13 * h, 10, "Notes", title: "Line one\nLine two"),
            ],
            entries: [TimeEntry(id: 1, start: day + 14 * h, end: day + 14.5 * h, projectID: 2, title: "Standup",
                                notes: "private note", billing: .billable)],
            tree: tree, from: day, to: day + 24 * h, calendar: utc())

        #expect(input.total == 145.5 * 60)
        #expect(!input.isEmpty)
        // Both GitHub tabs fold into one row for the site.
        #expect(input.rows.first == SummaryInput.Row(seconds: 75 * 60, project: "Development", app: "Safari", what: "github.com"))
        #expect(input.rows.map(\.what) == ["github.com", "Standup", "Tracker.swift", "Line one\nLine two"])
        #expect(input.otherSeconds == 30)
        #expect(input.byProject.first?.project == "Work ▸ Development")
        let development = input.byProject.first?.seconds ?? 0
        #expect(abs(development - 8100) < 0.001, "off by \(development - 8100)")

        let text = input.text
        #expect(text.hasPrefix("Period: Tuesday 10 March 2026\nTracked: 2h 25m\n\nBy project\n2h 15m  Work ▸ Development"))
        #expect(text.contains("75 | Development | Safari | github.com"))
        #expect(text.contains("30 | Development | Time entry | Standup"))
        #expect(text.contains("30 | Development | Xcode | Tracker.swift"))
        #expect(text.contains("| Notes | Line one Line two"))
        // Nothing beyond the site, the file name and the entry's title leaves the table.
        for secret in ["secret", "pull/42", "/Users/someone", "private note", "Pull request", "Downloads"] {
            #expect(!text.contains(secret), "\(secret) should not be in the table")
        }
    }

    @Test func keepsTheLongestRowsAndCountsTheRest() {
        let activities = (0..<10).map { i in
            activity(Int64(i), day + Double(i) * 3600, Double(10 + i), "App\(i)", title: "Doc \(i)")
        }
        let input = SummaryInput.build(activities: activities, entries: [], tree: tree, from: day, to: day + 86400,
                                       calendar: utc(), limit: 3)
        #expect(input.rows.map(\.app) == ["App9", "App8", "App7"])
        #expect(input.otherSeconds == (10 + 11 + 12 + 13 + 14 + 15 + 16) * 60)
        #expect(input.text.hasSuffix("91 | other short activity"))
    }

    @Test func aRangeOfDaysNamesBothEndsAndAnEmptyOneSaysSo() {
        let week = SummaryInput.build(activities: [], entries: [], tree: tree, from: day, to: day + 7 * 86400, calendar: utc())
        #expect(week.isEmpty)
        #expect(week.text.hasPrefix("Period: Tuesday 10 March 2026 to Monday 16 March 2026\nTracked: 0s"))
        #expect(SummaryInput.oneLine(String(repeating: "x", count: 200)).count == 120)
        #expect(SummaryInput.subject(of: activity(1, day, 1, "Preview")) == "")
    }

    @Test func summariesAreStoredPerPeriod() throws {
        let store = try DataStore.inMemory()
        #expect(store.summary(from: day, to: day + 86400) == nil)
        let written = StoredSummary(text: "Mostly development.", engine: "claude", model: "claude-opus-5-5", createdAt: day + 100)
        store.saveSummary(written, from: day, to: day + 86400)
        #expect(store.summary(from: day, to: day + 86400) == written)
        #expect(store.summary(from: day, to: day + 2 * 86400) == nil)
        store.setSetting(StoredSummary.key(from: day, to: day + 86400), "not json")
        #expect(store.summary(from: day, to: day + 86400) == nil)
    }
}

@Suite struct ClaudeMessagesTests {
    private func body(_ model: ClaudeModel) -> [String: Any] {
        let data = ClaudeMessages.requestBody(model: model, instructions: "Be brief.", table: "Tracked: 1h")
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    @Test func theRequestCarriesOnlyWhatTheAPIAccepts() {
        let request = body(.opus)
        #expect(request["model"] as? String == "claude-opus-5-5")
        #expect(request["max_tokens"] as? Int == 16000)
        #expect(request["system"] as? String == "Be brief.")
        let messages = request["messages"] as? [[String: Any]]
        #expect(messages?.count == 1)
        #expect(messages?.first?["role"] as? String == "user")
        #expect(messages?.first?["content"] as? String == "Tracked: 1h")
        #expect((request["output_config"] as? [String: Any])?["effort"] as? String == "low")
        #expect(request["fallbacks"] as? String == "default")
        // This API version rejects sampling settings, and thinking cannot be configured on Opus 5.5.
        for refused in ["temperature", "top_p", "top_k", "thinking"] { #expect(request[refused] == nil) }
        #expect(Set(request.keys) == ["model", "max_tokens", "system", "messages", "output_config", "fallbacks"])
    }

    @Test func fallbacksAreOnlyAskedForWhereTheyExist() {
        #expect(ClaudeModel.standard == .opus)
        #expect(body(.sonnet)["fallbacks"] as? String == "default")
        #expect(body(.haiku)["fallbacks"] == nil)
        #expect(ClaudeMessages.headers(model: .opus)["anthropic-beta"] == "server-side-fallback-2026-07-01")
        #expect(ClaudeMessages.headers(model: .haiku)["anthropic-beta"] == nil)
        #expect(ClaudeMessages.headers(model: .haiku)["anthropic-version"] == "2026-10-21")
        #expect(ClaudeMessages.endpoint.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(ClaudeModel.allCases.map(\.label).count == 3)
        #expect(SummaryEngineKind.allCases.map(\.label).count == 3)
    }

    private func parse(_ status: Int, _ json: String) -> Result<String, SummaryFailure> {
        ClaudeMessages.parse(status: status, data: Data(json.utf8))
    }

    @Test func readsTheTextBlocksOfAReply() {
        let reply = parse(200, #"{"stop_reason":"end_turn","content":[{"type":"thinking","thinking":""},{"type":"text","text":" Mostly development. "},{"type":"text","text":"Then mail."}]}"#)
        #expect(reply == .success("Mostly development. \nThen mail."))
    }

    @Test func aDeclinedCutOffOrEmptyReplyIsAFailure() {
        func message(_ json: String) -> String {
            if case .failure(let failure) = parse(200, json) { return failure.message }
            return ""
        }
        #expect(message(#"{"stop_reason":"refusal","content":[{"type":"text","text":"partial"}]}"#).contains("declined"))
        #expect(message(#"{"stop_reason":"max_tokens","content":[{"type":"text","text":"partial"}]}"#).contains("cut off"))
        #expect(message(#"{"stop_reason":"end_turn","content":[]}"#).contains("empty"))
        #expect(message("<html>").contains("could not be read"))
    }

    @Test func httpErrorsBecomePlainSentences() {
        func message(_ status: Int, _ json: String = "{}") -> String {
            if case .failure(let failure) = parse(status, json) { return failure.description }
            return ""
        }
        // The API's own wording for a bad key is left out: it can echo part of the key.
        #expect(message(401, #"{"error":{"type":"authentication_error","message":"invalid x-api-key"}}"#)
            == "Claude did not accept the API key. Check it in Privacy & Settings.")
        #expect(message(429, #"{"error":{"message":"Rate limited."}}"#).hasSuffix("\nRate limited."))
        #expect(message(403).contains("not allowed"))
        #expect(message(404).contains("does not know that model"))
        #expect(message(413).contains("too long"))
        #expect(message(529).contains("busy"))
        #expect(message(418).contains("(418)"))
    }
}

@Suite struct IntegrationSettingsTests {
    @Test func connectionSnippetsQuoteThePath() {
        #expect(MCPSettings.claudeCodeCommand(executable: "/Applications/Tickless.app/Contents/MacOS/tickless-mcp")
            == "claude mcp add tickless -- /Applications/Tickless.app/Contents/MacOS/tickless-mcp")
        #expect(MCPSettings.claudeCodeCommand(executable: "/Users/a b/it's/tickless-mcp")
            == "claude mcp add tickless -- '/Users/a b/it'\\''s/tickless-mcp'")
        let config = MCPSettings.claudeDesktopConfig(executable: "/Apps/My \"Tools\"/tickless-mcp")
        let parsed = (try? JSONSerialization.jsonObject(with: Data(config.utf8))) as? [String: [String: [String: String]]]
        #expect(parsed?["mcpServers"]?["tickless"]?["command"] == "/Apps/My \"Tools\"/tickless-mcp")
        #expect(!config.contains("\\/"))
    }

    @Test func theDatabasePathCanBeOverridden() {
        let url = DataStore.defaultURL
        if let override = ProcessInfo.processInfo.environment["TICKLESS_DB"], !override.isEmpty {
            #expect(url.path == override)
        } else {
            #expect(url.path.hasSuffix("/Tickless/tickless.sqlite"))
        }
    }
}
