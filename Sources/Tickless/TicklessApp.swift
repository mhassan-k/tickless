import AppKit
import SwiftUI
import TicklessCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Before any window shows, so none of them flashes in the wrong colours.
    func applicationWillFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { TicklessApp.model.appearance.apply() }
    }

    /// Closing the window leaves Tickless tracking from the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started by macOS at login: stay in the menu bar instead of opening the window.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        MainActor.assumeIsolated {
            if atLogin {
                DispatchQueue.main.async {
                    for window in NSApp.windows where window.styleMask.contains(.titled) { window.close() }
                }
            }
            DebugSnapshots.runIfRequested(model: TicklessApp.model)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { TicklessApp.model.shutdown() }
    }
}

@main
struct TicklessApp: App {
    @MainActor static let model = AppModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = TicklessApp.model

    init() {
        Language.preferred.setWindowDirection()
        Brand.useNeutralAccent()
    }

    private var counting: Bool {
        if case .tracking = model.trackerState { return true }
        return false
    }

    /// While text is being typed, undo steps through the typing. Otherwise it steps through saved changes.
    @MainActor private static var undoManager: UndoManager {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.undoManager ?? model.undo
    }

    var body: some Scene {
        Window("Tickless", id: "main") {
            InChosenLanguage { RootView() }
                .environment(model)
                .frame(minWidth: 980, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1160, height: 760)
        .commands {
            // There is no help book, so the Help menu offers a way to write in instead.
            CommandGroup(replacing: .help) { FeedbackMenuItems() }
            CommandGroup(replacing: .undoRedo) {
                Button(L("Undo")) { Self.undoManager.undo() }.keyboardShortcut("z", modifiers: .command)
                Button(L("Redo")) { Self.undoManager.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
            }
        }

        MenuBarExtra {
            InChosenLanguage { MenuBarView() }.environment(model)
        } label: {
            Label {
                // While a focus round or break runs, the menu bar counts it down instead.
                if model.focus.isRunning {
                    Text(FocusClock.countdown(model.focus.remaining)).monospacedDigit()
                } else {
                    Text(MenuBarView.short(model.todaySeconds))
                }
            } icon: {
                Image(nsImage: Brand.menuBarImage(counting: counting))
            }
            .labelStyle(.titleAndIcon)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The panel under the menu bar item: what is being tracked right now, and today's total.
struct MenuBarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    static func short(_ seconds: Double) -> String {
        L10n.total(seconds)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Wordmark(size: 15)
            VStack(alignment: .leading, spacing: 4) {
                SectionLabel(L("Tracked today"))
                Text(Self.short(model.todaySeconds))
                    .font(Brand.mono(34, .medium))
                    .tracking(-1)
                    .foregroundStyle(Brand.ink)
            }
            TrackerStatusView()
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 12)
            FocusPanel()
            Button { model.quickBar.open() } label: {
                HStack {
                    Text(L("Quick add…"))
                    Spacer()
                    if model.quickShortcut != .off { Text(model.quickShortcut.label).foregroundStyle(Brand.muted) }
                }
            }
            .buttonStyle(.brandSecondary)
            HStack(spacing: 8) {
                Button(model.paused ? L("Resume tracking") : L("Pause tracking")) {
                    model.setPaused(!model.paused)
                }
                .buttonStyle(.brandSecondary)
                Spacer()
                Button(L("Open Tickless")) {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(.brandPrimary)
                .keyboardShortcut(.defaultAction)
            }
            HStack {
                Button(L("Send feedback…")) { FeedbackMenuItems.show(.idea, openWindow: openWindow) }
                Spacer()
                Button(L("Quit Tickless")) { NSApp.terminate(nil) }
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(Brand.muted)
        }
        .padding(16)
        .frame(width: 300)
        .background(Brand.paper)
    }
}

/// The focus timer in the menu bar panel: a start button, or the round under way.
struct FocusPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let focus = model.focus!
        if let phase = focus.phase {
            HStack(spacing: 12) {
                FocusDial(remaining: 1 - focus.progress,
                          style: focus.isPaused ? .paused : (phase.isBreak ? .onBreak : .live))
                    .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    SectionLabel(focus.isPaused ? L("\(L10n.text(phase.label)) · paused") : L10n.text(phase.label))
                    Text(FocusClock.countdown(focus.remaining))
                        .font(Brand.mono(20, .medium))
                        .monospacedDigit()
                        .foregroundStyle(focus.isPaused ? Brand.muted : Brand.ink)
                }
                Spacer()
                Button { focus.togglePause() } label: {
                    Image(systemName: focus.isPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(.brandIcon)
                .help(focus.isPaused ? L("Resume") : L("Pause"))
                Button { phase.isBreak ? focus.skipBreak() : focus.stop() } label: {
                    Image(systemName: phase.isBreak ? "forward.end.fill" : "stop.fill")
                }
                .buttonStyle(.brandIcon)
                .help(phase.isBreak ? L("Skip break") : L("Stop this round"))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 12)
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    SectionLabel(L("Focus"))
                    Text(L("Round length: \(L10n.count(focus.plan.focusMinutes, .minutes))"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Brand.ink)
                }
                Spacer()
                Button(L("Start focus")) { focus.startFocus() }
                    .buttonStyle(.brandSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 12)
        }
    }
}

/// What the tracker is doing: a state label, then what it is looking at.
/// The signal dot shows only while time is being counted.
struct TrackerStatusView: View {
    @Environment(AppModel.self) private var model

    private var content: (live: Bool, label: String, title: String, detail: String) {
        switch model.trackerState {
        case .starting:
            return (false, L("Starting"), L("Getting ready"), "")
        case .tracking(let sample):
            let detail = sample.title.isEmpty ? hostOf(sample.url) : sample.title
            return (true, L("Recording"), sample.app, detail)
        case .idle:
            return (false, L("Idle"), L("Not counting"), L("Until you are back"))
        case .paused:
            return (false, L("Paused"), L("Nothing is being recorded"), "")
        case .asleep:
            return (false, L("Asleep"), L("Screen locked or asleep"), "")
        case .excluded:
            return (false, L("Not recorded"), L("On your never-track list"), "")
        case .privateBrowsing:
            return (false, L("Not recorded"), L("Private browsing window"), "")
        }
    }

    var body: some View {
        let c = content
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle()
                    .fill(c.live ? Brand.signal : Color.clear)
                    .overlay(Circle().strokeBorder(c.live ? Brand.signal : Brand.muted, lineWidth: 1.5))
                    .frame(width: 8, height: 8)
                SectionLabel(c.label)
            }
            Text(c.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Brand.ink).lineLimit(1)
            if !c.detail.isEmpty {
                Text(c.detail).font(.caption).foregroundStyle(Brand.muted).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
