import Foundation

/// What the focus timer is counting down: work, or a break between rounds.
public enum FocusPhase: String, Codable, Sendable, CaseIterable {
    case focus, shortBreak, longBreak

    public var isBreak: Bool { self != .focus }

    public var label: String {
        switch self {
        case .focus: return "Focus"
        case .shortBreak: return "Short break"
        case .longBreak: return "Long break"
        }
    }
}

/// How long each part of a cycle lasts, and how many focus rounds come before the long break.
public struct FocusPlan: Codable, Equatable, Sendable {
    public var focusMinutes: Int
    public var shortBreakMinutes: Int
    public var longBreakMinutes: Int
    public var roundsBeforeLongBreak: Int

    public static let standard = FocusPlan(focusMinutes: 25, shortBreakMinutes: 5, longBreakMinutes: 15,
                                           roundsBeforeLongBreak: 4)

    public init(focusMinutes: Int, shortBreakMinutes: Int, longBreakMinutes: Int, roundsBeforeLongBreak: Int) {
        self.focusMinutes = focusMinutes
        self.shortBreakMinutes = shortBreakMinutes
        self.longBreakMinutes = longBreakMinutes
        self.roundsBeforeLongBreak = roundsBeforeLongBreak
    }

    /// Every length is kept between one minute and three hours, and a cycle has one to eight rounds.
    public var clamped: FocusPlan {
        func minutes(_ m: Int) -> Int { min(180, max(1, m)) }
        return FocusPlan(focusMinutes: minutes(focusMinutes), shortBreakMinutes: minutes(shortBreakMinutes),
                         longBreakMinutes: minutes(longBreakMinutes),
                         roundsBeforeLongBreak: min(8, max(1, roundsBeforeLongBreak)))
    }

    public func seconds(for phase: FocusPhase) -> Double {
        switch phase {
        case .focus: return Double(focusMinutes) * 60
        case .shortBreak: return Double(shortBreakMinutes) * 60
        case .longBreak: return Double(longBreakMinutes) * 60
        }
    }

    /// The break that follows a finished focus round. `finishedRounds` counts that round.
    public func breakAfter(finishedRounds: Int) -> FocusPhase {
        let every = max(1, roundsBeforeLongBreak)
        return finishedRounds > 0 && finishedRounds % every == 0 ? .longBreak : .shortBreak
    }
}

/// One running countdown. Time is read from the clock each time it is asked for,
/// so a timer saved before quitting or sleeping still reads correctly afterwards.
public struct FocusTimer: Codable, Equatable, Sendable {
    public var phase: FocusPhase
    /// Seconds this phase is meant to last.
    public var duration: Double
    public var startedAt: Double
    /// Set while the countdown is paused.
    public var pausedAt: Double?
    /// Seconds spent paused so far, not counting a pause still going on.
    public var pausedTotal: Double
    /// What the person said they would work on. Empty for breaks.
    public var intent: String

    public init(phase: FocusPhase, duration: Double, startedAt: Double, intent: String = "") {
        self.phase = phase
        self.duration = max(1, duration)
        self.startedAt = startedAt
        self.pausedAt = nil
        self.pausedTotal = 0
        self.intent = intent
    }

    public var isPaused: Bool { pausedAt != nil }

    /// Seconds counted so far, leaving out time spent paused.
    public func elapsed(at now: Double) -> Double {
        let until = pausedAt ?? now
        return min(duration, max(0, until - startedAt - pausedTotal))
    }

    public func remaining(at now: Double) -> Double { max(0, duration - elapsed(at: now)) }

    /// From 0 when the phase starts to 1 when it ends.
    public func progress(at now: Double) -> Double { elapsed(at: now) / duration }

    public func isFinished(at now: Double) -> Bool { remaining(at: now) <= 0 }

    /// When the countdown reaches zero, if nothing pauses it.
    public var endsAt: Double { startedAt + pausedTotal + duration }

    public mutating func pause(at now: Double) {
        guard pausedAt == nil, !isFinished(at: now) else { return }
        pausedAt = now
    }

    public mutating func resume(at now: Double) {
        guard let pausedAt else { return }
        pausedTotal += max(0, now - pausedAt)
        self.pausedAt = nil
    }

    /// Adds time to the countdown, for "five more minutes".
    public mutating func extend(by seconds: Double) {
        duration = max(1, duration + seconds)
    }
}

/// A focus round that has ended, finished or stopped early.
public struct FocusSession: Identifiable, Hashable, Sendable {
    public var id: Int64
    public var start: Double
    public var end: Double
    /// The length it was set to run, in seconds.
    public var planned: Double
    /// Seconds actually counted, which leaves out pauses.
    public var focused: Double
    public var intent: String
    /// True when the countdown reached zero, false when it was stopped.
    public var completed: Bool

    public init(id: Int64, start: Double, end: Double, planned: Double, focused: Double,
                intent: String, completed: Bool) {
        self.id = id
        self.start = start
        self.end = end
        self.planned = planned
        self.focused = focused
        self.intent = intent
        self.completed = completed
    }
}

/// What the tracker saw during a focus round: where the time went, how often the
/// front app changed, and how long nothing was counted.
public struct FocusReview: Equatable, Sendable {
    public struct Share: Equatable, Sendable {
        public var key: String
        public var name: String
        public var seconds: Double
    }

    /// Apps by time in front, most first.
    public var apps: [Share]
    public var trackedSeconds: Double
    /// Seconds of the round with nothing recorded: away, idle, locked or paused.
    public var awaySeconds: Double
    /// Times the front app changed to a different one.
    public var switches: Int

    /// The share of tracked time spent in the app used most, from 0 to 1.
    public var mainShare: Double {
        guard trackedSeconds > 0, let first = apps.first else { return 0 }
        return first.seconds / trackedSeconds
    }

    public static func build(from start: Double, to end: Double, activities: [Activity]) -> FocusReview {
        var seconds: [String: Double] = [:]
        var names: [String: String] = [:]
        var tracked = 0.0
        var switches = 0
        var previous: String?
        for activity in activities.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            let length = min(activity.end, end) - max(activity.start, start)
            guard length > 0 else { continue }
            let key = AppColors.key(for: activity)
            seconds[key, default: 0] += length
            names[key] = activity.app
            tracked += length
            if let previous, previous != key { switches += 1 }
            previous = key
        }
        let apps = seconds
            .map { Share(key: $0.key, name: names[$0.key] ?? $0.key, seconds: $0.value) }
            .sorted { ($0.seconds, $1.name) > ($1.seconds, $0.name) }
        return FocusReview(apps: apps, trackedSeconds: tracked,
                           awaySeconds: max(0, (end - start) - tracked), switches: switches)
    }
}

public enum FocusClock {
    /// "25:00", "4:05", "1:02:05". Rounds up, so a countdown reads 0:00 only once it is over.
    public static func countdown(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
