import Foundation

/// Turns a stream of samples into activity rows: consecutive samples of the same
/// app, title, document and URL extend one row; anything else starts a new one.
public final class ActivityRecorder {
    private let store: DataStore
    private let calendar: Calendar
    public var engine: RulesEngine
    /// Samples further apart than this are not joined (the Mac slept, capture stalled, …).
    public var maxGap: Double = 10

    private struct Current {
        let id: Int64
        let key: String
        let start: Double
        var lastSeen: Double
    }
    private var current: Current?

    public init(store: DataStore, engine: RulesEngine, calendar: Calendar = .current) {
        self.store = store
        self.engine = engine
        self.calendar = calendar
    }

    private func startOfDay(_ time: Double) -> Double {
        calendar.startOfDay(for: Date(timeIntervalSince1970: time)).timeIntervalSince1970
    }

    /// Records one sample. Returns true when a new activity row was started.
    @discardableResult
    public func record(_ sample: Sample) -> Bool {
        let key = [sample.bundleID, sample.title, sample.url, sample.path].joined(separator: "\u{1}")
        var start = sample.time

        if var c = current {
            let contiguous = sample.time - c.lastSeen <= maxGap && sample.time >= c.lastSeen
            let midnight = startOfDay(sample.time)
            let crossedMidnight = c.start < midnight
            if c.key == key && contiguous && !crossedMidnight {
                c.lastSeen = sample.time
                if store.extendActivity(id: c.id, end: sample.time) {
                    current = c
                    return false
                }
                // The row was ignored while it was still growing: what follows starts a new one.
                current = nil
                return startRow(sample, at: sample.time, key: key)
            }
            if contiguous && crossedMidnight {
                // Rows never span midnight: finish the old one there and continue after it.
                finish(c, at: midnight)
                start = midnight
            } else {
                finish(c, at: contiguous ? sample.time : c.lastSeen)
            }
            current = nil
        }

        return startRow(sample, at: start, key: key)
    }

    private func startRow(_ sample: Sample, at start: Double, key: String) -> Bool {
        let id = store.insertActivity(start: start, end: sample.time, sample: sample,
                                      projectID: engine.project(for: sample))
        current = Current(id: id, key: key, start: start, lastSeen: sample.time)
        return true
    }

    private func finish(_ c: Current, at end: Double) {
        if end - c.start < 0.5 {
            store.deleteActivity(id: c.id)
        } else {
            store.extendActivity(id: c.id, end: end)
        }
    }

    /// Stops the current activity: tracking paused, screen locked, excluded app in front.
    /// Time up to `time` still counts when it directly follows the last sample.
    public func close(at time: Double? = nil) {
        guard let c = current else { return }
        current = nil
        if let time, time >= c.lastSeen, time - c.lastSeen <= maxGap, c.start >= startOfDay(time) {
            finish(c, at: time)
        } else {
            finish(c, at: c.lastSeen)
        }
    }

    /// The user has been away since `lastActive`: nothing after that moment counts.
    /// Call once when idleness is detected, not on every idle tick.
    public func goIdle(lastActive: Double) {
        current = nil
        store.trimActivities(after: lastActive)
    }
}
