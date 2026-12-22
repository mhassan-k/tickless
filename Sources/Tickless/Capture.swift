import AppKit
import ApplicationServices
import IOKit.pwr_mgt
import TicklessCore

struct FrontApp {
    let pid: pid_t
    let bundleID: String
    let name: String
}

/// How a browser can be asked for the tab in front.
enum BrowserKind {
    /// Safari's scripting dictionary: the front document.
    case safari
    /// Chrome's scripting dictionary, shared by its relatives: the active tab of the front window.
    case chromium
    /// No scripting dictionary: the address is read from the page's accessibility element.
    case webArea

    private static let safariFamilies: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]
    private static let chromiumFamilies = [
        "com.google.Chrome", "org.chromium.Chromium", "com.brave.Browser", "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "company.thebrowser.Browser", "company.thebrowser.dia",
        "ai.perplexity.comet", "com.openai.atlas", "net.imput.helium", "com.naver.Whale",
        "ru.yandex.desktop.yandex-browser",
    ]
    private static let webAreaFamilies = [
        "org.mozilla.", "app.zen-browser.zen", "io.gitlab.librewolf-community", "net.waterfox.waterfox",
        "com.duckduckgo.macos.browser", "com.kagi.kagimacOS",
    ]

    static func of(_ bundleID: String) -> BrowserKind? {
        if safariFamilies.contains(bundleID) { return .safari }
        if chromiumFamilies.contains(where: { bundleID == $0 || bundleID.hasPrefix($0 + ".") }) { return .chromium }
        if webAreaFamilies.contains(where: { bundleID.hasPrefix($0) }) { return .webArea }
        return nil
    }
}

/// Whether Tickless is getting tab addresses from a browser.
enum BrowserAccess: Equatable {
    /// Addresses are coming through.
    case reading
    /// The user said no to "Tickless wants to control <browser>".
    case denied
    /// The browser gave nothing usable; its window is read through Accessibility instead.
    case unavailable
}

enum SystemState {
    /// Seconds since the last keyboard, mouse or trackpad input.
    static func secondsSinceInput() -> Double {
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    /// True while some app (a video player, a call) is holding the display awake.
    static func displayHeldAwake() -> Bool {
        var unmanaged: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&unmanaged) == kIOReturnSuccess,
              let status = unmanaged?.takeRetainedValue() as? [String: Any] else { return false }
        let held = status["PreventUserIdleDisplaySleep"] as? Int ?? 0
        return held > 0
    }

    /// The login session right now: locked or not, and whether this user is the one in front.
    static func session() -> [String: Any]? {
        CGSessionCopyCurrentDictionary() as? [String: Any]
    }

    static var accessibilityGranted: Bool { AXIsProcessTrusted() }

    static func openPrivacySettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Makes macOS forget what it recorded for this app under one privacy heading
    /// ("Accessibility", "AppleEvents"), so it asks again. macOS ties a grant to the exact
    /// build that was approved: after an update the switch can still show on while the
    /// new build is refused, and only forgetting the old answer clears that.
    @discardableResult
    static func forgetPrivacyAnswer(_ service: String) -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", service, bundleID]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    /// Shows the system prompt that sends the user to Privacy & Security ▸ Accessibility.
    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
}

/// Reads the front window's title, document and (for browsers) the tab in front.
/// Always used from one serial queue: Accessibility and AppleScript calls can block.
/// That single-queue use, plus the lock around what other threads read, is what makes
/// the unchecked Sendable conformance sound.
final class WindowInspector: @unchecked Sendable {
    struct Info {
        var title = ""
        var path = ""
        var url = ""
        var isPrivate = false
    }

    private var scripts: [String: NSAppleScript] = [:]
    private var failures: [String: Int] = [:]
    private var urlCache: (key: String, url: String, age: Int)?
    private var tabCache: (key: String, title: String, age: Int)?

    private let lock = NSLock()
    private var access: [String: (name: String, state: BrowserAccess)] = [:]

    /// Browsers seen this session and whether their tabs can be read. Safe from any thread.
    var browserAccess: [String: (name: String, state: BrowserAccess)] {
        lock.lock(); defer { lock.unlock() }
        return access
    }

    /// Ask again for a browser the user turned down or that failed earlier.
    func retry(_ bundleID: String) {
        lock.lock(); defer { lock.unlock() }
        access[bundleID] = nil
    }

    private func state(_ bundleID: String) -> BrowserAccess? {
        lock.lock(); defer { lock.unlock() }
        return access[bundleID]?.state
    }

    private func setState(_ state: BrowserAccess, for app: FrontApp) {
        lock.lock(); defer { lock.unlock() }
        access[app.bundleID] = (app.name, state)
    }

    func inspect(_ app: FrontApp) -> Info {
        var info = Info()
        var window: AXUIElement?
        let trusted = AXIsProcessTrusted()

        if trusted {
            let element = AXUIElementCreateApplication(app.pid)
            AXUIElementSetMessagingTimeout(element, 0.4)
            // A sheet or popover can hold focus for a moment; the main window still names the work.
            window = axElement(element, kAXFocusedWindowAttribute) ?? axElement(element, kAXMainWindowAttribute)
            if let window {
                info.title = axString(window, kAXTitleAttribute)
                let document = axString(window, kAXDocumentAttribute)
                if let url = URL(string: document), url.isFileURL {
                    info.path = url.path
                }
                // Some apps leave the window untitled and name the work on the selected tab.
                if info.title.trimmingCharacters(in: .whitespaces).isEmpty {
                    info.title = cachedTabTitle(window: window, key: "\(app.pid)")
                }
            }
        }

        let kind = BrowserKind.of(app.bundleID)
        if let kind {
            if info.title.localizedCaseInsensitiveContains("Private Browsing") { info.isPrivate = true }
            var page: (url: String, title: String, isPrivate: Bool)?
            if kind != .webArea, state(app.bundleID) != .denied, state(app.bundleID) != .unavailable {
                page = scriptedPage(app)
            }
            if let page {
                info.url = page.url
                info.isPrivate = info.isPrivate || page.isPrivate
                // The tab's own title, without the browser and profile names the window adds.
                if !page.title.isEmpty { info.title = page.title }
            } else if let window, !info.isPrivate {
                info.url = cachedWebAreaURL(window: window, key: "\(app.pid)|\(info.title)")
                if kind == .webArea { setState(info.url.isEmpty ? .unavailable : .reading, for: app) }
            } else if kind == .webArea, !trusted {
                setState(.unavailable, for: app)
            }
        }
        info.title = TitleCleaner.clean(info.title, app: app.name)
        info.url = Self.cleanURL(info.url)
        return info
    }

    /// Only web and file addresses are kept; internal pages (chrome://, about:) carry nothing useful.
    static func cleanURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let scheme = URLComponents(string: trimmed)?.scheme?.lowercased(),
              ["http", "https", "file"].contains(scheme) else { return "" }
        return trimmed
    }

    // MARK: Accessibility

    private func axValue(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    private func axString(_ element: AXUIElement, _ attribute: String) -> String {
        axValue(element, attribute) as? String ?? ""
    }

    private func axElement(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = axValue(element, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    /// Firefox has no scripting dictionary, so the page URL comes from its web area element.
    /// The lookup walks the window's element tree, so it is repeated only when the title changes.
    private func cachedWebAreaURL(window: AXUIElement, key: String) -> String {
        if var cached = urlCache, cached.key == key, cached.age < 5 {
            cached.age += 1
            urlCache = cached
            return cached.url
        }
        let url = webAreaURL(in: window)
        urlCache = (key, url, 0)
        return url
    }

    /// The title of the selected tab in a window that has no title of its own.
    private func cachedTabTitle(window: AXUIElement, key: String) -> String {
        if var cached = tabCache, cached.key == key, cached.age < 5 {
            cached.age += 1
            tabCache = cached
            return cached.title
        }
        let title = selectedTabTitle(in: window)
        tabCache = (key, title, 0)
        return title
    }

    private func selectedTabTitle(in window: AXUIElement) -> String {
        var queue: [AXUIElement] = [window]
        var visited = 0
        while !queue.isEmpty && visited < 160 {
            let element = queue.removeFirst()
            visited += 1
            let children = axValue(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
            if axString(element, kAXRoleAttribute) == "AXTabGroup" {
                let tabs = axValue(element, "AXTabs") as? [AXUIElement] ?? children
                for tab in tabs {
                    let selected = (axValue(tab, kAXValueAttribute) as? NSNumber)?.boolValue ?? false
                    let title = axString(tab, kAXTitleAttribute)
                    if selected && !title.isEmpty { return title }
                }
            }
            queue.append(contentsOf: children)
        }
        return ""
    }

    private func webAreaURL(in window: AXUIElement) -> String {
        var queue: [AXUIElement] = [window]
        var visited = 0
        while !queue.isEmpty && visited < 400 {
            let element = queue.removeFirst()
            visited += 1
            if axString(element, kAXRoleAttribute) == "AXWebArea" {
                if let url = axValue(element, "AXURL") as? URL { return url.absoluteString }
                if let text = axValue(element, "AXURL") as? String { return text }
            }
            if let children = axValue(element, kAXChildrenAttribute) as? [AXUIElement] {
                queue.append(contentsOf: children)
            }
        }
        return ""
    }

    // MARK: AppleScript

    private func scriptedPage(_ app: FrontApp) -> (url: String, title: String, isPrivate: Bool)? {
        let bundleID = app.bundleID
        let script: NSAppleScript
        if let cached = scripts[bundleID] {
            script = cached
        } else {
            guard let made = NSAppleScript(source: Self.source(for: bundleID)) else { return nil }
            scripts[bundleID] = made
            script = made
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            if (error[NSAppleScript.errorNumber] as? Int) == -1743 {
                setState(.denied, for: app)
            } else {
                // A browser that does not understand the request is read through Accessibility instead.
                failures[bundleID, default: 0] += 1
                if failures[bundleID, default: 0] >= 3 { setState(.unavailable, for: app) }
            }
            return nil
        }
        failures[bundleID] = 0
        let parts = (result.stringValue ?? "").components(separatedBy: "\n")
        guard parts.count >= 3 else { return nil }
        setState(.reading, for: app)
        return (parts[0], parts[2...].joined(separator: " "), parts[1] == "incognito")
    }

    private static func source(for bundleID: String) -> String {
        if BrowserKind.of(bundleID) == .safari {
            return """
            with timeout of 3 seconds
            tell application id "\(bundleID)"
                if (count of documents) is 0 then return ""
                set d to front document
                set u to ""
                set t to ""
                try
                    set u to (URL of d) as text
                end try
                try
                    set t to (name of d) as text
                end try
                return u & linefeed & "normal" & linefeed & t
            end tell
            end timeout
            """
        }
        return """
        with timeout of 3 seconds
        tell application id "\(bundleID)"
            if (count of windows) is 0 then return ""
            set w to front window
            set m to "normal"
            set u to ""
            set t to ""
            try
                set m to (mode of w) as text
            end try
            try
                if (incognito of w) is true then set m to "incognito"
            end try
            try
                set u to (URL of active tab of w) as text
            end try
            try
                set t to (title of active tab of w) as text
            end try
            return u & linefeed & m & linefeed & t
        end tell
        end timeout
        """
    }
}

/// Tells the tracker the moment the front app changes window, tab or title, so a switch is
/// recorded when it happens instead of at the next two-second sample. Main thread only.
final class FocusWatcher {
    private var observer: AXObserver?
    private var pid: pid_t = 0
    var onChange: (() -> Void)?

    func watch(pid: pid_t) {
        if pid == self.pid && observer != nil { return }
        stop()
        guard AXIsProcessTrusted() else { return }
        var made: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            Unmanaged<FocusWatcher>.fromOpaque(context).takeUnretainedValue().onChange?()
        }
        guard AXObserverCreate(pid, callback, &made) == .success, let made else { return }
        let app = AXUIElementCreateApplication(pid)
        let context = Unmanaged.passUnretained(self).toOpaque()
        // Registered on the application, these arrive for every window it has.
        for name in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification, kAXTitleChangedNotification] {
            AXObserverAddNotification(made, app, name as CFString, context)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .commonModes)
        observer = made
        self.pid = pid
    }

    func stop() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        pid = 0
    }

    deinit { stop() }
}
