import AppKit
import Foundation
import TicklessCore

/// Crash logs macOS keeps for Tickless. They are only ever shown in Finder, for the person
/// to read and attach themselves; Tickless never reads them into a report.
enum CrashReports {
    private static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/DiagnosticReports", isDirectory: true)
    }

    /// The newest Tickless crash log from the last 30 days, if there is one.
    static func latest(within days: Double = 30) -> (url: URL, date: Date)? {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return nil }
        let cutoff = Date().addingTimeInterval(-days * 86400)
        return files
            .filter { $0.lastPathComponent.hasPrefix("Tickless") && ["ips", "crash"].contains($0.pathExtension) }
            .compactMap { url -> (url: URL, date: Date)? in
                guard let date = try? url.resourceValues(forKeys: Set(keys)).contentModificationDate,
                      date >= cutoff else { return nil }
                return (url, date)
            }
            .max { $0.date < $1.date }
    }

    static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

extension AppModel {
    /// Opens the feedback window over the main window.
    func openFeedback(_ kind: FeedbackKind = .idea) {
        feedbackKind = kind
    }

    /// Counts a visit to a screen, for feedback reports. Not counted while the app photographs itself.
    func noteScreenOpened(_ pane: Pane) {
        guard !DebugSnapshots.active else { return }
        store.noteScreenOpened(pane.rawValue)
    }

    /// A report with nothing written yet, filled with what Tickless knows right now.
    func feedbackReport(_ kind: FeedbackKind) -> FeedbackReport {
        FeedbackReport(kind: kind, message: "", context: feedbackContext(), usage: store.usageSummary())
    }

    private func feedbackContext() -> FeedbackContext {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "development build"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let macOS = os.patchVersion == 0
            ? "\(os.majorVersion).\(os.minorVersion)"
            : "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        #if arch(arm64)
        let architecture = "Apple silicon"
        #else
        let architecture = "Intel"
        #endif
        let browserLines = browsers.map { browser -> String in
            switch browser.access {
            case .reading: return "\(browser.name) reading addresses"
            case .denied: return "\(browser.name) not allowed"
            case .unavailable: return "\(browser.name) titles only"
            }
        }
        return FeedbackContext(
            appVersion: version, macOS: macOS, architecture: architecture, paused: paused,
            idleMinutes: idleMinutes, countMediaAsActive: countMediaAsActive, opensAtLogin: opensAtLogin,
            accessibilityGranted: accessibilityGranted, browsers: browserLines,
            screens: Pane.allCases.map { (id: $0.rawValue, label: $0.label) },
            lastCrash: CrashReports.latest()?.date.timeIntervalSince1970)
    }
}
