import Foundation

/// Moving an entry, or one of its edges, along the timeline.
public enum EntryDrag {
    public enum Part { case start, whole, end }

    private static let step = 300.0

    private static func snap(_ time: Double) -> Double { (time / step).rounded() * step }

    /// The entry after dragging it by `seconds`. It lands on five-minute marks, stays inside `day`
    /// and lasts at least five minutes. An edge outside the day cannot be dragged.
    public static func dragged(_ entry: TimeEntry, _ part: Part, by seconds: Double,
                               in day: ClosedRange<Double>) -> TimeEntry {
        var out = entry
        let startShown = entry.start >= day.lowerBound, endShown = entry.end <= day.upperBound
        switch part {
        case .start where startShown:
            out.start = max(day.lowerBound, min(snap(entry.start + seconds), min(entry.end, day.upperBound) - step))
        case .end where endShown:
            out.end = min(day.upperBound, max(snap(entry.end + seconds), max(entry.start, day.lowerBound) + step))
        case .whole where startShown && endShown:
            let length = entry.end - entry.start
            out.start = max(day.lowerBound, min(snap(entry.start + seconds), day.upperBound - length))
            out.end = out.start + length
        default: break
        }
        return out
    }
}
