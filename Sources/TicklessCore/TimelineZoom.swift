import Foundation

/// A stretch of time shown across the day's timeline.
public struct TimeWindow: Equatable, Sendable {
    public var lo: Double
    public var hi: Double
    public var span: Double { hi - lo }

    public init(lo: Double, hi: Double) {
        self.lo = lo
        self.hi = hi
    }
}

/// Zooming and panning the day's timeline, kept inside the hours the day shows when it fits.
public enum TimelineZoom {
    /// The closest view: half an hour across the whole strip.
    public static let minSpan: Double = 1800

    /// Moves `window` inside `bounds` without changing its length, unless it is longer.
    public static func clamp(_ window: TimeWindow, to bounds: TimeWindow) -> TimeWindow {
        let span = min(max(window.span, min(minSpan, bounds.span)), bounds.span)
        var lo = window.lo
        if lo + span > bounds.hi { lo = bounds.hi - span }
        if lo < bounds.lo { lo = bounds.lo }
        return TimeWindow(lo: lo, hi: lo + span)
    }

    /// Zooms by `factor` (above 1 zooms in) keeping `anchor` at the same place on the strip.
    public static func zoom(_ window: TimeWindow, by factor: Double, anchor: Double,
                            bounds: TimeWindow) -> TimeWindow {
        guard factor > 0, window.span > 0 else { return window }
        let span = min(max(window.span / factor, min(minSpan, bounds.span)), bounds.span)
        let fraction = min(max((anchor - window.lo) / window.span, 0), 1)
        let lo = anchor - fraction * span
        return clamp(TimeWindow(lo: lo, hi: lo + span), to: bounds)
    }

    /// Slides the window later (positive) or earlier (negative).
    public static func pan(_ window: TimeWindow, by seconds: Double, bounds: TimeWindow) -> TimeWindow {
        clamp(TimeWindow(lo: window.lo + seconds, hi: window.hi + seconds), to: bounds)
    }

    /// True when the window shows less than the whole of `bounds`.
    public static func isZoomed(_ window: TimeWindow, in bounds: TimeWindow) -> Bool {
        window.span < bounds.span - 1
    }

    /// The gap between time labels: the finest one that leaves room for a label.
    /// Hours need less room than "2:15", which is why the two have their own spacing.
    public static func tickStep(pointsPerSecond: Double, hourSpacing: Double = 44,
                                minuteSpacing: Double = 56) -> Double {
        let steps: [Double] = [300, 600, 900, 1800, 3600, 7200, 10800, 14400, 21600]
        for step in steps {
            let needed = step < 3600 ? minuteSpacing : hourSpacing
            if step * pointsPerSecond >= needed { return step }
        }
        return steps.last!
    }
}
