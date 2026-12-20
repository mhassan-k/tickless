import AppKit
import SwiftUI

/// Development aid: launched with TICKLESS_SNAPSHOT_DIR set, the app walks through its
/// screens, saves a PNG of each into that folder and quits. The app draws its own window,
/// so this needs no screen-recording permission.
enum DebugSnapshots {
    private static let env = ProcessInfo.processInfo.environment
    /// True while the app is only taking pictures of itself; permission notices are left out of them.
    static let active = !(env["TICKLESS_SNAPSHOT_DIR"] ?? "").isEmpty
    /// TICKLESS_SNAPSHOT_HOVER=10.5 shows the timeline's hover card at 10:30 and opens every block,
    /// so those states can be captured without a pointer.
    static let hoverHour: Double? = env["TICKLESS_SNAPSHOT_DIR"] == nil ? nil : env["TICKLESS_SNAPSHOT_HOVER"].flatMap(Double.init)

    @MainActor
    static func runIfRequested(model: AppModel) {
        guard let dir = ProcessInfo.processInfo.environment["TICKLESS_SNAPSHOT_DIR"], !dir.isEmpty else { return }
        if ProcessInfo.processInfo.environment["TICKLESS_APPEARANCE"] == "dark" {
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
        // TICKLESS_SNAPSHOT_SIZE=1160x1500 captures a taller window, to see below the fold.
        // The window is moved to the sharpest display first, so text is drawn at full resolution.
        let size = env["TICKLESS_SNAPSHOT_SIZE"]?.split(separator: "x").compactMap { Double($0) } ?? []
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard let window = NSApp.windows.first(where: { $0.styleMask.contains(.titled) }) else { return }
            if size.count == 2 { window.setContentSize(NSSize(width: size[0], height: size[1])) }
            if let screen = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor }) {
                let area = screen.visibleFrame
                window.setFrameTopLeftPoint(NSPoint(x: area.minX + 40, y: area.maxY - 20))
            }
        }
        let panes = Pane.allCases
        func step(_ index: Int) {
            guard index < panes.count else {
                captureBrandPieces(model: model, dir: dir)
                NSApp.terminate(nil)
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

    /// The pieces that live outside the main window: the menu bar panel and both menu bar icons.
    @MainActor
    private static func captureBrandPieces(model: AppModel, dir: String) {
        let panel = ImageRenderer(content: MenuBarView().environment(model))
        panel.scale = 2
        write(panel.nsImage, to: "\(dir)/7-menubar-panel.png")
        let icons = ImageRenderer(content: HStack(spacing: 12) {
            Image(nsImage: Brand.menuBarImage(counting: true))
            Image(nsImage: Brand.menuBarImage(counting: false))
        }.padding(8).background(Color.white))
        icons.scale = 8
        write(icons.nsImage, to: "\(dir)/8-menubar-icons.png")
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
