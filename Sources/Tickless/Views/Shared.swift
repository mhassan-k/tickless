import AppKit
import SwiftUI
import UniformTypeIdentifiers
import TicklessCore

// MARK: - Colour

/// The eight project colours. The order is fixed and each has its own light and dark
/// step, chosen so neighbouring colours stay distinguishable with colour-blindness.
enum Palette {
    static var names: [String] { [L("Blue"), L("Orange"), L("Aqua"), L("Yellow"), L("Magenta"), L("Green"), L("Violet"), L("Red")] }
    private static let light: [UInt32] = [0x257de0, 0xf47230, 0x00b894, 0xf2a600, 0xee7fac, 0x008a17, 0x6a4ce2, 0xec4647]
    private static let dark: [UInt32] = [0x338ced, 0xe76624, 0x00a888, 0xd28e05, 0xe24d8b, 0x0aac23, 0x9887ef, 0xeb6263]
    static let count = 8

    private static func nsColor(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }

    private static let colors: [Color] = (0..<count).map { i in
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return nsColor(isDark ? dark[i] : light[i])
        })
    }

    static func color(_ index: Int) -> Color {
        colors[((index % count) + count) % count]
    }

    /// Time that belongs to no project.
    static let unassigned = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? nsColor(0x5c646b) : nsColor(0xa9afb4)
    })
}

extension AppModel {
    func color(for projectID: Int64?) -> Color {
        guard let projectID, let project = tree.byID[projectID] else { return Palette.unassigned }
        return Palette.color(project.colorIndex)
    }
}

// MARK: - Dates

enum Clock {
    static func startOfDay(_ date: Date) -> Date { Calendar.current.startOfDay(for: date) }

    static func time(_ t: Double) -> String {
        L10n.time(Date(timeIntervalSince1970: t))
    }

    /// "9:41 AM–10:05 AM", with the start always read first. Passed on as one string, since
    /// `Text` sets each value in an interpolation apart and Arabic would then show the end first.
    static func range(_ start: Double, _ end: Double, spaced: Bool = false) -> String {
        let text = time(start) + (spaced ? " – " : "–") + time(end)
        return L10n.language == .arabic ? "\u{200F}" + text : text
    }

    static func day(_ t: Double) -> String {
        Date(timeIntervalSince1970: t).formatted(L10n.date.weekday(.abbreviated).day().month(.abbreviated))
    }
}

/// The reporting periods offered everywhere a range is picked.
enum RangePreset: String, CaseIterable, Identifiable {
    case today, yesterday, thisWeek, last7, thisMonth, lastMonth, custom
    var id: String { rawValue }

    var label: String {
        switch self {
        case .today: return L("Today")
        case .yesterday: return L("Yesterday")
        case .thisWeek: return L("This week")
        case .last7: return L("Last 7 days")
        case .thisMonth: return L("This month")
        case .lastMonth: return L("Last month")
        case .custom: return L("Custom")
        }
    }
}

struct DateRange: Equatable {
    var preset: RangePreset = .today
    var customFrom = Calendar.current.startOfDay(for: Date())
    var customTo = Calendar.current.startOfDay(for: Date())

    /// [from, to) in seconds since 1970.
    var bounds: (from: Double, to: Double) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func add(_ days: Int, _ date: Date) -> Date { cal.date(byAdding: .day, value: days, to: date) ?? date }
        let from: Date, to: Date
        switch preset {
        case .today: (from, to) = (today, add(1, today))
        case .yesterday: (from, to) = (add(-1, today), today)
        case .last7: (from, to) = (add(-6, today), add(1, today))
        case .thisWeek:
            let start = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
            (from, to) = (start, add(7, start))
        case .thisMonth:
            let interval = cal.dateInterval(of: .month, for: today)
            (from, to) = (interval?.start ?? today, interval?.end ?? add(1, today))
        case .lastMonth:
            let thisStart = cal.dateInterval(of: .month, for: today)?.start ?? today
            let lastStart = cal.date(byAdding: .month, value: -1, to: thisStart) ?? thisStart
            (from, to) = (lastStart, thisStart)
        case .custom:
            let a = cal.startOfDay(for: min(customFrom, customTo))
            let b = cal.startOfDay(for: max(customFrom, customTo))
            (from, to) = (a, add(1, b))
        }
        return (from.timeIntervalSince1970, to.timeIntervalSince1970)
    }
}

extension DateRange {
    /// "14–20 Dec", "Sun 20 Dec": the period in words, for the label above a screen's title.
    var summary: String {
        let (from, to) = bounds
        let first = Date(timeIntervalSince1970: from)
        let last = Date(timeIntervalSince1970: to - 1)
        if Calendar.current.isDate(first, inSameDayAs: last) {
            return first.formatted(L10n.date.weekday(.wide).day().month(.wide))
        }
        let style = Date.IntervalFormatStyle(date: .abbreviated, time: .omitted, locale: L10n.locale)
        return style.format(first..<last)
    }
}

struct RangeBar: View {
    @Binding var range: DateRange

    var body: some View {
        HStack(spacing: 8) {
            Picker(L("Period"), selection: $range.preset) {
                ForEach(RangePreset.allCases) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            if range.preset == .custom {
                DatePicker(L("From"), selection: $range.customFrom, displayedComponents: .date).labelsHidden()
                Text(L("to")).foregroundStyle(Brand.muted)
                DatePicker(L("To"), selection: $range.customTo, displayedComponents: .date).labelsHidden()
            }
        }
    }
}

// MARK: - Small pieces

struct ProjectDot: View {
    let color: Color
    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8)
    }
}

struct ProjectLabel: View {
    @Environment(AppModel.self) private var model
    let projectID: Int64?
    var full = false

    var body: some View {
        HStack(spacing: 6) {
            ProjectDot(color: model.color(for: projectID))
            Text(full ? model.tree.shownPath(projectID) : model.tree.shownName(projectID))
                .foregroundStyle(projectID == nil ? .secondary : .primary)
                .lineLimit(1)
        }
    }
}

/// A pop-up of all projects, indented by depth, with "Unassigned" on top.
struct ProjectPicker: View {
    @Environment(AppModel.self) private var model
    let title: String
    @Binding var selection: Int64?
    var excluding: Set<Int64> = []
    var noneLabel = L("Unassigned")

    var body: some View {
        Picker(title, selection: $selection) {
            Text(noneLabel).tag(Int64?.none)
            Divider()
            ForEach(model.tree.flattened().filter { !excluding.contains($0.project.id) }, id: \.project.id) { item in
                Text(String(repeating: "    ", count: item.depth) + item.project.name).tag(Int64?.some(item.project.id))
            }
        }
    }
}

/// Menu items that file something under a project. Used in context menus.
struct AssignMenu: View {
    @Environment(AppModel.self) private var model
    let action: (Int64?) -> Void

    var body: some View {
        ForEach(model.tree.flattened(), id: \.project.id) { item in
            Button(String(repeating: "    ", count: item.depth) + item.project.name) { action(item.project.id) }
        }
        Divider()
        Button(L("Unassigned")) { action(nil) }
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var detail: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title)
            Text(value).font(Brand.mono(24, .medium)).tracking(-0.5).foregroundStyle(Brand.ink).lineLimit(1)
            Text(detail.isEmpty ? " " : detail).font(.caption).foregroundStyle(Brand.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(message))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum Exporter {
    /// Asks where to save and writes the text there.
    @MainActor
    static func save(_ text: String, suggestedName: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

// MARK: - Deleting entries

extension View {
    /// Asks before deleting the entries whose ids are set, then clears them.
    func confirmsDeletingEntries(_ ids: Binding<[Int64]?>, onDelete: @escaping () -> Void = {}) -> some View {
        modifier(DeleteEntriesDialog(ids: ids, onDelete: onDelete))
    }
}

private struct DeleteEntriesDialog: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var ids: [Int64]?
    let onDelete: () -> Void

    func body(content: Content) -> some View {
        let count = ids?.count ?? 1
        content.confirmationDialog(
            count == 1 ? L("Delete this entry?") : L("Delete \(L10n.count(count, .entries))?"),
            isPresented: Binding(get: { ids != nil }, set: { if !$0 { ids = nil } }),
            presenting: ids
        ) { ids in
            Button(L("Delete"), role: .destructive) {
                model.deleteEntries(ids)
                onDelete()
            }
            Button(L("Cancel"), role: .cancel) {}
        }
    }
}

// MARK: - Sheets

struct EntryEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var draft: EntryDraft
    @State private var drafting = false
    @State private var notesFailure: String?
    @State private var pendingDelete: [Int64]?

    private var valid: Bool { draft.end > draft.start }

    /// Writes notes from what was on screen while the entry ran. Notes already typed are kept above.
    private func draftNotes() {
        drafting = true
        notesFailure = nil
        let from = draft.start.timeIntervalSince1970, to = draft.end.timeIntervalSince1970
        Task {
            let result = await model.draftNotes(from: from, to: to)
            drafting = false
            switch result {
            case .success(let text):
                let kept = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                draft.notes = kept.isEmpty ? text : kept + "\n\n" + text
            case .failure(let failure):
                notesFailure = failure.message
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(draft.entryID == nil ? L("New time entry") : L("Edit time entry"))
                .font(.system(size: 17, weight: .semibold))
                .padding([.horizontal, .top], 20)
            Form {
                TextField(L("Title"), text: $draft.title, prompt: Text(L("What was this time for?")))
                ProjectPicker(title: L("Project"), selection: $draft.projectID)
                DatePicker(L("Start"), selection: $draft.start)
                DatePicker(L("End"), selection: $draft.end)
                LabeledContent(L("Duration")) {
                    Text(valid ? L10n.duration(draft.end.timeIntervalSince(draft.start)) : L("End must be after start"))
                        .foregroundStyle(valid ? Brand.muted : Brand.signal)
                }
                Picker(L("Billing"), selection: $draft.billing) {
                    ForEach(BillingStatus.allCases) { Text(L10n.text($0.label)).tag($0) }
                }
                TextField(L("Notes"), text: $draft.notes, axis: .vertical).lineLimit(2...4)
                if model.summariesReady {
                    LabeledContent {
                        HStack(spacing: 8) {
                            if drafting { ProgressView().controlSize(.small) }
                            Button(drafting ? L("Drafting…") : L("Draft notes"), action: draftNotes)
                                .buttonStyle(.brandSecondary)
                                .disabled(drafting || !valid)
                        }
                    } label: {
                        Text(notesFailure ?? L("From the activity recorded during this entry."))
                            .font(.caption)
                            .foregroundStyle(notesFailure == nil ? Brand.muted : Brand.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            HStack(spacing: 8) {
                if let id = draft.entryID {
                    Button(L("Delete"), role: .destructive) { pendingDelete = [id] }
                        .buttonStyle(.brandSecondary)
                        .confirmsDeletingEntries($pendingDelete) { dismiss() }
                }
                Spacer()
                Button(L("Cancel"), role: .cancel) { dismiss() }
                    .buttonStyle(.brandSecondary)
                    .keyboardShortcut(.cancelAction)
                Button(L("Save")) {
                    model.save(draft)
                    dismiss()
                }
                .buttonStyle(.brandPrimary)
                .keyboardShortcut(.defaultAction)
                .disabled(!valid)
            }
            .padding(20)
        }
        .frame(width: 460)
        .background(Brand.paper)
    }
}

struct RuleEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var draft: RuleDraft

    private var valid: Bool {
        draft.projectID != nil && !draft.keyword.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("New rule")).font(.system(size: 17, weight: .semibold)).padding([.horizontal, .top], 20)
            Form {
                Picker(L("When##rule"), selection: $draft.field) {
                    ForEach(RuleField.allCases) { Text(L10n.text($0.label)).tag($0) }
                }
                TextField(L("Contains"), text: $draft.keyword)
                ProjectPicker(title: L("File under"), selection: $draft.projectID, noneLabel: L("Choose a project"))
                Text(L("Matching ignores capitals and accents. The rule also re-files past activity you have not filed by hand."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            HStack(spacing: 8) {
                Spacer()
                Button(L("Cancel"), role: .cancel) { dismiss() }
                    .buttonStyle(.brandSecondary)
                    .keyboardShortcut(.cancelAction)
                Button(L("Add rule")) {
                    if let projectID = draft.projectID {
                        model.addRule(projectID: projectID, field: draft.field, keyword: draft.keyword)
                    }
                    dismiss()
                }
                .buttonStyle(.brandPrimary)
                .keyboardShortcut(.defaultAction)
                .disabled(!valid)
            }
            .padding(20)
        }
        .frame(width: 440)
        .background(Brand.paper)
    }
}
