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
    /// The optional focus timer, which runs on top of tracking.
    @ObservationIgnored private(set) var focus: FocusModel!
    /// Steps back through changes to entries and filing. Kept in memory only.
    @ObservationIgnored let undo = UndoManager()
    /// The entry most recently added or edited in this session.
    @ObservationIgnored private var lastTouchedEntryID: Int64?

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

    /// Light, dark, or whatever macOS is using.
    private(set) var appearance: AppearanceChoice = .system
    /// The language picked in Settings, and the one on screen because of it.
    private(set) var languageChoice: LanguageChoice = .system
    private(set) var language: Language = .english
    private(set) var paused = false
    @ObservationIgnored private let mcpWatch = ImmediateObserver()
    private(set) var idleMinutes = 3
    private(set) var countMediaAsActive = true
    private(set) var opensAtLogin = false
    /// Set when macOS is holding the login item until the user approves it in System Settings.
    private(set) var loginItemNeedsApproval = false
    /// Whether the MCP server answers at all, may change data, and may show titles and addresses.
    private(set) var mcpEnabled = false
    private(set) var mcpAllowWrites = false
    private(set) var mcpHideDetails = false
    /// Which engine writes summaries. Off until the user picks one.
    private(set) var aiEngine: SummaryEngineKind = .off
    /// The chosen model id and whether a key is saved, per provider, keyed by the engine's raw value.
    private(set) var aiModels: [String: String] = [:]
    private(set) var aiKeysSaved: Set<String> = []
    /// What the last check of each provider's key found, keyed by the engine's raw value. Not stored.
    private(set) var aiKeyStatus: [String: KeyStatus] = [:]
    /// Which uses the chosen provider is switched on for.
    private(set) var summariesOn = true
    private(set) var askOn = false
    private(set) var askAllowWrites = false
    private(set) var askHideDetails = false
    /// The Ask screen's conversation. It lives here so it survives a trip to another screen.
    @ObservationIgnored private(set) var ask: AskSession!
    @ObservationIgnored private(set) var quickBar: QuickBar!
    private(set) var quickShortcut: QuickShortcut = .controlCommandT
    /// True when macOS would not give Tickless the chosen shortcut.
    private(set) var quickShortcutRefused = false
    @ObservationIgnored private var quickKey: GlobalShortcut?
    var errorMessage: String?
    /// The screen shown in the main window.
    var pane: Pane = .day
    /// Set to show the feedback window, starting on this kind of message.
    var feedbackKind: FeedbackKind?

    @ObservationIgnored private var ticksSinceRefresh = 0

    static var databaseURL: URL { DataStore.defaultURL }

    init() {
        // First, so that anything said while starting up is in the right language.
        let preferred = Language.preferred
        L10n.language = preferred
        language = preferred
        languageChoice = LanguageChoice.saved
        let url = Self.databaseURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            store = try DataStore(path: url.path)
        } catch {
            // Keep the app usable and say what happened, rather than crashing at launch.
            store = try! DataStore(path: ":memory:")
            errorMessage = L("Tickless could not open its database, so nothing will be saved this session.") + "\n\(error)"
        }
        store.onError = { [weak self] message in
            DispatchQueue.main.async { self?.errorMessage = message }
        }

        appearance = AppearanceChoice(rawValue: store.setting("appearance") ?? "") ?? .system
        paused = store.setting("paused") == "1"
        idleMinutes = Int(store.setting("idleMinutes") ?? "") ?? 3
        countMediaAsActive = store.setting("countMedia") != "0"
        mcpEnabled = store.setting(MCPSettings.enabled) == "1"
        mcpAllowWrites = store.setting(MCPSettings.allowWrites) == "1"
        mcpHideDetails = store.setting(MCPSettings.hideDetails) == "1"
        aiEngine = SummaryEngineKind(rawValue: store.setting(SummarySettings.engine) ?? "") ?? .off
        for engine in SummaryEngineKind.cloud {
            aiModels[engine.rawValue] = engine.model(store.setting(engine.modelSetting))
            if let account = Keychain.account(for: engine), Keychain.exists(account) { aiKeysSaved.insert(engine.rawValue) }
        }
        summariesOn = store.setting(SummarySettings.summaries) != "0"
        askOn = store.setting(SummarySettings.ask) == "1"
        askAllowWrites = store.setting(SummarySettings.askAllowWrites) == "1"
        askHideDetails = store.setting(SummarySettings.askHideDetails) == "1"
        reloadCaches()
        ask = AskSession(model: self)
        quickBar = QuickBar(model: self)
        quickShortcut = QuickShortcut(rawValue: store.setting("quick.shortcut") ?? "") ?? .controlCommandT
        focus = FocusModel(store: store)
        focus.onSaved = { [weak self] in self?.revision += 1 }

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
        registerQuickShortcut()
        // Coming back from System Settings is the moment the answer may have changed.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.recheckAccessibility() }
        }
        // An AI assistant added an entry or filed activity through the MCP server.
        // Delivered at once, so the change shows even while the window is in the background.
        mcpWatch.observe(MCPSettings.dataChanged.rawValue) { [weak self] in self?.dataChanged() }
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

    func setAppearance(_ value: AppearanceChoice) {
        appearance = value
        store.setSetting("appearance", value.rawValue)
        value.apply()
    }

    /// Changes the app's own screens at once. macOS reads the same setting when Tickless starts,
    /// so the menu bar's menus and the save window follow the next time it opens.
    func setLanguage(_ value: LanguageChoice) {
        languageChoice = value
        // A test run shares its preferences with the installed app, so it must not change them.
        if isRegularRun {
            value.save()
            L10n.language = Language.preferred
        } else {
            L10n.language = value.language ?? Language.preferred
        }
        language = L10n.language
        revision += 1
    }

    /// True while macOS still draws Tickless's menus in the language it started with.
    var menusNeedReopening: Bool { language != Language.atLaunch }

    func setPaused(_ value: Bool) {
        paused = value
        tracker.paused = value
        store.setSetting("paused", value ? "1" : "0")
        if value { trackerState = .paused }
        revision += 1
    }

    func setQuickShortcut(_ value: QuickShortcut) {
        quickShortcut = value
        store.setSetting("quick.shortcut", value.rawValue)
        registerQuickShortcut()
    }

    private func registerQuickShortcut() {
        quickKey = nil
        quickKey = quickShortcut.register { [weak self] in self?.quickBar.toggle() }
        quickShortcutRefused = quickShortcut != .off && quickKey == nil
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

    // MARK: - AI assistants and summaries

    func setMCPEnabled(_ value: Bool) {
        mcpEnabled = value
        store.setSetting(MCPSettings.enabled, value ? "1" : "0")
    }

    func setMCPAllowWrites(_ value: Bool) {
        mcpAllowWrites = value
        store.setSetting(MCPSettings.allowWrites, value ? "1" : "0")
    }

    func setMCPHideDetails(_ value: Bool) {
        mcpHideDetails = value
        store.setSetting(MCPSettings.hideDetails, value ? "1" : "0")
    }

    /// Where the MCP server program sits: beside the app's own program.
    var mcpExecutablePath: String {
        // A capture shows where the app normally lives, not the folder it was built in.
        if DebugSnapshots.active { return "/Applications/Tickless.app/Contents/MacOS/" + MCPSettings.executableName }
        let beside = Bundle.main.executableURL?.deletingLastPathComponent()
            .appendingPathComponent(MCPSettings.executableName).path
        return beside ?? "/Applications/Tickless.app/Contents/MacOS/" + MCPSettings.executableName
    }

    func setAIEngine(_ value: SummaryEngineKind) {
        aiEngine = value
        store.setSetting(SummarySettings.engine, value.rawValue)
    }

    /// The model a provider's summaries are written with.
    func aiModel(for engine: SummaryEngineKind) -> String {
        aiModels[engine.rawValue] ?? engine.standardModel
    }

    func setAIModel(_ id: String, for engine: SummaryEngineKind) {
        guard engine.isCloud else { return }
        aiModels[engine.rawValue] = engine.model(id)
        store.setSetting(engine.modelSetting, engine.model(id))
    }

    func hasAIKey(for engine: SummaryEngineKind) -> Bool {
        aiKeysSaved.contains(engine.rawValue)
    }

    /// Whether the chosen provider can be used at all: it is chosen, and has its key if it needs one.
    var providerReady: Bool {
        aiEngine == .device || (aiEngine.isCloud && hasAIKey(for: aiEngine))
    }

    /// Whether summaries can be written right now.
    var summariesReady: Bool { summariesOn && providerReady }

    /// Whether the Ask screen can answer right now. The model on this Mac does not run it.
    var askReady: Bool { askOn && aiEngine.isCloud && hasAIKey(for: aiEngine) }

    func setSummariesOn(_ value: Bool) {
        summariesOn = value
        store.setSetting(SummarySettings.summaries, value ? "1" : "0")
    }

    func setAskOn(_ value: Bool) {
        askOn = value
        store.setSetting(SummarySettings.ask, value ? "1" : "0")
    }

    func setAskAllowWrites(_ value: Bool) {
        askAllowWrites = value
        store.setSetting(SummarySettings.askAllowWrites, value ? "1" : "0")
    }

    func setAskHideDetails(_ value: Bool) {
        askHideDetails = value
        store.setSetting(SummarySettings.askHideDetails, value ? "1" : "0")
    }

    func keyStatus(for engine: SummaryEngineKind) -> KeyStatus? {
        aiKeyStatus[engine.rawValue]
    }

    /// Checks a new key with the provider and keeps it only if the provider accepts it.
    func saveCheckedAIKey(_ value: String, for engine: SummaryEngineKind) async {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, engine.isCloud else { return }
        aiKeyStatus[engine.rawValue] = .checking
        if let failure = await Summarizer.check(engine, key: key) {
            aiKeyStatus[engine.rawValue] = .rejected(failure.message)
            return
        }
        setAIKey(key, for: engine)
        aiKeyStatus[engine.rawValue] = hasAIKey(for: engine) ? .connected(Date()) : nil
    }

    /// Checks the key already saved for a provider.
    func recheckAIKey(for engine: SummaryEngineKind) async {
        guard let key = Summarizer.savedKey(engine) else { return }
        aiKeyStatus[engine.rawValue] = .checking
        let failure = await Summarizer.check(engine, key: key)
        aiKeyStatus[engine.rawValue] = failure.map { .rejected($0.message) } ?? .connected(Date())
    }

    /// Stores a provider's key in the keychain. An empty key removes it.
    func setAIKey(_ value: String, for engine: SummaryEngineKind) {
        guard let account = Keychain.account(for: engine) else { return }
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty {
            Keychain.delete(account)
        } else if !Keychain.save(key, account: account, label: "Tickless: \(engine.provider) API key") {
            errorMessage = L("macOS did not let Tickless save the key to your keychain.")
        }
        if Keychain.exists(account) { aiKeysSaved.insert(engine.rawValue) } else { aiKeysSaved.remove(engine.rawValue) }
        if key.isEmpty { aiKeyStatus[engine.rawValue] = nil }
    }

    /// The table an engine would be given for a period.
    func summaryInput(from: Double, to: Double) -> SummaryInput {
        SummaryInput.build(activities: store.activities(from: from, to: to), entries: store.entries(from: from, to: to),
                           tree: tree, from: from, to: to, limit: Summarizer.rowLimit(aiEngine))
    }

    /// Writes a summary of a period with the chosen engine and keeps it for next time.
    func summarize(from: Double, to: Double) async -> Result<StoredSummary, SummaryFailure> {
        let engine = aiEngine, model = aiModel(for: aiEngine)
        let input = summaryInput(from: from, to: to)
        guard !input.isEmpty else {
            return .failure(SummaryFailure(L("There is not enough tracked time in this period to summarize.")))
        }
        switch await Summarizer.run(engine: engine, model: model, table: input.text) {
        case .success(let text):
            let summary = StoredSummary(text: text, engine: engine.rawValue,
                                        model: engine.isCloud ? model : "",
                                        createdAt: Date().timeIntervalSince1970)
            store.saveSummary(summary, from: from, to: to)
            return .success(summary)
        case .failure(let failure):
            return .failure(failure)
        }
    }

    /// Drafts the notes of a time entry from the activity recorded while it ran.
    func draftNotes(from: Double, to: Double) async -> Result<String, SummaryFailure> {
        let input = SummaryInput.build(activities: store.activities(from: from, to: to), entries: [], tree: tree,
                                       from: from, to: to, limit: Summarizer.rowLimit(aiEngine))
        guard !input.isEmpty else {
            return .failure(SummaryFailure(L("No activity was recorded during this entry, so there is nothing to draft from.")))
        }
        return await Summarizer.run(engine: aiEngine, model: aiModel(for: aiEngine), table: input.text,
                                    instructions: SummaryPrompt.notes)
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
            errorMessage = L("Open at login can only be changed in a normal run of Tickless.app.")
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
            errorMessage = L("macOS did not accept the change to open at login.") + "\n" + error.localizedDescription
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

    // MARK: - Undo

    /// Makes a change to entries or filing that can be undone. `body` returns the ids of entries it created.
    /// False when nothing changed, because it could not be saved.
    @discardableResult
    func perform(entryIDs: [Int64] = [], activityIDs: [Int64] = [], _ body: () -> [Int64]) -> Bool {
        let change = store.recording(entryIDs: entryIDs, activityIDs: activityIDs, body)
        record(change)
        dataChanged()
        return !change.isEmpty
    }

    /// Keeps a change already made, so it can be undone.
    func record(_ change: StoredChange) {
        if let entry = change.entriesAfter.last { lastTouchedEntryID = entry.id }
        guard !change.isEmpty else { return }
        undo.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                if model.store.apply(change.reversed) {
                    model.record(change.reversed)
                    model.dataChanged()
                } else {
                    model.errorMessage = L("This was changed since, so it can no longer be undone.")
                }
            }
        }
    }

    /// What "the last entry" means: the one last added or edited, else the latest that has started.
    func lastEntry() -> TimeEntry? {
        if let id = lastTouchedEntryID, let entry = store.entries(ids: [id]).first { return entry }
        let now = Date().timeIntervalSince1970
        return store.entries(from: now - 7 * 86400, to: now).last
    }

    // MARK: - Activities

    func assign(_ activityIDs: [Int64], to projectID: Int64?) {
        perform(activityIDs: activityIDs) {
            store.assign(activityIDs: activityIDs, to: projectID)
            return []
        }
    }

    func letRulesDecide(_ activityIDs: [Int64]) {
        perform(activityIDs: activityIDs) {
            store.clearManualAssignment(activityIDs: activityIDs)
            return []
        }
    }

    func deleteActivities(_ ids: [Int64]) {
        store.deleteActivities(ids: ids)
        dataChanged()
    }

    /// Takes activities out of every total, list and report. They can be restored from the day.
    func ignoreActivities(_ ids: [Int64]) {
        store.ignoreActivities(ids: ids)
        dataChanged()
    }

    func restoreActivities(_ ids: [Int64]) {
        store.restoreActivities(ids: ids)
        dataChanged()
    }

    // MARK: - Entries

    func save(_ draft: EntryDraft) {
        let start = draft.start.timeIntervalSince1970
        let end = draft.end.timeIntervalSince1970
        guard end > start else { return }
        let entry = TimeEntry(id: draft.entryID ?? 0, start: start, end: end, projectID: draft.projectID,
                              title: draft.title, notes: draft.notes, billing: draft.billing)
        if draft.entryID == nil { add(entry) } else { update(entry) }
    }

    @discardableResult
    func add(_ entry: TimeEntry) -> Bool {
        perform {
            [store.addEntry(start: entry.start, end: entry.end, projectID: entry.projectID, title: entry.title,
                            notes: entry.notes, billing: entry.billing)]
        }
    }

    @discardableResult
    func update(_ entry: TimeEntry) -> Bool {
        perform(entryIDs: [entry.id]) {
            store.updateEntry(entry)
            return []
        }
    }

    @discardableResult
    func deleteEntries(_ ids: [Int64]) -> Bool {
        perform(entryIDs: ids) {
            store.deleteEntries(ids: ids)
            return []
        }
    }

    func setBilling(_ status: BillingStatus, entryIDs: [Int64]) {
        perform(entryIDs: entryIDs) {
            store.setBilling(status, entryIDs: entryIDs)
            return []
        }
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
        // Erased means gone: undo must not bring any of it back.
        undo.removeAllActions()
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

/// What checking a provider's key found.
enum KeyStatus: Equatable {
    case checking
    case connected(Date)
    case rejected(String)
}

struct BrowserStatus: Identifiable, Equatable {
    let id: String
    let name: String
    let access: BrowserAccess
}
