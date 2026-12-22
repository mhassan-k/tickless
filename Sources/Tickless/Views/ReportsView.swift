import AppKit
import Charts
import SwiftUI
import TicklessCore

/// Where the time went over a period: totals, a per-day chart, and a project breakdown.
struct ReportsView: View {
    @Environment(AppModel.self) private var model
    @State private var range = DateRange(preset: .last7)
    @State private var report = Report()
    @State private var pattern = DayPattern()
    @State private var selectedDay: Date?
    @State private var summary: StoredSummary?
    @State private var summaryError: String?
    @State private var summarizing = false
    @State private var showingPrompt = false

    private struct LoadKey: Equatable {
        let range: DateRange
        let revision: Int
    }

    private typealias Series = ReportSeries

    private struct Bar: Identifiable {
        let id: String
        let day: Date
        let series: String
        let hours: Double
    }

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(eyebrow: range.summary, title: L("Reports")) {
                RangeBar(range: $range)
                Button(L("Export CSV…")) {
                    Exporter.save(CSV.report(report, tree: model.tree), suggestedName: "tickless-report.csv")
                }
                .buttonStyle(.brandSecondary)
                .disabled(report.total <= 0)
            }

            if report.total <= 0 {
                EmptyState(symbol: "chart.bar", title: L("Nothing tracked in this period"),
                           message: L("Reports fill in on their own once there is activity to show."))
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            tiles.id("top")
                            if model.summariesOn && model.aiEngine != .off { summaryCard } else if model.askReady { askRow }
                            if report.days.count > 1 { chart }
                            PatternSection(pattern: pattern, series: series, dayCount: report.days.count)
                                .id("patterns")
                            HStack(alignment: .top, spacing: 12) {
                                projectTable
                                appTable
                            }
                        }
                        .padding(.horizontal, 28)
                        .padding(.bottom, 28)
                    }
                    .onChange(of: DemoStage.shared.reportsLower) { _, lower in
                        proxy.scrollTo(lower ? "patterns" : "top", anchor: .top)
                    }
                }
            }
        }
        .task(id: LoadKey(range: range, revision: model.revision)) { load() }
        .onChange(of: range) { _, _ in summaryError = nil }
        .sheet(isPresented: $showingPrompt) {
            let (from, to) = range.bounds
            SummaryPromptSheet(engine: model.aiEngine, model: model.aiModel(for: model.aiEngine),
                               table: model.summaryInput(from: from, to: to).text)
        }
    }

    private func load() {
        let (from, to) = range.bounds
        let segments = Timeline.segments(activities: model.store.activities(from: from, to: to),
                                         entries: model.store.entries(from: from, to: to), from: from, to: to)
        report = Report.build(segments: segments, tree: model.tree, from: from, to: to)
        pattern = DayPattern.build(segments: segments, tree: model.tree)
        summary = model.store.summary(from: from, to: to)
    }

    // MARK: Summary

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                SectionLabel(L("Summary"))
                Spacer(minLength: 12)
                Button(L("See what will be sent")) { showingPrompt = true }
                    .buttonStyle(.brandSecondary)
                Button(summary == nil ? L("Write summary") : L("Write again")) { writeSummary() }
                    .buttonStyle(.brandPrimary)
                    .disabled(summarizing)
            }
            if summarizing {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("Writing…")).foregroundStyle(Brand.muted)
                }
            } else if let summaryError {
                Text(summaryError).foregroundStyle(Brand.ink).textSelection(.enabled)
            } else if let summary {
                Text(summary.text)
                    .foregroundStyle(Brand.ink)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: 720, alignment: .leading)
                HStack(spacing: 10) {
                    Text(summaryCredit(summary)).font(.caption).foregroundStyle(Brand.muted)
                    Button(L("Copy")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(summary.text, forType: .string)
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    Spacer(minLength: 12)
                    if model.askReady { askButton }
                }
            } else {
                Text(model.aiEngine == .device
                     ? L("A short account of this period, written on this Mac. Nothing is sent anywhere.")
                     : L("A short account of this period, written by \(model.aiEngine.provider) with your own key. Only the table you can preview is sent."))
                    .foregroundStyle(Brand.muted)
                if model.askReady {
                    HStack {
                        Spacer()
                        askButton
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18)
    }

    /// With summaries off, Ask still has a way in from here.
    private var askRow: some View {
        HStack {
            Text(L("Questions about this period go to Ask Tickless.")).foregroundStyle(Brand.muted)
            Spacer()
            askButton
        }
        .card(padding: 14)
    }

    /// Opens Ask with a question about this period ready to send or edit.
    private var askButton: some View {
        Button(range.preset == .today ? L("Ask about today") : L("Ask about this period")) {
            let (from, to) = range.bounds
            let first = Date(timeIntervalSince1970: from)
            let last = Date(timeIntervalSince1970: max(from, to - 1))
            let style = L10n.date.day().month(.abbreviated)
            model.ask.draft = Calendar.current.isDate(first, inSameDayAs: last)
                ? L("What stands out about my time on \(first.formatted(style))?")
                : L("What stands out about my time from \(first.formatted(style)) to \(last.formatted(style))?")
            model.pane = .ask
        }
        .buttonStyle(.brandPrimary)
    }

    private func summaryCredit(_ summary: StoredSummary) -> String {
        let when = Date(timeIntervalSince1970: summary.createdAt)
        let time = Calendar.current.isDateInToday(when)
            ? L10n.time(when)
            : L10n.dateAndTime(when)
        let by = SummaryEngineKind(rawValue: summary.engine)?.modelLabel(summary.model) ?? L("the model on this Mac")
        return L("Written \(time) by \(by)")
    }

    private func writeSummary() {
        let (from, to) = range.bounds
        let asked = range
        summarizing = true
        summaryError = nil
        Task {
            let result = await model.summarize(from: from, to: to)
            summarizing = false
            // The period may have changed while the engine was writing.
            guard asked == range else { return }
            switch result {
            case .success(let written): summary = written
            case .failure(let failure): summaryError = failure.message
            }
        }
    }

    // MARK: Tiles

    private var tiles: some View {
        let activeDays = report.days.filter { $0.total > 0 }.count
        return HStack(spacing: 12) {
            StatTile(title: L("Tracked"), value: L10n.duration(report.total),
                     detail: activeDays > 1 ? L("\(L10n.duration(report.total / Double(activeDays))) per active day") : "")
            StatTile(title: L("Filed under projects"),
                     value: Format.percent(report.assigned / report.total),
                     detail: L("\(L10n.duration(report.unassigned)) unassigned"))
            StatTile(title: L("Productivity"),
                     value: report.productivity.map(Format.percent) ?? "–",
                     detail: report.productivity == nil ? L("Needs time filed under projects") : L("Weighted by project ratings"))
            StatTile(title: L("From time entries"), value: L10n.duration(report.entrySeconds),
                     detail: L("\(L10n.duration(report.total - report.entrySeconds)) tracked automatically"))
        }
    }

    // MARK: Chart

    /// Top-level projects in their own colours, largest first; beyond seven they fold into "Other".
    private var series: [Series] {
        var totals: [Int64?: Double] = [:]
        for day in report.days {
            for (root, seconds) in day.byRoot { totals[root, default: 0] += seconds }
        }
        let roots = model.tree.roots.filter { (totals[$0.id] ?? 0) > 0 }
            .sorted { (totals[$0.id] ?? 0) > (totals[$1.id] ?? 0) }
        var out = roots.prefix(7).map {
            Series(id: "p\($0.id)", name: $0.name, color: Palette.color($0.colorIndex), rootIDs: [$0.id])
        }
        let rest = roots.dropFirst(7)
        if !rest.isEmpty {
            out.append(Series(id: "other", name: L("Other projects"), color: Brand.muted, rootIDs: Set(rest.map { Optional($0.id) })))
        }
        if (totals[nil] ?? 0) > 0 {
            out.append(Series(id: "none", name: L("Unassigned"), color: Palette.unassigned, rootIDs: [nil]))
        }
        return out
    }

    private func bars(_ series: [Series]) -> [Bar] {
        report.days.flatMap { day -> [Bar] in
            let date = Date(timeIntervalSince1970: day.day)
            return series.compactMap { s in
                let seconds = s.rootIDs.reduce(0.0) { $0 + (day.byRoot[$1] ?? 0) }
                guard seconds > 0 else { return nil }
                return Bar(id: "\(day.day)-\(s.id)", day: date, series: s.name, hours: seconds / 3600)
            }
        }
    }

    private var chart: some View {
        let series = self.series
        let selected: Date? = selectedDay.map { Clock.startOfDay($0) }
        let selectedData: Report.Day? = selected.flatMap { date in
            report.days.first { $0.day == date.timeIntervalSince1970 && $0.total > 0 }
        }
        let stride = max(1, report.days.count / 10)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                SectionLabel(L("Hours per day"))
                Spacer(minLength: 12)
                ForEach(series) { s in
                    HStack(spacing: 6) {
                        ProjectDot(color: s.color)
                        Text(s.name).font(.caption).foregroundStyle(Brand.muted).lineLimit(1)
                    }
                }
            }
            Chart {
                barMarks(bars(series), selected: selected)
                if let selected, let selectedData {
                    tooltipMark(selected, day: selectedData, series: series)
                }
            }
            .chartForegroundStyleScale(domain: series.map(\.name), range: series.map(\.color))
            .chartXSelection(value: $selectedDay)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: stride)) { _ in
                    AxisValueLabel(format: L10n.date.day().month(.abbreviated), centered: true)
                        .font(Brand.mono(10))
                        .foregroundStyle(Brand.muted)
                }
            }
            .chartYAxis {
                AxisMarks { value in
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
            // Days run left to right in every language, as hours do on the timeline.
            .environment(\.layoutDirection, .leftToRight)
            .frame(height: 240)
        }
        .card(padding: 18)
    }

    @ChartContentBuilder
    private func barMarks(_ bars: [Bar], selected: Date?) -> some ChartContent {
        ForEach(bars) { bar in
            let dimmed = selected != nil && selected != bar.day
            BarMark(x: .value("Day", bar.day, unit: .day), y: .value("Hours", bar.hours), width: .ratio(0.5))
                .foregroundStyle(by: .value("Project", bar.series))
                .cornerRadius(2)
                .opacity(dimmed ? 0.45 : 1)
        }
    }

    @ChartContentBuilder
    private func tooltipMark(_ date: Date, day: Report.Day, series: [Series]) -> some ChartContent {
        RuleMark(x: .value("Day", date, unit: .day))
            .foregroundStyle(.clear)
            .annotation(position: .top, spacing: 4,
                        overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                dayTooltip(day, series: series)
            }
    }

    private func dayTooltip(_ day: Report.Day, series: [Series]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionLabel(Clock.day(day.day))
            ForEach(series) { s in
                let seconds = s.rootIDs.reduce(0.0) { $0 + (day.byRoot[$1] ?? 0) }
                if seconds > 0 {
                    HStack(spacing: 6) {
                        ProjectDot(color: s.color)
                        Text(s.name)
                        Spacer(minLength: 12)
                        Text(L10n.duration(seconds)).font(Brand.mono(11))
                    }
                    .font(.caption)
                }
            }
            Hairline()
            HStack {
                Text(L("Total"))
                Spacer(minLength: 12)
                Text(L10n.duration(day.total)).font(Brand.mono(11, .medium))
            }
            .font(.caption.weight(.medium))
        }
        .padding(10)
        .frame(width: 210)
        .fixedSize(horizontal: false, vertical: true)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Brand.hairline))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        .environment(\.layoutDirection, L10n.language.direction)
    }

    // MARK: Tables

    private var projectTable: some View {
        let rolled = report.rolledUp(model.tree)
        let rows = model.tree.flattened().filter { (rolled[$0.project.id] ?? 0) > 0 }
        let unassigned = report.unassigned
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(L("By project"))
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.project.id) { index, row in
                    let seconds = rolled[row.project.id] ?? 0
                    breakdownRow(indent: row.depth, color: Palette.color(row.project.colorIndex),
                                 name: row.project.name, seconds: seconds, emphasised: row.depth == 0)
                    if index < rows.count - 1 || unassigned > 0 { Hairline() }
                }
                if unassigned > 0 {
                    breakdownRow(indent: 0, color: Palette.unassigned, name: L("Unassigned"), seconds: unassigned, emphasised: true)
                }
            }
            .card()
            Text(L("A project's time includes its sub-projects."))
                .font(.caption)
                .foregroundStyle(Brand.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func breakdownRow(indent: Int, color: Color, name: String, seconds: Double, emphasised: Bool) -> some View {
        HStack(spacing: 10) {
            ProjectDot(color: color).padding(.leading, CGFloat(indent) * 18)
            Text(name).fontWeight(emphasised ? .medium : .regular).lineLimit(1)
            Spacer(minLength: 8)
            ShareBar(fraction: seconds / report.total, color: color)
            Text(Format.percent(seconds / report.total)).font(Brand.mono(12))
                .foregroundStyle(Brand.muted).frame(width: 44, alignment: .trailing)
            Text(L10n.duration(seconds)).font(Brand.mono(12, emphasised ? .medium : .regular))
                .frame(width: 76, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private var appTable: some View {
        let apps = Array(report.byApp.prefix(8))
        let top = apps.first?.seconds ?? 1
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(L("Most used apps"))
            if apps.isEmpty {
                Text(L("Only time entries in this period."))
                    .foregroundStyle(Brand.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 16)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(apps.enumerated()), id: \.offset) { index, app in
                        HStack(spacing: 10) {
                            Text(app.app).lineLimit(1)
                            Spacer(minLength: 8)
                            ShareBar(fraction: app.seconds / top)
                            Text(L10n.duration(app.seconds)).font(Brand.mono(12)).frame(width: 76, alignment: .trailing)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        if index < apps.count - 1 { Hairline() }
                    }
                }
                .card()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The exact text an engine is given, so nothing is sent unseen.
private struct SummaryPromptSheet: View {
    @Environment(\.dismiss) private var dismiss
    let engine: SummaryEngineKind
    /// The provider's model id.
    let model: String
    let table: String

    private var destination: String {
        engine == .device
            ? L("This stays on your Mac. The model built into macOS reads it.")
            : L("This is sent to the \(engine.provider) API (\(engine.modelLabel(model) ?? model)) when you press Write summary. Nothing else is sent.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(L("What will be sent"))
                Text(destination).foregroundStyle(Brand.ink)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    block(L("Instructions"), Summarizer.instructions(SummaryPrompt.instructions, for: engine))
                    block(L("Your time"), table)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Brand.sunken))
            HStack {
                Text(L("Addresses are cut to the site name. File paths are cut to the file name."))
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
                Spacer()
                Button(L("Done")) { dismiss() }
                    .buttonStyle(.brandPrimary)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 640, height: 520)
        .background(Brand.paper)
    }

    private func block(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(title)
            Text(text).font(Brand.mono(11)).foregroundStyle(Brand.ink).textSelection(.enabled)
        }
    }
}
