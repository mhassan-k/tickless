import AppKit
import Observation
import SwiftUI

/// State the app can be driven with while it photographs itself: where the pointer "is" on
/// the timeline, whether blocks are open, what Activities shows. Unused in normal runs.
@MainActor
@Observable
final class DemoStage {
    static let shared = DemoStage()
    /// Hour of the day (10.5 = 10:30) the timeline's hover card is shown at.
    var hoverHour: Double? = DebugSnapshots.hoverHour
    var openBlocks = DebugSnapshots.hoverHour != nil
    var activitiesByApp = false
    var search = ""
    var reportsLower = false
    /// Overrides the timeline's colour choice, so a capture does not depend on the saved one.
    var coloring: TimelineColoring? = DebugSnapshots.active ? .app : nil
    /// Hours of the day the timeline starts zoomed to, from TICKLESS_SNAPSHOT_ZOOM=1.5-3.5.
    var zoomHours: ClosedRange<Double>? = DebugSnapshots.zoomHours
}

/// Development aid: launched with TICKLESS_SNAPSHOT_DIR set, the app walks through its
/// screens, saves a PNG of each into that folder and quits. The app draws its own window,
/// so this needs no screen-recording permission.
enum DebugSnapshots {
    private static let env = ProcessInfo.processInfo.environment
    /// True while the app is only taking pictures of itself; permission notices are left out of them.
    static let active = !(env["TICKLESS_SNAPSHOT_DIR"] ?? "").isEmpty || tourDir != nil
    /// TICKLESS_TOUR_DIR=<folder> walks through the app like a short film: it saves numbered
    /// frames and a tour.json with a caption and duration for each. scripts/make-demo.swift
    /// turns that folder into the animation in the README.
    static let tourDir: String? = env["TICKLESS_TOUR_DIR"].flatMap { $0.isEmpty ? nil : $0 }
    /// TICKLESS_SNAPSHOT_HOVER=10.5 shows the timeline's hover card at 10:30 and opens every block,
    /// so those states can be captured without a pointer.
    nonisolated static let hoverHour: Double? = ProcessInfo.processInfo.environment["TICKLESS_SNAPSHOT_DIR"] == nil
        ? nil : ProcessInfo.processInfo.environment["TICKLESS_SNAPSHOT_HOVER"].flatMap(Double.init)

    nonisolated static let zoomHours: ClosedRange<Double>? = {
        let env = ProcessInfo.processInfo.environment
        guard env["TICKLESS_SNAPSHOT_DIR"] != nil,
              let parts = env["TICKLESS_SNAPSHOT_ZOOM"]?.split(separator: "-").compactMap({ Double($0) }),
              parts.count == 2, parts[0] < parts[1] else { return nil }
        return parts[0]...parts[1]
    }()

    @MainActor
    static func runIfRequested(model: AppModel) {
        if let tourDir {
            placeWindow()
            runTour(model: model, dir: tourDir)
            return
        }
        guard let dir = ProcessInfo.processInfo.environment["TICKLESS_SNAPSHOT_DIR"], !dir.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        if ProcessInfo.processInfo.environment["TICKLESS_APPEARANCE"] == "dark" {
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
        placeWindow()
        let panes = Pane.allCases
        func step(_ index: Int) {
            guard index < panes.count else {
                captureBrandPieces(model: model, dir: dir)
                captureQuickBar(model: model, dir: dir)
                return
            }
            model.pane = panes[index]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                capture(to: "\(dir)/\(index + 1)-\(panes[index].rawValue).png")
                step(index + 1)
            }
        }
        // The window is placed and sized after a second; give the first screen time to lay out again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { step(0) }
    }

    /// TICKLESS_SNAPSHOT_SIZE=1160x1500 captures a taller window, to see below the fold.
    /// The window is moved to the sharpest display first, so text is drawn at full resolution.
    @MainActor
    private static func placeWindow() {
        let size = env["TICKLESS_SNAPSHOT_SIZE"]?.split(separator: "x").compactMap { Double($0) } ?? []
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard let window = NSApp.windows.first(where: { $0.styleMask.contains(.titled) }) else { return }
            if size.count == 2 { window.setContentSize(NSSize(width: size[0], height: size[1])) }
            if let screen = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor }) {
                let area = screen.visibleFrame
                window.setFrameTopLeftPoint(NSPoint(x: area.minX + 40, y: area.maxY - 20))
            }
        }
    }

    // MARK: Tour

    private struct TourStep {
        let caption: String
        let seconds: Double
        /// Time to let the screen settle before the frame is taken.
        var settle: Double = 0.9
        /// Photograph the menu bar panel instead of the main window.
        var panel = false
        let apply: @MainActor (AppModel, DemoStage) -> Void
    }

    @MainActor
    private static func tourSteps() -> [TourStep] {
        let pointing = "Point at any moment to see the app, the tab and the project."
        var steps: [TourStep] = [
            TourStep(caption: "The day records itself. There is no timer to start.", seconds: 2.8, settle: 1.6) { model, stage in
                model.pane = .day
                stage.hoverHour = nil
                stage.openBlocks = false
            },
        ]
        for hour in [9.3, 9.75, 10.2, 10.45, 10.9, 11.4] {
            steps.append(TourStep(caption: pointing, seconds: 1.0, settle: 0.5) { _, stage in stage.hoverHour = hour })
        }
        steps += [
            TourStep(caption: "Pinch, or press Command plus, to zoom into any part of the day.", seconds: 2.6, settle: 0.8) { _, stage in
                stage.hoverHour = nil
                stage.zoomHours = 9.0...11.5
            },
            TourStep(caption: "Closer in, the labels count every five minutes.", seconds: 3.0, settle: 0.8) { _, stage in
                stage.zoomHours = 9.75...10.75
                stage.hoverHour = 10.2
            },
            TourStep(caption: "Colour the day by app, or by project.", seconds: 2.6, settle: 0.8) { _, stage in
                stage.hoverHour = nil
                stage.zoomHours = nil
                stage.coloring = .project
            },
            TourStep(caption: "Open a block to see every window and tab inside it.", seconds: 3.0) { _, stage in
                stage.coloring = .app
                stage.openBlocks = true
            },
            TourStep(caption: "A focus timer if you want one. Each round shows where the time went.", seconds: 3.6, settle: 1.4) { model, stage in
                stage.openBlocks = false
                model.pane = .focus
            },
            TourStep(caption: "The same day four ways: websites, apps, windows and keywords.", seconds: 3.4, settle: 1.4) { model, stage in
                model.pane = .activities
            },
            TourStep(caption: "Search, then drill into any app.", seconds: 3.0, settle: 1.4) { _, stage in
                stage.activitiesByApp = true
                stage.search = "github"
            },
            TourStep(caption: "The week at a glance, stacked by project.", seconds: 3.0, settle: 1.6) { model, stage in
                stage.search = ""
                stage.activitiesByApp = false
                model.pane = .reports
            },
            TourStep(caption: "When you work: time of day and days of the week.", seconds: 3.4, settle: 1.4) { _, stage in
                stage.reportsLower = true
            },
            TourStep(caption: "Turn tracked time into entries you can bill.", seconds: 3.0, settle: 1.4) { model, stage in
                stage.reportsLower = false
                model.pane = .billing
            },
            TourStep(caption: "Rules file your time for you.", seconds: 3.0, settle: 1.4) { model, _ in model.pane = .projects },
            TourStep(caption: "Connect an AI assistant, or let one write the summary.", seconds: 3.4, settle: 1.4) { model, _ in model.pane = .integrations },
            TourStep(caption: "Everything stays on this Mac unless you ask.", seconds: 3.0, settle: 1.4) { model, _ in model.pane = .settings },
            TourStep(caption: "And it lives in the menu bar, out of the way.", seconds: 3.0, settle: 0.4, panel: true) { _, _ in },
            TourStep(caption: "Dark mode has its own palette.", seconds: 3.4, settle: 2.0) { model, stage in
                NSApp.appearance = NSAppearance(named: .darkAqua)
                model.pane = .day
                stage.hoverHour = 10.45
            },
        ]
        return steps
    }

    @MainActor
    private static func runTour(model: AppModel, dir: String) {
        let steps = tourSteps()
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            var manifest: [[String: Any]] = []
            for (index, step) in steps.enumerated() {
                step.apply(model, DemoStage.shared)
                try? await Task.sleep(for: .seconds(step.settle))
                let name = String(format: "%03d.png", index + 1)
                if step.panel {
                    let panel = ImageRenderer(content: InChosenLanguage { MenuBarView() }.environment(model))
                    panel.scale = 2
                    write(panel.nsImage, to: "\(dir)/\(name)")
                } else {
                    capture(to: "\(dir)/\(name)")
                }
                manifest.append(["file": name, "caption": step.caption, "seconds": step.seconds])
            }
            if let data = try? JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted]) {
                try? data.write(to: URL(fileURLWithPath: "\(dir)/tour.json"))
            }
            NSApp.terminate(nil)
        }
    }

    /// The pieces that live outside the main window: the menu bar panel and both menu bar icons.
    @MainActor
    private static func captureBrandPieces(model: AppModel, dir: String) {
        let panel = ImageRenderer(content: InChosenLanguage { MenuBarView() }.environment(model))
        panel.scale = 2
        write(panel.nsImage, to: "\(dir)/\(Pane.allCases.count + 1)-menubar-panel.png")
        let icons = ImageRenderer(content: HStack(spacing: 12) {
            Image(nsImage: Brand.menuBarImage(counting: true))
            Image(nsImage: Brand.menuBarImage(counting: false))
        }.padding(8).background(Color.white))
        icons.scale = 8
        write(icons.nsImage, to: "\(dir)/\(Pane.allCases.count + 2)-menubar-icons.png")
    }

    /// TICKLESS_SNAPSHOT_QUICK="Acme call 2-3pm|delete it" shows the quick bar with each line in turn. Then the app quits.
    @MainActor
    private static func captureQuickBar(model: AppModel, dir: String) {
        let lines = (env["TICKLESS_SNAPSHOT_QUICK"] ?? "").split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        Task { @MainActor in
            for (index, line) in lines.enumerated() {
                model.quickBar.open()
                model.quickBar.line = line
                try? await Task.sleep(for: .seconds(0.6))
                if let view = model.quickBar.panel?.contentView, let rep = retinaRep(for: view.bounds.size) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/quick-\(index + 1).png"))
                }
                model.quickBar.close()
            }
            NSApp.terminate(nil)
        }
    }

    private static func write(_ image: NSImage?, to path: String) {
        guard let tiff = image?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return }
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// Always two pixels per point, so captures are sharp even when the window sits on a 1x display.
    private static func retinaRep(for size: NSSize) -> NSBitmapImageRep? {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        rep?.size = size
        return rep
    }

    @MainActor
    private static func capture(to path: String) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }),
              let view = window.contentView?.superview ?? window.contentView,
              let rep = retinaRep(for: view.bounds.size) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
