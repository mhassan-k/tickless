import AppKit
import TicklessCore

enum TrackerState: Equatable {
    case starting
    case tracking(Sample)
    case idle
    case paused
    case asleep
    case excluded
    case privateBrowsing
}

/// The background loop: every two seconds, look at what is in front and record it.
/// There is nothing for the user to start or stop.
@MainActor
final class Tracker {
    private let recorder: ActivityRecorder
    private let inspector = WindowInspector()
    private let captureQueue = DispatchQueue(label: "tickless.capture", qos: .utility)
    private let focus = FocusWatcher()
    private var lastFocusTick: Double = 0
    private var timer: Timer?
    private var capture = CaptureSlot()
    private let lockWatch = ImmediateObserver()
    private var activity: NSObjectProtocol?
    private var away = false
    private var idle = false
    private var mediaActiveUntil: Double = 0

    var paused = false {
        didSet { if paused { recorder.close(at: Date().timeIntervalSince1970) } }
    }
    var idleThreshold: Double = 180
    var countMediaAsActive = true
    var exclusions = ExclusionMatcher([])
    var engine: RulesEngine {
        get { recorder.engine }
        set { recorder.engine = newValue }
    }

    /// Browsers seen this session and whether their tabs can be read.
    var browserAccess: [String: (name: String, state: BrowserAccess)] { inspector.browserAccess }

    /// Ask a browser again after the user turned it down or it failed.
    func retryBrowser(_ bundleID: String) {
        inspector.retry(bundleID)
        tick()
    }

    /// Reports the new state and whether a new activity row was started.
    var onUpdate: ((TrackerState, Bool) -> Void)?

    static let interval: TimeInterval = 2
    private static let ownPID = ProcessInfo.processInfo.processIdentifier

    /// The main window's title, which names the screen shown ("Timeline", "Reports").
    private static func ownWindowTitle() -> String {
        let window = NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
        return window?.title ?? ""
    }
    private static let neverTracked: Set<String> = ["com.apple.loginwindow", "com.apple.ScreenSaver.Engine"]

    init(recorder: ActivityRecorder) {
        self.recorder = recorder
    }

    func start() {
        // A menu-bar app with no window in front is a candidate for App Nap, which can hold
        // the two-second timer back for minutes. This keeps it on time and still lets the Mac sleep.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Tracking the app in front")
        // No single Accessibility call may hold the capture queue for long.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)

        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        // These only prompt a fresh look: each tick reads the real lock state itself, so a
        // notification that comes late, out of order or not at all cannot leave tracking off.
        let workspace = NSWorkspace.shared.notificationCenter
        let leaving: [Notification.Name] = [
            NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        let returning: [Notification.Name] = [
            NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ]
        for name in leaving {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.leaving() }
            }
        }
        for name in returning {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.returning() }
            }
        }
        // Delivered at once even while Tickless is in the background. By default macOS holds
        // these back until the app is next opened and then hands them over in a burst.
        lockWatch.observe("com.apple.screenIsLocked") { [weak self] in self?.leaving() }
        lockWatch.observe("com.apple.screenIsUnlocked") { [weak self] in self?.returning() }
        // Switching apps is recorded at once rather than on the next tick.
        workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // So is switching window or tab inside the same app, once Accessibility is allowed.
        focus.onChange = { [weak self] in
            MainActor.assumeIsolated { self?.focusChanged() }
        }
        tick()
    }

    /// A title can change many times a second (a progress counter, a spinner): look at most twice a second.
    private func focusChanged() {
        let now = Date().timeIntervalSince1970
        guard now - lastFocusTick >= 0.5 else { return }
        lastFocusTick = now
        tick()
    }

    /// Finishes the current activity before the app quits.
    func stop() {
        timer?.invalidate()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        focus.stop()
        recorder.close(at: Date().timeIntervalSince1970)
    }

    /// Sleeping, locking or the screens going dark: finish the current stretch now.
    private func leaving() {
        recorder.close(at: Date().timeIntervalSince1970)
        onUpdate?(.asleep, false)
    }

    /// Waking or unlocking: look now, and once more when the app in front has settled.
    private func returning() {
        tick()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        let now = Date().timeIntervalSince1970
        if paused {
            onUpdate?(.paused, false)
            return
        }
        // Read fresh every time rather than remembered from a notification.
        away = Presence.isAway(session: SystemState.session())
        if away {
            recorder.close(at: now)
            onUpdate?(.asleep, false)
            return
        }

        // Idle: no input for a while, and nothing (a video, a call) keeping the display awake.
        let lastInput = now - SystemState.secondsSinceInput()
        if countMediaAsActive && SystemState.displayHeldAwake() { mediaActiveUntil = now }
        let lastActive = max(lastInput, mediaActiveUntil)
        if now - lastActive >= idleThreshold {
            if !idle {
                idle = true
                recorder.goIdle(lastActive: lastActive)
            }
            onUpdate?(.idle, false)
            return
        }
        idle = false

        guard let front = NSWorkspace.shared.frontmostApplication,
              let bundleID = front.bundleIdentifier,
              !Self.neverTracked.contains(bundleID) else {
            recorder.close(at: now)
            return
        }
        let app = FrontApp(pid: front.processIdentifier, bundleID: bundleID, name: front.localizedName ?? bundleID)
        if app.pid == Self.ownPID {
            // Tickless in front: read its own window directly. Through Accessibility the
            // questions would be answered on this same main thread, walking the whole window
            // (an open sheet has no title, so the search goes deep) and making buttons lag.
            focus.stop()
            handle(app, WindowInspector.Info(title: TitleCleaner.clean(Self.ownWindowTitle(), app: app.name)), at: now)
            return
        }
        focus.watch(pid: app.pid)

        guard let id = capture.begin(at: now) else {
            // The last capture has not come back. If it is hanging, keep counting the app in
            // front without its window details rather than stopping until it returns.
            if capture.isStalled(at: now) { handle(app, WindowInspector.Info(), at: now) }
            return
        }
        let inspector = self.inspector
        captureQueue.async {
            let info = inspector.inspect(app)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let finished = Date().timeIntervalSince1970
                    if self.capture.finish(id, at: finished) { self.handle(app, info, at: now) }
                }
            }
        }
    }

    private func handle(_ app: FrontApp, _ info: WindowInspector.Info, at time: Double) {
        guard !paused, !away, !idle else { return }
        if info.isPrivate {
            recorder.close(at: time)
            onUpdate?(.privateBrowsing, false)
            return
        }
        let sample = Sample(time: time, bundleID: app.bundleID, app: app.name,
                            title: info.title, url: info.url, path: info.path)
        if exclusions.excludes(sample) {
            recorder.close(at: time)
            onUpdate?(.excluded, false)
            return
        }
        let started = recorder.record(sample)
        onUpdate?(.tracking(sample), started)
    }
}

/// Distributed notifications delivered at once, even while the app is in the background.
/// The block-based observer API leaves them held until the app is next made active.
final class ImmediateObserver: NSObject {
    private var handlers: [String: @MainActor () -> Void] = [:]

    func observe(_ name: String, _ handler: @escaping @MainActor () -> Void) {
        handlers[name] = handler
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(received(_:)), name: .init(name), object: nil,
            suspensionBehavior: .deliverImmediately)
    }

    @objc private func received(_ note: Notification) {
        let handler = handlers[note.name.rawValue]
        DispatchQueue.main.async {
            MainActor.assumeIsolated { handler?() }
        }
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }
}
