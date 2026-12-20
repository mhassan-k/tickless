import Foundation

public enum Format {
    /// "2h 05m", "12m", "45s"
    public static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total)s" }
        let h = total / 3600, m = (total % 3600) / 60
        if h == 0 { return "\(m)m" }
        return "\(h)h " + String(format: "%02dm", m)
    }

    /// "2.25"
    public static func hours(_ seconds: Double) -> String {
        String(format: "%.2f", seconds / 3600)
    }

    public static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    /// ISO 8601 with an explicit UTC offset, so exports stay unambiguous across time zones.
    public static func iso(_ time: Double, timeZone: TimeZone = .current) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = timeZone
        return f.string(from: Date(timeIntervalSince1970: time))
    }
}

public enum CSV {
    /// Quotes a field when needed. Text that a spreadsheet would run as a formula
    /// (window titles and URLs are outside input) is neutralised with a leading apostrophe.
    public static func field(_ raw: String, text: Bool = true) -> String {
        var value = raw
        if text, let first = value.first, "=+-@\t\r".contains(first) {
            value = "'" + value
        }
        if value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    public static func line(_ fields: [String]) -> String {
        fields.joined(separator: ",") + "\r\n"
    }

    public static func activities(_ activities: [Activity], tree: ProjectTree) -> String {
        var out = line(["start", "end", "duration_seconds", "app", "title", "url", "path", "project"])
        for a in activities {
            out += line([
                Format.iso(a.start), Format.iso(a.end), String(Int(a.duration.rounded())),
                field(a.app), field(a.title), field(a.url), field(a.path), field(tree.path(a.projectID)),
            ])
        }
        return out
    }

    public static func entries(_ entries: [TimeEntry], tree: ProjectTree, roundingMinutes: Int) -> String {
        var out = line(["start", "end", "hours", "billed_hours", "project", "title", "notes", "billing_status", "hourly_rate", "amount"])
        for e in entries {
            let billed = Billing.rounded(e.duration, incrementMinutes: roundingMinutes)
            let rate = tree.effectiveRate(e.projectID)
            out += line([
                Format.iso(e.start), Format.iso(e.end), Format.hours(e.duration), Format.hours(billed),
                field(tree.path(e.projectID)), field(e.title), field(e.notes), e.billing.label,
                String(format: "%.2f", rate),
                String(format: "%.2f", Billing.amount(for: e, tree: tree, roundingMinutes: roundingMinutes)),
            ])
        }
        return out
    }

    public static func report(_ report: Report, tree: ProjectTree) -> String {
        let rolled = report.rolledUp(tree)
        var out = line(["project", "hours_including_subprojects", "hours_direct", "share_of_total"])
        for (project, _) in tree.flattened() {
            let all = rolled[project.id] ?? 0
            guard all > 0 else { continue }
            out += line([
                field(tree.path(project.id)), Format.hours(all), Format.hours(report.byProject[project.id] ?? 0),
                report.total > 0 ? String(format: "%.3f", all / report.total) : "0",
            ])
        }
        let unassigned = report.unassigned
        if unassigned > 0 {
            out += line(["Unassigned", Format.hours(unassigned), Format.hours(unassigned),
                         report.total > 0 ? String(format: "%.3f", unassigned / report.total) : "0"])
        }
        return out
    }
}
