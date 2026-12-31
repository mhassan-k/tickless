import AppKit
import Observation
import SwiftUI
import TicklessCore

/// The line that opens over any app to add or change time. Nothing is saved before Return.
@MainActor
@Observable
final class QuickBar {
    enum Stage { case typing, confirmingDelete, saved, failed }

    var line = "" {
        didSet {
            guard line != oldValue else { return }
            read()
        }
    }
    private(set) var reading: QuickReading = .empty
    /// Goes up each time the bar has opened, to put the cursor in the field.
    private(set) var opened = 0
    private(set) var stage: Stage = .typing
    /// Which of the projects offered is picked, when a name fits more than one.
    var choice = 0

    /// How many projects are listed when a name fits several. A longer path narrows it down.
    static let mostChoices = 5

    @ObservationIgnored private unowned let model: AppModel
    @ObservationIgnored private(set) var panel: NSPanel?

    init(model: AppModel) {
        self.model = model
    }

    func toggle() { panel?.isVisible == true ? close() : open() }

    func open() {
        line = ""
        read()
        let panel = panel ?? QuickPanel { [weak self] in self?.close() }
        self.panel = panel
        // Built again each time, so the field takes the focus and the language is current.
        panel.contentView = NSHostingView(rootView: InChosenLanguage { QuickBarView(bar: self) }.environment(model))
        let pointer = NSEvent.mouseLocation
        if let area = (NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main)?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: area.midX - panel.frame.width / 2, y: area.maxY - area.height * 0.2))
        }
        // The app in front stays in front, so this does not count as time in Tickless.
        panel.makeKeyAndOrderFront(nil)
        // A field can take the focus only once its window has the keyboard.
        Task { opened += 1 }
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
        panel.contentView = nil
    }

    private func read() {
        stage = .typing
        choice = 0
        reading = QuickParser(tree: model.tree, lastEntry: model.lastEntry()).read(line)
    }

    /// Moves the pick among the projects offered. False when there is nothing to pick.
    func pick(_ step: Int) -> Bool {
        guard case .whichProject(_, let choices) = reading else { return false }
        choice = min(min(choices.count, Self.mostChoices) - 1, max(0, choice + step))
        return true
    }

    func submit() {
        guard stage != .saved else { return }
        switch reading {
        case .ready(let command): run(command)
        case .whichProject(let command, let choices): run(command.filed(under: choices[choice]))
        case .empty, .noProject, .noLastEntry, .badTime, .unknown: break
        }
    }

    private func run(_ command: QuickCommand) {
        var worked = true
        switch command {
        case .add(let entry):
            worked = model.add(entry)
        case .change(let old, let new):
            guard old != new else { return }
            guard isCurrent(old) else { return read() }
            worked = model.update(new)
        case .delete(let entry):
            guard isCurrent(entry) else { return read() }
            guard stage == .confirmingDelete else {
                stage = .confirmingDelete
                AccessibilityNotification.Announcement(L("Delete this entry? Press Return again.")).post()
                return
            }
            worked = model.deleteEntries([entry.id])
        case .startFocus:
            guard model.focus.phase != .focus else { return }
            model.focus.startFocus()
        case .setPaused(let paused):
            model.setPaused(paused)
        }
        guard worked else {
            stage = .failed
            AccessibilityNotification.Announcement(L("Tickless could not save this. Press Return to try again.")).post()
            return
        }
        stage = .saved
        AccessibilityNotification.Announcement(L("Done")).post()
        let done = line
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            if stage == .saved, line == done { close() }
        }
    }

    /// False when the entry changed after the preview was drawn, for example through an assistant.
    private func isCurrent(_ entry: TimeEntry) -> Bool { model.store.entries(ids: [entry.id]) == [entry] }
}

/// Takes the keyboard without making Tickless the app in front. It closes when the keyboard goes elsewhere.
private final class QuickPanel: NSPanel {
    private let onLeave: () -> Void

    init(onLeave: @escaping () -> Void) {
        self.onLeave = onLeave
        super.init(contentRect: NSRect(x: 0, y: 0, width: 660, height: 360),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onLeave() }

    override func resignKey() {
        super.resignKey()
        onLeave()
    }
}
