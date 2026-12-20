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
    private var busy = false
    private var asleep = false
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
    private static let neverTracked: Set<String> = ["com.apple.loginwindow", "com.apple.ScreenSaver.Engine"]

    init(recorder: ActivityRecorder) {
        self.recorder = recorder
    }

    func start() {
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let workspace = NSWorkspace.shared.notificationCenter
        let sleepers: [Notification.Name] = [
            NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        let wakers: [Notification.Name] = [
            NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ]
        for name in sleepers {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setAsleep(true) }
            }
        }
        for name in wakers {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setAsleep(false) }
            }
        }
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setAsleep(true) }
        }
        distributed.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setAsleep(false) }
        }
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
        focus.stop()
        recorder.close(at: Date().timeIntervalSince1970)
    }

    private func setAsleep(_ value: Bool) {
        asleep = value
        if value {
            recorder.close()
            onUpdate?(.asleep, false)
        } else {
            tick()
        }
    }

    private func tick() {
        let now = Date().timeIntervalSince1970
        if paused {
            onUpdate?(.paused, false)
            return
        }
        if asleep || busy { return }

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
        focus.watch(pid: app.pid)

        busy = true
        let inspector = self.inspector
        captureQueue.async {
            let info = inspector.inspect(app)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.busy = false
                    self.handle(app, info, at: now)
                }
            }
        }
    }

    private func handle(_ app: FrontApp, _ info: WindowInspector.Info, at time: Double) {
        guard !paused, !asleep, !idle else { return }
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
