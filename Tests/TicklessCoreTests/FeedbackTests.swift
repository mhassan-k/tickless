import Foundation
import Testing
@testable import TicklessCore

/// 2026-03-10 12:00:00 UTC: noon, so a day never changes under any time zone a few hours away.
private let noon: Double = 1_773_144_000

private func context(crash: Double? = nil) -> FeedbackContext {
    FeedbackContext(appVersion: "0.2.0", macOS: "15.2", architecture: "Apple silicon", paused: false,
                    idleMinutes: 3, countMediaAsActive: true, opensAtLogin: true, accessibilityGranted: true,
                    browsers: ["Safari reading addresses"],
                    screens: [(id: "day", label: "Timeline"), (id: "reports", label: "Reports")],
                    lastCrash: crash)
}

private func query(_ url: URL, _ name: String) -> String? {
    URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
}

@Suite struct UsageSummaryTests {
    @Test func countsSetUpAndUseWithoutRecordedText() throws {
        let store = try DataStore.inMemory()
        let work = store.addProject(name: "Secret client")
        store.addRule(projectID: work, field: .title, keyword: "confidential")
        store.addExclusion(kind: .domain, value: "mybank.com")
        let sample = Sample(time: noon, bundleID: "b", app: "Notes", title: "Private plans", url: "https://example.com")
        let a = store.insertActivity(start: noon - 2 * 86400, end: noon - 2 * 86400 + 60, sample: sample, projectID: nil)
        _ = store.insertActivity(start: noon - 2 * 86400 + 120, end: noon - 2 * 86400 + 180, sample: sample, projectID: nil)
        _ = store.insertActivity(start: noon - 3600, end: noon - 3000, sample: sample, projectID: nil)
        // Older than 30 days: counted as the first use, not as a recent day.
        _ = store.insertActivity(start: noon - 40 * 86400, end: noon - 40 * 86400 + 60, sample: sample, projectID: nil)
        store.assign(activityIDs: [a], to: work)
        store.addEntry(start: noon, end: noon + 60, projectID: work, title: "Call")
        store.addEntry(start: noon, end: noon + 60, projectID: work, title: "Invoice", billing: .billable)
        store.noteScreenOpened("day")
        store.noteScreenOpened("day")
        store.noteScreenOpened("reports")

        let u = store.usageSummary(now: noon)
        #expect(u.projects == 1)
        #expect(u.rules == 1)
        #expect(u.exclusions == 1)
        #expect(u.activities == 4)
        #expect(u.filedByHand == 1)
        #expect(u.entries == 2)
        #expect(u.entriesWithBilling == 1)
        #expect(u.daysTrackedLast30 == 2)
        #expect(u.firstTracked == noon - 40 * 86400)
        #expect(u.screensOpened == ["day": 2, "reports": 1])

        // Nothing typed or recorded reaches the report.
        let report = FeedbackReport(kind: .idea, message: "Hello", context: context(), usage: u, now: noon)
        for secret in ["Secret client", "confidential", "mybank", "Private plans", "example.com", "Notes", "Call", "Invoice"] {
            #expect(!report.detailsText.contains(secret))
            #expect(!report.body.contains(secret))
        }
    }

    @Test func emptyStoreGivesZeros() throws {
        let u = try DataStore.inMemory().usageSummary(now: noon)
        #expect(u == UsageSummary())
        #expect(u.firstTracked == nil)
    }

    @Test func screenCountsSurviveErasingActivity() throws {
        let store = try DataStore.inMemory()
        store.noteScreenOpened("billing")
        store.eraseRecordedData()
        #expect(store.usageSummary(now: noon).screensOpened == ["billing": 1])
    }
}

@Suite struct FeedbackReportTests {
    private var usage: UsageSummary {
        var u = UsageSummary()
        u.projects = 6
        u.rules = 1
        u.activities = 120
        u.filedByHand = 4
        u.entries = 3
        u.daysTrackedLast30 = 9
        u.firstTracked = noon - 13.5 * 86400
        u.screensOpened = ["day": 12]
        return u
    }

    @Test func detailsReadAsPlainLines() {
        let text = FeedbackReport(kind: .problem, message: "x", context: context(), usage: usage, now: noon).detailsText
        #expect(text.contains("Tickless 0.2.0 · macOS 15.2 · Apple silicon"))
        #expect(text.contains("Tracking: on · idle after 3 min · video and calls count · opens at login"))
        #expect(text.contains("Window titles: allowed"))
        #expect(text.contains("Browsers: Safari reading addresses"))
        #expect(text.contains("Set up: 6 projects, 1 rule, 0 never-track items"))
        #expect(text.contains("Used: 14 days since the first recorded activity, tracked on 9 of the last 30 days"))
        #expect(text.contains("Activity: 120 blocks, 4 filed by hand"))
        #expect(text.contains("Time entries: 3, 0 with a billing status"))
        #expect(text.contains("Screens opened: Timeline 12, Reports 0"))
        #expect(text.contains("Last unexpected quit: none in the last 30 days"))
    }

    @Test func detailsNameARecentCrash() {
        let text = FeedbackReport(kind: .problem, message: "x", context: context(crash: noon), usage: usage).detailsText
        #expect(text.range(of: #"Last unexpected quit: \d{4}-\d{2}-\d{2}"#, options: .regularExpression) != nil)
    }

    @Test func titleComesFromTheFirstLine() {
        func title(_ message: String, _ kind: FeedbackKind = .idea) -> String {
            FeedbackReport(kind: kind, message: message, context: context(), usage: usage).title
        }
        #expect(title("  Add a weekly summary\nIt would help on Fridays.") == "Add a weekly summary")
        #expect(title("   \n  ", .problem) == "Problem report")
        let long = title(String(repeating: "a", count: 100))
        #expect(long.count == 72)
        #expect(long.hasSuffix("…"))
    }

    @Test func detailsAreLeftOutWhenTurnedOff() {
        var report = FeedbackReport(kind: .idea, message: "Hi", context: context(), usage: usage)
        #expect(report.body.contains("Screens opened"))
        report.includeDetails = false
        #expect(report.body == "Hi")
        #expect(report.plainText == "Hi\n\nHi")
    }

    @Test func nothingToSendUntilSomethingIsWritten() {
        #expect(!FeedbackReport(kind: .idea, message: " \n ", context: context(), usage: usage).canSend)
        #expect(FeedbackReport(kind: .idea, message: "Hi", context: context(), usage: usage).canSend)
    }

    @Test func issueLinkCarriesTitleBodyAndLabel() {
        let message = "Totals are off by 1+1 & = # %20 ✓"
        let report = FeedbackReport(kind: .problem, message: message, context: context(), usage: usage)
        let (url, truncated) = report.issueURL()
        #expect(!truncated)
        #expect(url.absoluteString.hasPrefix("https://github.com/mhassan-k/tickless/issues/new?"))
        #expect(query(url, "title") == message)
        #expect(query(url, "body") == report.body)
        #expect(query(url, "labels") == "bug")
        // A plus sign must survive: GitHub would read a bare + as a space.
        #expect(url.absoluteString.contains("1%2B1"))
    }

    @Test func longMessagesAreCutToFitALink() {
        let message = String(repeating: "مرحبا بالعالم ", count: 300)
        let report = FeedbackReport(kind: .idea, message: message, context: context(), usage: usage)
        let (url, truncated) = report.issueURL()
        #expect(truncated)
        #expect(url.absoluteString.count <= FeedbackReport.maxURLLength)
        let body = query(url, "body") ?? ""
        #expect(body.contains("full text is on the clipboard"))
        #expect(body.contains("Screens opened"))
        #expect(report.plainText.contains(message.trimmingCharacters(in: .whitespaces)))
    }
}
