import Charts
import SwiftUI
import TicklessCore

/// One coloured series in a report chart: a top-level project, "Other", or unassigned time.
struct ReportSeries: Identifiable {
    let id: String
    let name: String
    let color: Color
    let rootIDs: Set<Int64?>

    func seconds(in bucket: [Int64?: Double]) -> Double {
        rootIDs.reduce(0.0) { $0 + (bucket[$1] ?? 0) }
    }
}

/// When the time happened: by hour of the day and by day of the week.
struct PatternSection: View {
    let pattern: DayPattern
    let series: [ReportSeries]
    /// Days in the period; weekdays are only worth comparing over a week or more.
    let dayCount: Int

    @State private var hour: String?
    @State private var weekday: String?

    private struct Piece: Identifiable {
        let id: String
        let slot: String
        let series: String
        let hours: Double
    }

    private static let hourLabels = (0..<24).map { String(format: "%02d", $0) }

    private var weekdayOrder: [Int] {
        let first = Calendar.current.firstWeekday - 1
        return (0..<7).map { (first + $0) % 7 }
    }

    private func weekdayLabel(_ index: Int) -> String { L10n.calendar.shortWeekdaySymbols[index] }

    private func pieces(_ buckets: [(slot: String, bucket: DayPattern.Bucket)]) -> [Piece] {
        buckets.flatMap { item in
            series.compactMap { s in
                let seconds = s.seconds(in: item.bucket.byRoot)
                guard seconds > 0 else { return nil }
                return Piece(id: item.slot + s.id, slot: item.slot, series: s.name, hours: seconds / 3600)
            }
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            hoursCard
            weekdaysCard
        }
    }

    private func describe(_ bucket: DayPattern.Bucket) -> String {
        var text = bucket.total < 60 ? L("nothing tracked") : L10n.duration(bucket.total)
        if let score = bucket.productivity { text += " · " + L("productivity \(Format.percent(score))") }
        return text
    }

    private var hoursReadout: String {
        if let hour, let index = Int(hour) {
            return "\(hour):00–\(String(format: "%02d", (index + 1) % 24)):00 · \(describe(pattern.hours[index]))"
        }
        guard let busiest = pattern.busiestHour else { return "" }
        let span = String(format: "%02d:00–%02d:00", busiest, (busiest + 1) % 24)
        return L("Busiest \(span) · \(L10n.duration(pattern.hours[busiest].total))")
    }

    private var hoursCard: some View {
        let data = pieces((0..<24).map { (Self.hourLabels[$0], pattern.hours[$0]) })
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(L("Time of day"))
            Text(hoursReadout).font(Brand.mono(11.5)).foregroundStyle(Brand.ink).lineLimit(1)
            chart(data, domain: Self.hourLabels, ticks: stride(from: 0, to: 24, by: 3).map { Self.hourLabels[$0] },
                  selection: $hour)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18)
    }

    private var weekdaysReadout: String {
        let order = weekdayOrder
        if let weekday, let index = order.first(where: { weekdayLabel($0) == weekday }) {
            return "\(L10n.calendar.weekdaySymbols[index]) · \(describe(pattern.weekdays[index]))"
        }
        guard let best = order.max(by: { pattern.weekdays[$0].total < pattern.weekdays[$1].total }),
              pattern.weekdays[best].total > 0 else { return "" }
        return L("Busiest \(L10n.calendar.weekdaySymbols[best]) · \(L10n.duration(pattern.weekdays[best].total))")
    }

    private var weekdaysCard: some View {
        let order = weekdayOrder
        let data = pieces(order.map { (weekdayLabel($0), pattern.weekdays[$0]) })
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(L("Days of the week"))
            if dayCount < 7 {
                Text(L("Choose seven days or more to compare weekdays."))
                    .foregroundStyle(Brand.muted)
                    .frame(maxWidth: .infinity, minHeight: 172, alignment: .topLeading)
            } else {
                Text(weekdaysReadout).font(Brand.mono(11.5)).foregroundStyle(Brand.ink).lineLimit(1)
                chart(data, domain: order.map(weekdayLabel), ticks: order.map(weekdayLabel), selection: $weekday)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18)
    }

    private func chart(_ data: [Piece], domain: [String], ticks: [String], selection: Binding<String?>) -> some View {
        let selected = selection.wrappedValue
        return Chart(data) { piece in
            BarMark(x: .value("When", piece.slot), y: .value("Hours", piece.hours), width: .ratio(0.62))
                .foregroundStyle(by: .value("Project", piece.series))
                .cornerRadius(2)
                .opacity(selected != nil && selected != piece.slot ? 0.4 : 1)
        }
        .chartForegroundStyleScale(domain: series.map(\.name), range: series.map(\.color))
        .chartXScale(domain: domain)
        .chartXSelection(value: selection)
        .chartXAxis {
            AxisMarks(values: ticks) { _ in
                AxisValueLabel().font(Brand.mono(10)).foregroundStyle(Brand.muted)
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Brand.track)
                AxisValueLabel {
                    if let hours = value.as(Double.self) {
                        Text(L("\(hours.formatted(L10n.number.precision(.fractionLength(0...1))))h"))
                            .font(Brand.mono(10))
                            .foregroundStyle(Brand.muted)
                    }
                }
            }
        }
        .chartLegend(.hidden)
        // Hours run left to right in every language, as on the timeline.
        .environment(\.layoutDirection, .leftToRight)
        .frame(height: 150)
    }
}
