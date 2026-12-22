import AppKit
import Observation
import TicklessCore
import UserNotifications

/// The optional focus timer. Tracking carries on underneath it either way: the timer only
/// marks the stretch the person meant to focus, and the tracker says how that went.
@MainActor
@Observable
final class FocusModel {
    @ObservationIgnored private let store: DataStore
    /// Called after a round is saved or deleted, so screens that show rounds reload.
    @ObservationIgnored var onSaved: () -> Void = {}

    private(set) var timer: FocusTimer?
    private(set) var plan: FocusPlan
    /// Focus rounds finished in the current cycle, for the long break and the round dots.
    private(set) var finishedRounds = 0
    /// Breaks start by themselves when a focus round ends; the next round waits to be started.
    private(set) var autoStartBreaks: Bool
    private(set) var autoStartFocus: Bool
    private(set) var playsSound: Bool
    /// What the next round is for. Kept between rounds, so a second round on the same thing is one click.
    var intent: String
    /// The clock, moved on every second while a timer runs, so countdowns redraw.
    private(set) var now = Date().timeIntervalSince1970

    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var lastFocusEnd: Double
    @ObservationIgnored private let alerts = FocusAlerts()

    private enum Key {
        static let timer = "focus.timer", plan = "focus.plan", rounds = "focus.rounds", lastEnd = "focus.lastEnd"
        static let autoBreaks = "focus.autoBreaks", autoFocus = "focus.autoFocus", sound = "focus.sound"
        static let intent = "focus.intent"
    }

    /// A cycle of rounds is broken once this long passes without one.
    private static let cycleGap: Double = 3600
    /// A phase that ended this long ago, while the Mac was asleep or Tickless was closed, ends quietly.
    private static let lateness: Double = 120

    init(store: DataStore) {
        self.store = store
        plan = Self.decode(FocusPlan.self, store.setting(Key.plan))?.clamped ?? .standard
        finishedRounds = Int(store.setting(Key.rounds) ?? "") ?? 0
        lastFocusEnd = Double(store.setting(Key.lastEnd) ?? "") ?? 0
        autoStartBreaks = store.setting(Key.autoBreaks) != "0"
        autoStartFocus = store.setting(Key.autoFocus) == "1"
        playsSound = store.setting(Key.sound) != "0"
        intent = store.setting(Key.intent) ?? ""
        if DebugSnapshots.active {
            stageForCapture()
            return
        }
        timer = Self.decode(FocusTimer.self, store.setting(Key.timer))
        if timer != nil {
            tick()
            startTicker()
        }
        // Waking up is when a round that ended during sleep should be wrapped up.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil,
                                                          queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    // MARK: - Reading

    var isRunning: Bool { timer != nil }
    var phase: FocusPhase? { timer?.phase }
    var remaining: Double { timer?.remaining(at: now) ?? plan.seconds(for: .focus) }
    var progress: Double { timer?.progress(at: now) ?? 0 }
    var isPaused: Bool { timer?.isPaused ?? false }
    /// Live means the countdown is moving: drawn in the signal colour.
    var isLive: Bool { timer != nil && !isPaused }

    /// The round dots: which of this cycle's rounds are done, and which one is under way.
    var roundsInCycle: Int { plan.roundsBeforeLongBreak }
    var roundsDoneInCycle: Int {
        let every = max(1, plan.roundsBeforeLongBreak)
        let done = finishedRounds % every
        // Straight after the last round of a cycle, during the long break, every dot is full.
        return done == 0 && finishedRounds > 0 && timer?.phase == .longBreak ? every : done
    }

    // MARK: - Controls

    func startFocus() {
        let at = Date().timeIntervalSince1970
        if at - lastFocusEnd > Self.cycleGap { finishedRounds = 0 }
        begin(.focus, at: at)
        alerts.askOnce()
    }

    func startBreak() {
        begin(plan.breakAfter(finishedRounds: max(1, finishedRounds)), at: Date().timeIntervalSince1970)
    }

    func pause() {
        timer?.pause(at: Date().timeIntervalSince1970)
        saveTimer()
    }

    func resume() {
        timer?.resume(at: Date().timeIntervalSince1970)
        saveTimer()
        tick()
    }

    func togglePause() { isPaused ? resume() : pause() }

    func addFiveMinutes() {
        timer?.extend(by: 300)
        saveTimer()
        tick()
    }

    /// Ends the round now. A focus round of a minute or more is kept as stopped early.
    func stop() {
        guard let timer else { return }
        let at = Date().timeIntervalSince1970
        if timer.phase == .focus {
            record(timer, end: timer.pausedAt ?? at, completed: false)
        }
        self.timer = nil
        saveTimer()
        stopTicker()
    }

    /// Ends a break early and goes straight to the next focus round.
    func skipBreak() {
        guard timer?.phase.isBreak == true else { return }
        if timer?.phase == .longBreak { finishedRounds = 0 }
        timer = nil
        startFocus()
    }

    func setPlan(_ value: FocusPlan) {
        plan = value.clamped
        store.setSetting(Key.plan, Self.encode(plan) ?? "")
    }

    func setAutoStartBreaks(_ value: Bool) {
        autoStartBreaks = value
        store.setSetting(Key.autoBreaks, value ? "1" : "0")
    }

    func setAutoStartFocus(_ value: Bool) {
        autoStartFocus = value
        store.setSetting(Key.autoFocus, value ? "1" : "0")
    }

    func setPlaysSound(_ value: Bool) {
        playsSound = value
        store.setSetting(Key.sound, value ? "1" : "0")
    }

    func saveIntent() {
        store.setSetting(Key.intent, intent)
    }

    func delete(_ session: FocusSession) {
        store.deleteFocusSession(id: session.id)
        onSaved()
    }

    // MARK: - Running

    private func begin(_ phase: FocusPhase, at: Double) {
        let text = phase == .focus ? intent.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        if phase == .focus { saveIntent() }
        timer = FocusTimer(phase: phase, duration: plan.seconds(for: phase), startedAt: at, intent: text)
        now = at
        saveTimer()
        startTicker()
    }

    private func startTicker() {
        guard ticker == nil else { return }
        let ticker = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // Common modes keep the countdown moving while a menu is open.
        RunLoop.main.add(ticker, forMode: .common)
        ticker.tolerance = 0.1
        self.ticker = ticker
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func tick() {
        let at = Date().timeIntervalSince1970
        now = at
        guard let timer, timer.isFinished(at: at) else { return }
        let late = at - timer.endsAt > Self.lateness
        switch timer.phase {
        case .focus:
            record(timer, end: timer.endsAt, completed: true)
            finishedRounds += 1
            lastFocusEnd = timer.endsAt
            store.setSetting(Key.lastEnd, String(lastFocusEnd))
            let next = plan.breakAfter(finishedRounds: finishedRounds)
            if !late {
                announce(L("Focus round done"), next == .longBreak
                         ? L("\(L10n.duration(timer.duration)) of focus. Time for a long break.")
                         : L("\(L10n.duration(timer.duration)) of focus. Time for a short break."))
            }
            self.timer = nil
            if autoStartBreaks && !late { begin(next, at: at) }
        case .shortBreak, .longBreak:
            if timer.phase == .longBreak { finishedRounds = 0 }
            if !late { announce(L("Break over"), L("Ready for the next round when you are.")) }
            self.timer = nil
            if autoStartFocus && !late { begin(.focus, at: at) }
        }
        store.setSetting(Key.rounds, String(finishedRounds))
        saveTimer()
        if self.timer == nil { stopTicker() }
    }

    private func record(_ timer: FocusTimer, end: Double, completed: Bool) {
        let focused = timer.elapsed(at: end)
        guard completed || focused >= 60 else { return }
        store.addFocusSession(start: timer.startedAt, end: max(end, timer.startedAt + focused), planned: timer.duration,
                              focused: focused, intent: timer.intent, completed: completed)
        onSaved()
    }

    private func announce(_ title: String, _ body: String) {
        if playsSound { NSSound(named: "Glass")?.play() }
        alerts.post(title: title, body: body)
    }

    private func saveTimer() {
        store.setSetting(Key.timer, timer.flatMap(Self.encode) ?? "")
        store.setSetting(Key.rounds, String(finishedRounds))
    }

    private static func encode<T: Encodable>(_ value: T) -> String? {
        (try? JSONEncoder().encode(value)).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ text: String?) -> T? {
        guard let data = text?.data(using: .utf8), !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// TICKLESS_SNAPSHOT_FOCUS=17.7 shows a focus round with that many minutes left, two rounds in.
    private func stageForCapture() {
        guard let left = ProcessInfo.processInfo.environment["TICKLESS_SNAPSHOT_FOCUS"].flatMap(Double.init) else { return }
        let at = Date().timeIntervalSince1970
        finishedRounds = 2
        intent = "Focus timer for Tickless"
        timer = FocusTimer(phase: .focus, duration: plan.seconds(for: .focus),
                           startedAt: at - (plan.seconds(for: .focus) - left * 60), intent: intent)
        now = at
        startTicker()
    }
}

/// The banner at the end of a round. macOS asks the person once whether Tickless may show them.
private final class FocusAlerts: NSObject, UNUserNotificationCenterDelegate {
    /// A bare executable has no bundle, and the notification center refuses to start without one.
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil || DebugSnapshots.active ? nil : UNUserNotificationCenter.current()
    }

    private var asked = false

    func askOnce() {
        guard !asked, let center else { return }
        asked = true
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func post(title: String, body: String) {
        guard let center else { return }
        center.delegate = self
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        center.add(UNNotificationRequest(identifier: "focus-\(UUID().uuidString)", content: content, trigger: nil))
    }

    /// Show the banner even while Tickless is the app in front.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}
