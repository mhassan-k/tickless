import Foundation
import TicklessCore

/// Turns the dates an assistant writes into moments in time, in the user's own time zone.
struct Moments {
    let calendar: Calendar
    let now: () -> Date

    static let help = "Use today, yesterday, now, a date such as 2026-12-20, or an ISO 8601 time such as 2026-12-20T14:30:00+02:00."
    /// The longest period one call may cover.
    static let longestRange: Double = 400 * 86400

    private func add(days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date.addingTimeInterval(Double(days) * 86400)
    }

    var startOfToday: Date { calendar.startOfDay(for: now()) }

    /// A bare date means the start of that day. With `endOfDay` it means the start of the next one,
    /// so a range that ends on a date includes the whole of it.
    func parse(_ raw: String, endOfDay: Bool = false) throws -> Double {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        func day(_ date: Date) -> Double { (endOfDay ? add(days: 1, to: date) : date).timeIntervalSince1970 }

        switch text.lowercased() {
        case "now": return now().timeIntervalSince1970
        case "today": return day(startOfToday)
        case "yesterday": return day(add(days: -1, to: startOfToday))
        default: break
        }

        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        if text.count == 10, parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]), let dayNumber = Int(parts[2]) {
            var components = DateComponents()
            components.year = year
            components.month = month
            components.day = dayNumber
            // Calendar rolls 31 February over into March, so check the day survived.
            guard let date = calendar.date(from: components), calendar.component(.day, from: date) == dayNumber,
                  calendar.component(.month, from: date) == month else {
                throw ToolError("\"\(raw)\" is not a real date. \(Self.help)")
            }
            return day(date)
        }

        let iso = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds]] {
            iso.formatOptions = options
            if let date = iso.date(from: text.uppercased()) { return date.timeIntervalSince1970 }
        }

        // A time with no offset is read in the user's own time zone.
        let local = DateFormatter()
        local.calendar = calendar
        local.timeZone = calendar.timeZone
        local.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm"] {
            local.dateFormat = format
            if let date = local.date(from: text) { return date.timeIntervalSince1970 }
        }
        throw ToolError("Tickless could not read \"\(raw)\" as a date. \(Self.help)")
    }

    /// The period a call covers: `from` up to, but not including, `to`. With neither it is today.
    /// `defaultDays` widens the start when `from` is missing: 30 means the last 30 days.
    func range(_ arguments: [String: Any], defaultDays: Int = 1) throws -> (from: Double, to: Double) {
        let from: Double
        if let raw = arguments["from"] as? String {
            from = try parse(raw)
        } else {
            from = add(days: 1 - max(1, defaultDays), to: startOfToday).timeIntervalSince1970
        }
        let to: Double
        if let raw = arguments["to"] as? String {
            to = try parse(raw, endOfDay: true)
        } else {
            to = add(days: 1, to: startOfToday).timeIntervalSince1970
        }
        guard to > from else { throw ToolError("\"to\" has to be later than \"from\".") }
        guard to - from <= Self.longestRange else {
            throw ToolError("That period is longer than 400 days. Ask for a shorter one.")
        }
        return (from, to)
    }

    func iso(_ time: Double) -> String { Format.iso(time, timeZone: calendar.timeZone) }

    /// "2026-12-20", in the user's time zone.
    func dayKey(_ time: Double) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: time))
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The first moment of the day after the one `time` falls in.
    func nextMidnight(after time: Double) -> Double {
        add(days: 1, to: calendar.startOfDay(for: Date(timeIntervalSince1970: time))).timeIntervalSince1970
    }
}
