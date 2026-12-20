import AppKit
import Observation
import ServiceManagement
import SwiftUI
import TicklessCore

/// App-wide state: cached projects, rules and settings, plus the running tracker.
/// Views watch `revision` to know when stored data changed.
@MainActor
@Observable
final class AppModel {
    @ObservationIgnored let store: DataStore
    @ObservationIgnored private var tracker: Tracker!

    private(set) var projects: [Project] = []
    private(set) var tree = ProjectTree([])
    private(set) var rules: [Rule] = []
    private(set) var exclusions: [Exclusion] = []

    /// Bumped whenever stored data changes, including new activity from the tracker.
    private(set) var revision = 0
    private(set) var trackerState: TrackerState = .starting
    private(set) var todaySeconds: Double = 0
    private(set) var accessibilityGranted = SystemState.accessibilityGranted
    /// True once the user has been sent to System Settings to allow Accessibility this session.
    private(set) var accessibilityAsked = false
    /// Browsers used this session and whether Tickless can read their tabs.
    private(set) var browsers: [BrowserStatus] = []

    private(set) var paused = false
    private(set) var idleMinutes = 3
    private(set) var countMediaAsActive = true
    private(set) var opensAtLogin = false
    /// Set when macOS is holding the login item until the user approves it in System Settings.
    private(set) var loginItemNeedsApproval = false
    var errorMessage: String?
    /// The screen shown in the main window.
    var pane: Pane = .day
    /// Set to show the feedback window, starting on this kind of message.
    var feedbackKind: FeedbackKind?

    @ObservationIgnored private var ticksSinceRefresh = 0

    static var databaseURL: URL {
        if let override = ProcessInfo.processInfo.environment["TICKLESS_DB"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Tickless", isDirectory: true).appendingPathComponent("tickless.sqlite")
    }

    init() {
        let url = Self.databaseURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            store = try DataStore(path: url.path)
        } catch {
            // Keep the app usable and say what happened, rather than crashing at launch.
            store = try! DataStore(path: ":memory:")
            errorMessage = "Tickless could not open its database, so nothing will be saved this session.\n\(error)"
        }
        store.onError = { [weak self] message in
            DispatchQueue.main.async { self?.errorMessage = message }
        }

        paused = store.setting("paused") == "1"
        idleMinutes = Int(store.setting("idleMinutes") ?? "") ?? 3
        countMediaAsActive = store.setting("countMedia") != "0"
        reloadCaches()

        let recorder = ActivityRecorder(store: store, engine: RulesEngine(rules: rules))
        tracker = Tracker(recorder: recorder)
        tracker.paused = paused
        tracker.idleThreshold = Double(idleMinutes) * 60
        tracker.countMediaAsActive = countMediaAsActive
        tracker.exclusions = ExclusionMatcher(exclusions)
        tracker.onUpdate = { [weak self] state, started in
            self?.trackerUpdated(state, started: started)
        }
        refreshToday()
        if DebugSnapshots.active {
            // Taking pictures of itself: record nothing, and show a stand-in for what is in front.
            trackerState = .tracking(Sample(time: Date().timeIntervalSince1970, bundleID: "com.apple.dt.Xcode",
                                            app: "Xcode", title: "Tracker.swift — Tickless"))
            return
        }
        tracker.start()
        // Coming back from System Settings is the moment the answer may have changed.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.recheckAccessibility() }
        }
        configureLoginItem()
    }

    func shutdown() {
        tracker.stop()
    }

    // MARK: - Tracker feedback

    private func trackerUpdated(_ state: TrackerState, started: Bool) {
        if trackerState != state { trackerState = state }
        ticksSinceRefresh += 1
        refreshToday()
        // New rows show up at once; rows that merely grew, a few times a minute.
        var isTracking = false
        if case .tracking = state { isTracking = true }
        if started || (isTracking && ticksSinceRefresh >= 10) {
            ticksSinceRefresh = 0
            revision += 1
        }
        // Cheap, and it makes the permission notice go away by itself the moment access is allowed.
        recheckAccessibility()
        let seen = tracker.browserAccess
            .map { BrowserStatus(id: $0.key, name: $0.value.name, access: $0.value.state) }
            .sorted { $0.name < $1.name }
        if seen != browsers { browsers = seen }
    }

    private func refreshToday() {
        let start = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        let seconds = store.trackedSeconds(from: start, to: start + 86400)
        if abs(seconds - todaySeconds) >= 1 { todaySeconds = seconds }
    }

    private func reloadCaches() {
        projects = store.projects()
        tree = ProjectTree(projects)
        rules = store.rules()
        exclusions = store.exclusions()
    }

    /// Call after any write that views should react to.
    func dataChanged(rulesChanged: Bool = false) {
        if rulesChanged { store.reapplyRules() }
        reloadCaches()
        tracker.engine = RulesEngine(rules: rules)
        tracker.exclusions = ExclusionMatcher(exclusions)
        refreshToday()
        revision += 1
    }

    // MARK: - Settings

    func setPaused(_ value: Bool) {
        paused = value
        tracker.paused = value
        store.setSetting("paused", value ? "1" : "0")
        if value { trackerState = .paused }
        revision += 1
    }

    func setIdleMinutes(_ value: Int) {
        idleMinutes = min(60, max(1, value))
        tracker.idleThreshold = Double(idleMinutes) * 60
        store.setSetting("idleMinutes", String(idleMinutes))
    }

    func setCountMediaAsActive(_ value: Bool) {
        countMediaAsActive = value
        tracker.countMediaAsActive = value
        store.setSetting("countMedia", value ? "1" : "0")
    }

    // MARK: - Open at login

    /// True for a normal run of the app bundle; false for test runs against another database.
    private var isRegularRun: Bool {
        let env = ProcessInfo.processInfo.environment
        return Bundle.main.bundleURL.pathExtension == "app"
            && (env["TICKLESS_DB"] ?? "").isEmpty && !DebugSnapshots.active
    }

    /// A tracker that is not running records nothing, so the first run turns this on.
    /// After that the user's choice in Settings stands.
    private func configureLoginItem() {
        guard isRegularRun else { return }
        let wanted = store.setting("openAtLogin")
        let status = SMAppService.mainApp.status
        // Also re-register when the app has been moved since it was switched on.
        if wanted == nil || (wanted == "1" && status != .enabled && status != .requiresApproval) {
            setOpensAtLogin(true)
        } else {
            readLoginItemStatus()
        }
    }

    private func readLoginItemStatus() {
        let status = SMAppService.mainApp.status
        opensAtLogin = status == .enabled || status == .requiresApproval
        loginItemNeedsApproval = status == .requiresApproval
        // 0 not registered, 1 enabled, 2 requires approval, 3 not found
        NSLog("Tickless open at login: status=%ld", status.rawValue)
    }

    func setOpensAtLogin(_ value: Bool) {
        guard isRegularRun else {
            errorMessage = "Open at login can only be changed in a normal run of Tickless.app."
            return
        }
        do {
            if value {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            store.setSetting("openAtLogin", value ? "1" : "0")
        } catch {
            errorMessage = "macOS did not accept the change to open at login.\n\(error.localizedDescription)"
        }
        readLoginItemStatus()
    }

    func recheckAccessibility() {
        let granted = SystemState.accessibilityGranted
        if granted != accessibilityGranted { accessibilityGranted = granted }
    }

    /// Sends the user to allow Accessibility. macOS ties an approval to the exact build that
    /// was approved, so after an update the switch can show as on while this build is still
    /// refused. Forgetting the old answer first makes the switch mean what it says again.
    func allowAccessibility() {
        recheckAccessibility()
        guard !accessibilityGranted else { return }
        SystemState.forgetPrivacyAnswer("Accessibility")
        SystemState.requestAccessibility()
        SystemState.openPrivacySettings("Privacy_Accessibility")
        accessibilityAsked = true
    }

    /// Asks a browser for its tabs again, clearing an earlier "Don't Allow".
    func askBrowserAgain(_ browser: BrowserStatus) {
        if browser.access == .denied { SystemState.forgetPrivacyAnswer("AppleEvents") }
        tracker.retryBrowser(browser.id)
    }

    // MARK: - Projects and rules

    @discardableResult
    func addProject(name: String, parentID: Int64?) -> Int64 {
        let siblings = projects.count
        let id = store.addProject(name: name, parentID: parentID, colorIndex: siblings % Palette.count)
        dataChanged()
        return id
    }

    func updateProject(_ project: Project) {
        store.updateProject(project)
        dataChanged()
    }

    func deleteProject(_ id: Int64) {
        store.deleteProject(id: id)
        dataChanged()
    }

    func addRule(projectID: Int64, field: RuleField, keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.addRule(projectID: projectID, field: field, keyword: trimmed)
        dataChanged(rulesChanged: true)
    }

    func updateRule(_ rule: Rule) {
        store.updateRule(rule)
        dataChanged(rulesChanged: true)
    }

    func deleteRule(_ id: Int64) {
        store.deleteRule(id: id)
        dataChanged(rulesChanged: true)
    }

    // MARK: - Activities

    func assign(_ activityIDs: [Int64], to projectID: Int64?) {
        store.assign(activityIDs: activityIDs, to: projectID)
        dataChanged()
    }

    func letRulesDecide(_ activityIDs: [Int64]) {
        store.clearManualAssignment(activityIDs: activityIDs)
        dataChanged()
    }

    func deleteActivities(_ ids: [Int64]) {
        store.deleteActivities(ids: ids)
        dataChanged()
    }

    // MARK: - Entries

    func save(_ draft: EntryDraft) {
        let start = draft.start.timeIntervalSince1970
        let end = draft.end.timeIntervalSince1970
        guard end > start else { return }
        if let id = draft.entryID {
            store.updateEntry(TimeEntry(id: id, start: start, end: end, projectID: draft.projectID,
                                        title: draft.title, notes: draft.notes, billing: draft.billing))
        } else {
            store.addEntry(start: start, end: end, projectID: draft.projectID, title: draft.title,
                           notes: draft.notes, billing: draft.billing)
        }
        dataChanged()
    }

    func deleteEntries(_ ids: [Int64]) {
        store.deleteEntries(ids: ids)
        dataChanged()
    }

    func setBilling(_ status: BillingStatus, entryIDs: [Int64]) {
        store.setBilling(status, entryIDs: entryIDs)
        dataChanged()
    }

    // MARK: - Exclusions

    func addExclusion(kind: ExclusionKind, value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.addExclusion(kind: kind, value: trimmed)
        dataChanged()
    }

    func deleteExclusion(_ id: Int64) {
        store.deleteExclusion(id: id)
        dataChanged()
    }

    func eraseRecordedData() {
        store.eraseRecordedData()
        dataChanged()
    }
}

/// An entry being created or edited in the sheet.
struct EntryDraft: Identifiable {
    let id = UUID()
    var entryID: Int64?
    var start: Date
    var end: Date
    var projectID: Int64?
    var title = ""
    var notes = ""
    var billing: BillingStatus = .undetermined

    init(start: Double, end: Double, projectID: Int64? = nil, title: String = "") {
        self.start = Date(timeIntervalSince1970: start)
        self.end = Date(timeIntervalSince1970: end)
        self.projectID = projectID
        self.title = title
    }

    init(_ entry: TimeEntry) {
        entryID = entry.id
        start = Date(timeIntervalSince1970: entry.start)
        end = Date(timeIntervalSince1970: entry.end)
        projectID = entry.projectID
        title = entry.title
        notes = entry.notes
        billing = entry.billing
    }
}

/// A rule being created from an activity.
struct RuleDraft: Identifiable {
    let id = UUID()
    var projectID: Int64?
    var field: RuleField
    var keyword: String
}

struct BrowserStatus: Identifiable, Equatable {
    let id: String
    let name: String
    let access: BrowserAccess
}
