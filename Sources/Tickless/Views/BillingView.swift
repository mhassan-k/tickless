import SwiftUI
import TicklessCore

/// Time entries and their billing lifecycle: Undetermined → Billable → Billed → Paid (or Not billable).
struct BillingView: View {
    @Environment(AppModel.self) private var model
    @State private var range = DateRange(preset: .thisMonth)
    @State private var statusFilter: BillingStatus?
    @State private var rounding = 0
    @State private var entries: [TimeEntry] = []
    @State private var selection: Set<Int64> = []
    @State private var draft: EntryDraft?
    @State private var pendingDelete: [Int64]?

    private struct LoadKey: Equatable {
        let range: DateRange
        let revision: Int
    }

    private static let roundings = [0, 1, 5, 6, 10, 15, 30, 60]

    private var shown: [TimeEntry] {
        guard let statusFilter else { return entries }
        return entries.filter { $0.billing == statusFilter }
    }

    private func billed(_ entry: TimeEntry) -> Double {
        Billing.rounded(entry.duration, incrementMinutes: rounding)
    }

    private func amount(_ entry: TimeEntry) -> Double {
        Billing.amount(for: entry, tree: model.tree, roundingMinutes: rounding)
    }

    private func money(_ value: Double) -> String {
        value.formatted(L10n.number.precision(.fractionLength(2)))
    }

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(eyebrow: range.summary, title: L("Time Entries")) {
                Button(L("Export CSV…")) {
                    Exporter.save(CSV.entries(shown, tree: model.tree, roundingMinutes: rounding),
                                  suggestedName: "tickless-time-entries.csv")
                }
                .buttonStyle(.brandSecondary)
                .disabled(shown.isEmpty)
                Button(L("New entry")) {
                    let now = Date().timeIntervalSince1970
                    draft = EntryDraft(start: now - 3600, end: now)
                }
                .buttonStyle(.brandPrimary)
            }
            HStack(spacing: 8) {
                RangeBar(range: $range)
                Picker(L("Status"), selection: $statusFilter) {
                    Text(L("All statuses")).tag(BillingStatus?.none)
                    Divider()
                    ForEach(BillingStatus.allCases) { Text(L10n.text($0.label)).tag(BillingStatus?.some($0)) }
                }
                .labelsHidden()
                .fixedSize()
                Picker(L("Rounding"), selection: $rounding) {
                    ForEach(Self.roundings, id: \.self) { minutes in
                        Text(minutes == 0 ? L("No rounding") : L("Round up to \(L10n.count(minutes, .minutes))")).tag(minutes)
                    }
                }
                .labelsHidden()
                .fixedSize()
                Spacer()
                Menu(L("Set status")) {
                    ForEach(BillingStatus.allCases) { status in
                        Button(L10n.text(status.label)) { model.setBilling(status, entryIDs: Array(selection)) }
                    }
                }
                .fixedSize()
                .disabled(selection.isEmpty)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 14)
            Hairline()

            if shown.isEmpty {
                EmptyState(symbol: "clock.badge.checkmark",
                           title: entries.isEmpty ? L("No time entries in this period") : L("No entries with this status"),
                           message: L("Create entries from tracked blocks on the Timeline, or add one by hand. Each entry carries a billing status you can update in bulk here."))
            } else {
                table
                Hairline()
                summary
            }
        }
        .task(id: LoadKey(range: range, revision: model.revision)) {
            let (from, to) = range.bounds
            entries = model.store.entries(from: from, to: to)
            selection.formIntersection(Set(entries.map(\.id)))
        }
        .sheet(item: $draft) { EntryEditor(draft: $0) }
        .confirmsDeletingEntries($pendingDelete)
    }

    private var table: some View {
        Table(shown, selection: $selection) {
            TableColumn(L("Date")) { entry in
                Text(Clock.day(entry.start))
            }
            .width(min: 80, ideal: 96)
            TableColumn(L("Time")) { entry in
                Text(Clock.range(entry.start, entry.end)).font(Brand.mono(12))
            }
            .width(min: 130, ideal: 138)
            TableColumn(L("Title")) { entry in
                Text(entry.title.isEmpty ? L("Untitled") : entry.title)
                    .foregroundStyle(entry.title.isEmpty ? .secondary : .primary)
            }
            .width(min: 100, ideal: 150)
            TableColumn(L("Project")) { entry in
                ProjectLabel(projectID: entry.projectID, full: true)
            }
            .width(min: 90, ideal: 130)
            TableColumn(L("Hours")) { entry in
                Text(Format.hours(billed(entry))).font(Brand.mono(12))
            }
            .width(52)
            TableColumn(L("Amount")) { entry in
                let value = amount(entry)
                Text(value > 0 ? money(value) : "–").font(Brand.mono(12))
            }
            .width(70)
            TableColumn(L("Status")) { entry in
                StatusBadge(status: entry.billing)
            }
            .width(min: 108, ideal: 112)
        }
        .alternatingRowBackgrounds(.disabled)
        .onPaper()
        .contextMenu(forSelectionType: Int64.self) { ids in
            if !ids.isEmpty {
                Menu(L("Set status")) {
                    ForEach(BillingStatus.allCases) { status in
                        Button(L10n.text(status.label)) { model.setBilling(status, entryIDs: Array(ids)) }
                    }
                }
                if ids.count == 1, let entry = entries.first(where: { ids.contains($0.id) }) {
                    Button(L("Edit…")) { draft = EntryDraft(entry) }
                }
                Divider()
                Button(ids.count == 1 ? L("Delete entry") : L("Delete \(L10n.count(ids.count, .entries))"), role: .destructive) {
                    pendingDelete = Array(ids)
                }
            }
        } primaryAction: { ids in
            if let entry = entries.first(where: { ids.contains($0.id) }) { draft = EntryDraft(entry) }
        }
    }

    /// Hours and amount per status for what is listed, so "what is still to invoice" is one glance.
    private var summary: some View {
        HStack(spacing: 22) {
            ForEach(BillingStatus.allCases) { status in
                let matching = shown.filter { $0.billing == status }
                if !matching.isEmpty {
                    let hours = matching.reduce(0.0) { $0 + billed($1) }
                    let total = matching.reduce(0.0) { $0 + amount($1) }
                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabel(L10n.text(status.label))
                        Text(L("\(Format.hours(hours)) h") + (total > 0 ? " · \(money(total))" : ""))
                            .font(Brand.mono(13, .medium))
                    }
                }
            }
            Spacer()
            Text(selection.isEmpty ? L10n.count(shown.count, .entries) : L("\(selection.count) of \(shown.count) selected"))
                .foregroundStyle(Brand.muted)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 12)
    }
}

/// Status is always a word, never colour alone. Where an entry stands in the billing
/// lifecycle shows in how solid its badge is: dashed, outlined, then filled.
struct StatusBadge: View {
    let status: BillingStatus

    var body: some View {
        let shape = Capsule()
        let text = L10n.text(status.label)
        let filled = status == .billed || status == .paid
        Text(text.hasArabic ? text : text.uppercased())
            .font(text.hasArabic ? .system(size: 11, weight: .medium) : Brand.mono(9.5, .medium))
            .tracking(text.hasArabic ? 0 : 0.7)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(filled ? Brand.paper : (status == .billable ? Brand.ink : Brand.muted))
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(status == .paid ? Brand.ink : (status == .billed ? Brand.muted : Color.clear), in: shape)
            .overlay(shape.strokeBorder(
                filled ? Color.clear : (status == .billable ? Brand.ink : Brand.muted),
                style: StrokeStyle(lineWidth: 1, dash: status == .undetermined ? [3, 2] : [])))
            .accessibilityLabel(text)
    }
}
