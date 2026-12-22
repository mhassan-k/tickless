import Foundation

/// Whether someone is at this Mac's login session, read fresh on every sample.
///
/// Sleep, wake and lock notifications can arrive late, out of order or in a burst when
/// the app is next opened, so they only prompt a fresh look and never decide on their own.
/// A missing or unreadable answer counts as present: tracking must never stay stuck off.
public enum Presence {
    /// `session` is what `CGSessionCopyCurrentDictionary()` returns.
    public static func isAway(session: [String: Any]?) -> Bool {
        guard let session else { return false }
        if (session["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue == true { return true }
        // Another user is in front after fast user switching.
        if let onConsole = session["kCGSSessionOnConsoleKey"] as? NSNumber, !onConsole.boolValue { return true }
        return false
    }
}

/// One window capture at a time. A capture that hangs (a browser still waking up, say)
/// is given up after `timeout` instead of stopping tracking until it returns.
public struct CaptureSlot {
    public var timeout: Double
    private var running: (id: Int, since: Double)?
    private var lastID = 0

    public init(timeout: Double = 6) {
        self.timeout = timeout
    }

    /// Starts a capture and returns its id, or nil while another one is still running.
    public mutating func begin(at time: Double) -> Int? {
        if running != nil { return nil }
        lastID += 1
        running = (lastID, time)
        return lastID
    }

    /// True while a capture has been running longer than `timeout`.
    public func isStalled(at time: Double) -> Bool {
        guard let running else { return false }
        return time - running.since >= timeout
    }

    /// Frees the slot. Returns true when the result is still wanted, false when it came
    /// back too late to describe the moment it was taken for.
    public mutating func finish(_ id: Int, at time: Double) -> Bool {
        guard let current = running, current.id == id else { return false }
        running = nil
        return time - current.since < timeout
    }
}
