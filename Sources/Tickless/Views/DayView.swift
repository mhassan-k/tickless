import SwiftUI
import TicklessCore

/// What a colour on the timeline's activity lane stands for.
enum TimelineColoring: String, CaseIterable, Identifiable {
    case app, project
    var id: String { rawValue }
    var label: String { self == .app ? L("App") : L("Project") }
}

/// One day: the timeline strip, blocks ready to turn into entries, and the day's entries.
struct DayView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("timeline.colorBy") private var storedColoring = TimelineColoring.app.rawValue
    /// Seconds each app was in front today, its name, and the colour slot it holds.
    @State private var appSeconds: [String: Double] = [:]
    @State private var appNames: [String: String] = [:]
    @State private var appSlots: [String: Int] = [:]
    @State private var day = Clock.startOfDay(Date())
    @State private var activities: [Activity] = []
    @State private var entries: [TimeEntry] = []
    /// Focus rounds on this day, drawn as a band under the activity lane.
    @State private var focusRounds: [FocusSession] = []
    @State private var blocks: [Block] = []
    @State private var report = Report()
    @State private var draft: EntryDraft?
    /// The entry being renamed in the list, and its title so far.
    @State private var renaming: TimeEntry?
    @FocusState private var renameFocused: Bool
    @State private var pendingDelete: [Int64]?
    /// Time set aside on this day with Ignore, so it can be restored.
    @State private var ignored: (ids: [Int64], seconds: Double) = ([], 0)
    /// The stretch the timeline is zoomed to, or nil to fit the day.
    @State private var zoom: TimeWindow?

    private struct LoadKey: Equatable {
        let day: Date
        let revision: Int
    }

    private var from: Double { day.timeIntervalSince1970 }
    private var to: Double {
        (Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)).timeIntervalSince1970
    }
    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    private var coloring: TimelineColoring {
        DemoStage.shared.coloring ?? TimelineColoring(rawValue: storedColoring) ?? .app
    }

    /// An app's colour for today, or the neutral one when the day has more apps than colours.
    private func appColor(_ activity: Activity) -> Color {
        appSlots[AppColors.key(for: activity)].map(Palette.color) ?? Palette.unassigned
    }

    private func laneColor(_ activity: Activity) -> Color {
        coloring == .app ? appColor(activity) : model.color(for: activity.projectID)
    }

    /// Hours shown on the strip: the working day, widened to include everything recorded.
    private var visible: (lo: Double, hi: Double) {
        var lo = from + 9 * 3600
        var hi = from + 18 * 3600
        let starts = activities.map(\.start) + entries.map(\.start)
        let ends = activities.map(\.end) + entries.map(\.end)
        if let first = starts.min() { lo = min(lo, first) }
        if let last = ends.max() { hi = max(hi, last) }
        if isToday { hi = max(hi, Date().timeIntervalSince1970) }
        lo = max(from, (lo / 3600).rounded(.down) * 3600)
        hi = min(to, (hi / 3600).rounded(.up) * 3600)
        return (lo, max(hi, lo + 3600))
    }

    /// Zoom asked for by a self-capture run. Unused in normal runs.
    private func stageZoom(_ hours: ClosedRange<Double>?) {
        guard DebugSnapshots.active else { return }
        zoom = hours.map { TimeWindow(lo: from + $0.lowerBound * 3600, hi: from + $0.upperBound * 3600) }
    }

    private var fitWindow: TimeWindow { TimeWindow(lo: visible.lo, hi: visible.hi) }

    /// What the strip shows: the zoomed stretch, kept inside the day, or the whole day.
    private var shownWindow: TimeWindow {
        zoom.map { TimelineZoom.clamp($0, to: fitWindow) } ?? fitWindow
    }

    private var isZoomed: Bool { TimelineZoom.isZoomed(shownWindow, in: fitWindow) }

    private func zoom(by factor: Double, at anchor: Double? = nil) {
        let window = shownWindow
        let next = TimelineZoom.zoom(window, by: factor, anchor: anchor ?? (window.lo + window.hi) / 2,
                                     bounds: fitWindow)
        zoom = TimelineZoom.isZoomed(next, in: fitWindow) ? next : nil
    }

    private func pan(by seconds: Double) {
        guard isZoomed else { return }
        zoom = TimelineZoom.pan(shownWindow, by: seconds, bounds: fitWindow)
    }

    /// Zooming in from the buttons lands on now when today is in view, else on the middle.
    private var zoomAnchor: Double? {
        let now = Date().timeIntervalSince1970
        let window = shownWindow
        return isToday && now >= window.lo && now <= window.hi && !isZoomed ? now : nil
    }

    var body: some View {
        // The header sits above the scroll view, as on every other screen.
        VStack(spacing: 0) {
        header
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    TimelineStrip(lo: shownWindow.lo, hi: shownWindow.hi, dayStart: from, dayEnd: to,
                                  activities: activities, entries: entries, focus: focusRounds,
                                  showNow: isToday,
                                  zoomed: isZoomed,
                                  color: laneColor,
                                  appColor: coloring == .app ? appColor : nil,
                                  onSelect: { start, end in draft = EntryDraft(start: start, end: end) },
                                  onOpenEntry: { draft = EntryDraft($0) },
                                  onZoom: { factor, anchor in zoom(by: factor, at: anchor) },
                                  onPan: { pan(by: $0) })
                        .zIndex(1)
                    if !activities.isEmpty || !entries.isEmpty { legendRow }
                }
                .card(padding: 16)
                // The hover card hangs below the strip, over the rows that follow.
                .zIndex(1)
                if model.summariesReady && (!activities.isEmpty || !entries.isEmpty) {
                    DayRecap(from: from, to: to).id(from)
                }
                blocksSection
                entriesSection
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
        }
        }
        .task(id: LoadKey(day: day, revision: model.revision)) { load() }
        .onChange(of: day) { zoom = nil }
        .onAppear { stageZoom(DemoStage.shared.zoomHours) }
        .onChange(of: DemoStage.shared.zoomHours) { _, hours in stageZoom(hours) }
        .sheet(item: $draft) { EntryEditor(draft: $0) }
        .confirmsDeletingEntries($pendingDelete)
    }

    private func load() {
        activities = model.store.activities(from: from, to: to)
        entries = model.store.entries(from: from, to: to)
        focusRounds = model.store.focusSessions(from: from, to: to)
        let segments = Timeline.segments(activities: activities, entries: entries, from: from, to: to)
        blocks = Timeline.blocks(from: segments)
        ignored = model.store.ignoredActivities(from: from, to: to)
        report = Report.build(segments: segments, tree: model.tree, from: from, to: to)
        var seconds: [String: Double] = [:]
        var names: [String: String] = [:]
        for activity in activities {
            let key = AppColors.key(for: activity)
            seconds[key, default: 0] += max(0, min(activity.end, to) - max(activity.start, from))
            names[key] = activity.app
        }
        appSeconds = seconds
        appNames = names
        appSlots = AppColors.assign(seconds: seconds, slots: Palette.count)
    }

    private func shift(_ days: Int) {
        day = Calendar.current.date(byAdding: .day, value: days, to: day) ?? day
    }

    private var header: some View {
        var parts: [String] = []
        if let score = report.productivity { parts.append(L("Productivity \(Format.percent(score))")) }
        if report.total > 0 {
            parts.append(L("\(Format.percent(report.assigned / report.total)) filed under projects"))
        }
        return PaneHeader(eyebrow: day.formatted(L10n.date.weekday(.wide).day().month(.wide)),
                          title: L10n.total(report.total),
                          titleFont: Brand.mono(40, .medium),
                          detail: parts.joined(separator: " · ")) {
            Button { shift(-1) } label: { Image(systemName: "chevron.backward") }
                .buttonStyle(.brandIcon)
                .help(L("Previous day"))
                .accessibilityLabel(L("Previous day"))
            Button(L("Today")) { day = Clock.startOfDay(Date()) }
                .buttonStyle(.brandSecondary)
                .disabled(isToday)
            Button { shift(1) } label: { Image(systemName: "chevron.forward") }
                .buttonStyle(.brandIcon)
                .help(L("Next day"))
                .accessibilityLabel(L("Next day"))
                .disabled(isToday)
            Button(L("Add entry")) {
                let start = isToday ? Date().timeIntervalSince1970 - 3600 : from + 9 * 3600
                draft = EntryDraft(start: max(from, start), end: max(from, start) + 3600)
            }
            .buttonStyle(.brandPrimary)
        }
    }

    private typealias LegendItem = (id: String, name: String, color: Color, seconds: Double)

    /// What the strip's colours stand for, largest first, and the neutral remainder if there is one.
    private var legend: (items: [LegendItem], rest: LegendItem?) {
        switch coloring {
        case .app:
            let ranked = appSeconds.filter { $0.value >= 60 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            let items: [LegendItem] = ranked.compactMap { key, seconds in
                appSlots[key].map { (id: "a" + key, name: appNames[key] ?? key, color: Palette.color($0), seconds: seconds) }
            }
            let other = appSeconds.filter { appSlots[$0.key] == nil }.values.reduce(0, +)
            return (items, other >= 60 ? (id: "other", name: L("Other apps"), color: Palette.unassigned, seconds: other) : nil)
        case .project:
            let items: [LegendItem] = report.byProject
                .filter { $0.key != nil && $0.value >= 60 }
                .sorted { ($0.value, $1.key ?? 0) > ($1.value, $0.key ?? 0) }
                .map { (id: "p\($0.key ?? 0)", name: model.tree.shownName($0.key), color: model.color(for: $0.key), seconds: $0.value) }
            return (items, report.unassigned >= 60
                ? (id: "none", name: L("Unassigned"), color: Palette.unassigned, seconds: report.unassigned) : nil)
        }
    }

    private func legendItems(limit: Int) -> some View {
        let rows = Array(legend.items.prefix(limit)) + (legend.rest.map { [$0] } ?? [])
        return HStack(spacing: 16) {
            ForEach(rows, id: \.id) { row in
                HStack(spacing: 6) {
                    ProjectDot(color: row.color)
                    Text(row.name).foregroundStyle(Brand.muted).lineLimit(1)
                    Text(L10n.duration(row.seconds)).font(Brand.mono(11.5)).foregroundStyle(Brand.ink)
                }
                .fixedSize()
            }
        }
    }

    /// The legend, with as many names as fit, and the switch between app and project colours.
    private var legendRow: some View {
        HStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                ForEach([8, 6, 5, 4, 3, 2, 1], id: \.self) { legendItems(limit: $0) }
            }
            if !focusRounds.isEmpty {
                HStack(spacing: 6) {
                    Capsule().fill(Brand.ink).frame(width: 14, height: 4)
                    Text(L("Focus")).foregroundStyle(Brand.muted)
                    Text(L10n.duration(focusRounds.reduce(0) { $0 + $1.focused }))
                        .font(Brand.mono(12, .medium))
                }
                .font(.caption)
                .fixedSize()
                .help(L("Focus rounds from the Focus timer"))
            }
            Spacer(minLength: 0)
            zoomControls
            Text(L("Colour by")).foregroundStyle(Brand.muted).fixedSize()
            Picker(L("Colour by"), selection: Binding(
                get: { coloring },
                set: { storedColoring = $0.rawValue })) {
                ForEach(L10n.inSegmentOrder(TimelineColoring.allCases)) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            .fixedSize()
            .help(L("Colour the timeline by app or by project"))
        }
        .font(.caption)
    }

    /// Zoom out, zoom in and back to the whole day. Pinching on the trackpad does the same,
    /// and a two-finger swipe sideways moves along the day while zoomed in.
    private var zoomControls: some View {
        HStack(spacing: 4) {
            if isZoomed {
                Text(Clock.range(shownWindow.lo, shownWindow.hi, spaced: true))
                    .font(Brand.mono(11))
                    .foregroundStyle(Brand.muted)
                    .fixedSize()
                    .padding(.trailing, 4)
            }
            Button { zoom(by: 0.5) } label: { Image(systemName: "minus.magnifyingglass") }
                .buttonStyle(.brandIcon)
                .keyboardShortcut("-", modifiers: .command)
                .disabled(!isZoomed)
                .help(L("Zoom out (⌘−)"))
                .accessibilityLabel(L("Zoom out"))
            Button { zoom(by: 2, at: zoomAnchor) } label: { Image(systemName: "plus.magnifyingglass") }
                .buttonStyle(.brandIcon)
                .keyboardShortcut("=", modifiers: .command)
                .disabled(shownWindow.span <= TimelineZoom.minSpan + 1)
                .help(L("Zoom in (⌘+). Pinch on the trackpad to zoom where the pointer is."))
                .accessibilityLabel(L("Zoom in"))
            Button(L("Fit")) { zoom = nil }
                .buttonStyle(.brandSecondary)
                .controlSize(.small)
                .keyboardShortcut("0", modifiers: .command)
                .disabled(!isZoomed)
                .help(L("Show the whole day (⌘0)"))
        }
        .padding(.trailing, 8)
    }

    @ViewBuilder
    private var blocksSection: some View {
        let shown = blocks.filter { $0.active >= 60 }
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(L("Tracked automatically"))
            if shown.isEmpty && !ignored.ids.isEmpty {
                Text(L("Everything tracked on this day is ignored."))
                    .foregroundStyle(Brand.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 16)
            } else if shown.isEmpty {
                Text(isToday
                     ? L("Nothing yet. Keep working: Tickless records what is in front and groups it here.")
                     : L("Nothing was tracked on this day."))
                    .foregroundStyle(Brand.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 16)
            } else {
                VStack(spacing: 0) {
                    ForEach(shown) { block in
                        BlockRow(block: block, createEntry: {
                            draft = EntryDraft(start: block.start, end: block.end, projectID: block.projectID,
                                               title: block.topTitles.first?.title ?? block.topApps.first?.name ?? "")
                        }, ignore: { model.ignoreActivities(block.activityIDs) })
                        if block.id != shown.last?.id { Hairline() }
                    }
                }
                .card()
                if shown.count < blocks.count {
                    Text(shortNote(blocks.count - shown.count))
                        .font(.caption)
                        .foregroundStyle(Brand.muted)
                }
            }
            if !ignored.ids.isEmpty { ignoredNote }
        }
    }

    private func shortNote(_ count: Int) -> String {
        count == 1
            ? L("1 stretch under a minute is not listed. It still counts in totals.")
            : L("\(count) stretches under a minute are not listed. They still count in totals.")
    }

    /// How much was ignored on this day, with a way to bring it back.
    private var ignoredNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.slash").foregroundStyle(Brand.muted)
            Text(ignored.seconds < 60
                 ? L("Under a minute ignored on this day. It is left out of every total and report.")
                 : L("\(L10n.duration(ignored.seconds)) ignored on this day. It is left out of every total and report."))
                .foregroundStyle(Brand.muted)
            Button { model.restoreActivities(ignored.ids) } label: {
                Text(L("Restore")).underline().foregroundStyle(Brand.ink)
            }
                .buttonStyle(.plain)
                .help(L("Count the ignored time again"))
        }
        .font(.caption)
    }

    @ViewBuilder
    private var entriesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(L("Time entries"))
            if entries.isEmpty {
                Text(L("Entries are time you file deliberately: a meeting away from the Mac, or tracked work you want to bill. Drag across the timeline to add one."))
                    .foregroundStyle(Brand.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 16)
            } else {
                VStack(spacing: 0) {
                    ForEach(entries) { entry in
                        if renaming?.id == entry.id {
                            entryRow(entry)
                        } else {
                            Button { draft = EntryDraft(entry) } label: { entryRow(entry) }
                                .buttonStyle(.plain)
                                .contextMenu { entryMenu(entry) }
                        }
                        if entry.id != entries.last?.id { Hairline() }
                    }
                }
                .card()
            }
        }
    }

    private func entryRow(_ entry: TimeEntry) -> some View {
        HStack(spacing: 14) {
            Text(Clock.range(entry.start, entry.end))
                .font(Brand.mono(12))
                .foregroundStyle(Brand.muted)
                .frame(width: 132, alignment: .leading)
            ProjectDot(color: model.color(for: entry.projectID))
            VStack(alignment: .leading, spacing: 2) {
                if renaming?.id == entry.id {
                    TextField(L("Title"), text: Binding(get: { renaming?.title ?? "" }, set: { renaming?.title = $0 }))
                        .textFieldStyle(.plain)
                        .fontWeight(.medium)
                        .focused($renameFocused)
                        .onAppear { renameFocused = true }
                        .onSubmit { finishRenaming(entry) }
                        .onExitCommand { renaming = nil }
                        .onChange(of: renameFocused) { _, focused in if !focused { finishRenaming(entry) } }
                } else {
                    Text(entry.title.isEmpty ? L("Untitled") : entry.title)
                        .fontWeight(.medium)
                        .foregroundStyle(entry.title.isEmpty ? Brand.muted : Brand.ink)
                        .lineLimit(1)
                }
                Text(model.tree.shownPath(entry.projectID))
                    .font(.callout)
                    .foregroundStyle(Brand.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            StatusBadge(status: entry.billing)
            Text(L10n.duration(entry.duration))
                .font(Brand.mono(13, .medium))
                .frame(width: 76, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private func finishRenaming(_ entry: TimeEntry) {
        guard let title = renaming?.title.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        renaming = nil
        guard title != entry.title else { return }
        var renamed = entry
        renamed.title = title
        model.update(renamed)
    }

    @ViewBuilder
    private func entryMenu(_ entry: TimeEntry) -> some View {
        Button(L("Rename")) { renaming = entry }
        Menu(L("File under")) {
            AssignMenu { projectID in
                var filed = entry
                filed.projectID = projectID
                model.update(filed)
            }
        }
        Menu(L("Set status")) {
            ForEach(BillingStatus.allCases) { status in
                Button(L10n.text(status.label)) { model.setBilling(status, entryIDs: [entry.id]) }
            }
        }
        Divider()
        Button(L("Delete entry"), role: .destructive) { pendingDelete = [entry.id] }
    }
}

/// A few lines on the day, for a standup note, written by the chosen AI provider on request.
private struct DayRecap: View {
    @Environment(AppModel.self) private var model
    let from: Double
    let to: Double
    @State private var recap: StoredSummary?
    @State private var failure: String?
    @State private var writing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SectionLabel(L("Recap"))
                Spacer(minLength: 12)
                if let recap {
                    Button(L("Copy")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(recap.text, forType: .string)
                    }
                    .buttonStyle(.brandSecondary)
                }
                Button(recap == nil ? L("Recap this day") : L("Write again"), action: write)
                    .buttonStyle(recap == nil ? .brandPrimary : .brandSecondary)
                    .disabled(writing)
            }
            if writing {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("Writing…")).foregroundStyle(Brand.muted)
                }
            } else if let failure {
                Text(failure).foregroundStyle(Brand.ink).textSelection(.enabled)
            } else if let recap {
                Text(recap.text)
                    .foregroundStyle(Brand.ink)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: 720, alignment: .leading)
            } else {
                Text(model.aiEngine == .device
                     ? L("A short account of this day for a standup note, written on this Mac.")
                     : L("A short account of this day for a standup note, written by \(model.aiEngine.provider) with your key when you press the button."))
                    .foregroundStyle(Brand.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
        .task { recap = model.store.summary(from: from, to: to) }
    }

    private func write() {
        writing = true
        failure = nil
        Task {
            let result = await model.summarize(from: from, to: to)
            writing = false
            switch result {
            case .success(let written): recap = written
            case .failure(let reason): failure = reason.message
            }
        }
    }
}

private struct BlockRow: View {
    @Environment(AppModel.self) private var model
    let block: Block
    let createEntry: () -> Void
    let ignore: () -> Void
    @State private var open = false

    private struct Item: Identifiable {
        let id: String
        var label: String
        var detail: String
        var seconds: Double = 0
        var activityIDs: [Int64] = []
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                Text(Clock.range(block.start, block.end))
                    .font(Brand.mono(12))
                    .foregroundStyle(Brand.muted)
                    .frame(width: 132, alignment: .leading)
                ProjectDot(color: model.color(for: block.projectID))
                VStack(alignment: .leading, spacing: 2) {
                    Menu {
                        AssignMenu { model.assign(block.activityIDs, to: $0) }
                        Button(L("Let rules decide")) { model.letRulesDecide(block.activityIDs) }
                    } label: {
                        Text(model.tree.shownName(block.projectID))
                            .fontWeight(.medium)
                            .foregroundStyle(block.projectID == nil ? Brand.muted : Brand.ink)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help(L("File this block under a project"))
                    Text(summary).font(.callout).foregroundStyle(Brand.muted).lineLimit(1)
                }
                Spacer(minLength: 12)
                Text(L10n.duration(block.active))
                    .font(Brand.mono(13, .medium))
                    .frame(width: 76, alignment: .trailing)
                Button { open.toggle() } label: {
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.brandIcon)
                .help(open ? L("Hide what was in front") : L("Show the windows and tabs in this block"))
                .accessibilityLabel(open ? L("Hide details") : L("Show details"))
                Button(L("Ignore"), action: ignore)
                    .buttonStyle(.brandSecondary)
                    .help(L("Leave this stretch out of your totals and reports. You can restore it from this day."))
                Button(L("Create entry"), action: createEntry)
                    .buttonStyle(.brandSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)

            if open || DemoStage.shared.openBlocks {
                let items = self.items
                VStack(spacing: 0) {
                    ForEach(items.prefix(10)) { item in
                        HStack(spacing: 10) {
                            Text(item.label).lineLimit(1).truncationMode(.middle)
                            Text(item.detail).font(.caption).foregroundStyle(Brand.muted).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(L10n.duration(item.seconds)).font(Brand.mono(11.5)).foregroundStyle(Brand.muted)
                        }
                        .font(.callout)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                        .contextMenu {
                            Menu(L("File under")) { AssignMenu { model.assign(item.activityIDs, to: $0) } }
                            Button(L("Let rules decide")) { model.letRulesDecide(item.activityIDs) }
                        }
                    }
                    if items.count > 10 {
                        Text(L("…and \(L10n.count(items.count - 10, .shorterItems))"))
                            .font(.caption)
                            .foregroundStyle(Brand.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                    }
                }
                .padding(.leading, 16 + 132 + 14 + 8 + 14)
                .padding(.trailing, 16)
                .padding(.bottom, 10)
            }
        }
    }

    private var summary: String {
        let apps = block.topApps.prefix(3).map(\.name).joined(separator: ", ")
        if let title = block.topTitles.first?.title { return "\(apps) · \(title)" }
        return apps
    }

    /// Every window, tab and document seen in the block, longest first.
    private var items: [Item] {
        var out: [String: Item] = [:]
        for segment in block.segments {
            guard let a = segment.activity else { continue }
            let host = hostOf(a.url)
            let label = !a.title.isEmpty ? a.title : (!host.isEmpty ? host : a.app)
            let detail = !host.isEmpty ? host : (label == a.app ? "" : a.app)
            let key = a.bundleID + "\u{1}" + label + "\u{1}" + host
            var item = out[key] ?? Item(id: key, label: label, detail: detail)
            item.seconds += segment.duration
            item.activityIDs.append(a.id)
            out[key] = item
        }
        return out.values.sorted { ($0.seconds, $1.id) > ($1.seconds, $0.id) }
    }
}

/// The day drawn left to right: time entries on top, automatic activity underneath.
/// Dragging across it starts a new entry for that span.
struct TimelineStrip: View {
    @Environment(AppModel.self) private var model
    let lo: Double
    let hi: Double
    /// Midnight at the start of the day shown, so time labels fall on round times.
    let dayStart: Double
    let dayEnd: Double
    let activities: [Activity]
    let entries: [TimeEntry]
    let focus: [FocusSession]
    let showNow: Bool
    let zoomed: Bool
    /// The lane colour of an activity, and its app's colour when the lane is coloured by app.
    let color: (Activity) -> Color
    let appColor: ((Activity) -> Color)?
    let onSelect: (Double, Double) -> Void
    let onOpenEntry: (TimeEntry) -> Void
    /// Zoom by a factor (above 1 is closer) around a time, and slide by seconds.
    let onZoom: (Double, Double) -> Void
    let onPan: (Double) -> Void

    @State private var drag: ClosedRange<Double>?
    /// The entry being moved or resized, as it would be saved now.
    @State private var moving: TimeEntry?
    @State private var hover: Double?
    @State private var wheel = WheelMonitor()
    @State private var pinch: CGFloat = 1

    private let axisHeight: CGFloat = 18
    private let entryTop: CGFloat = 22
    private let entryHeight: CGFloat = 26
    private let activityTop: CGFloat = 54
    private let activityHeight: CGFloat = 40
    private var focusTop: CGFloat { activityTop + activityHeight + 5 }
    private let focusHeight: CGFloat = 4
    /// The focus band takes room only on days that have focus rounds.
    private var height: CGFloat { focus.isEmpty ? activityTop + activityHeight : focusTop + focusHeight }

    private func snap(_ t: Double) -> Double { (t / 300).rounded() * 300 }

    /// The pointer's time, or the one a self-capture run asks for.
    private var shownHover: Double? {
        if let hover { return hover }
        guard let hour = DemoStage.shared.hoverHour else { return nil }
        return Clock.startOfDay(Date(timeIntervalSince1970: lo)).timeIntervalSince1970 + hour * 3600
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let scale = width / CGFloat(hi - lo)
                let time: (CGFloat) -> Double = { x in lo + Double(min(max(0, x), width) / scale) }
                let _ = wheel.configure(secondsPerPoint: Double(1 / scale), zoomed: zoomed,
                                        onZoom: onZoom, onPan: onPan)

                ZStack(alignment: .topLeading) {
                    Canvas { context, size in
                        draw(&context, size: size, scale: scale)
                    }
                    ForEach(entries) { saved in
                        let entry = moving.flatMap { $0.id == saved.id ? $0 : nil } ?? saved
                        let start = max(entry.start, lo), end = min(entry.end, hi)
                        if end > start {
                            let width = max(8, CGFloat(end - start) * scale)
                            entryChip(entry)
                                .highPriorityGesture(dragging(saved, .whole, scale: scale))
                                .overlay(alignment: .leading) {
                                    if width >= 24, saved.start >= lo { edge(saved, .start, scale: scale) }
                                }
                                .overlay(alignment: .trailing) {
                                    if width >= 24, saved.end <= hi { edge(saved, .end, scale: scale) }
                                }
                                .frame(width: width, height: entryHeight)
                                .offset(x: CGFloat(start - lo) * scale, y: entryTop)
                        }
                    }
                    if let drag {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Brand.ink.opacity(0.12))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Brand.ink, lineWidth: 1))
                            .frame(width: max(1, CGFloat(drag.upperBound - drag.lowerBound) * scale),
                                   height: height - entryTop)
                            .offset(x: CGFloat(drag.lowerBound - lo) * scale, y: entryTop)
                            .allowsHitTesting(false)
                    }
                    if let hover = shownHover, drag == nil {
                        Rectangle()
                            .fill(Brand.ink.opacity(0.45))
                            .frame(width: 1, height: height - axisHeight)
                            .offset(x: CGFloat(hover - lo) * scale, y: axisHeight)
                            .allowsHitTesting(false)
                        if let activity = activities.last(where: { $0.start <= hover && hover < $0.end }) {
                            let cardWidth = min(340, width)
                            ActivityHoverCard(activity: activity, time: hover, appColor: appColor?(activity))
                                .environment(\.layoutDirection, L10n.language.direction)
                                .frame(width: cardWidth, alignment: .leading)
                                .offset(x: min(max(0, CGFloat(hover - lo) * scale - cardWidth / 2), width - cardWidth),
                                        y: height + 8)
                                .allowsHitTesting(false)
                        }
                    }
                }
                .frame(width: width, height: height, alignment: .topLeading)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            let a = snap(time(value.startLocation.x)), b = snap(time(value.location.x))
                            drag = min(a, b)...max(a, b)
                        }
                        .onEnded { _ in
                            if let drag, drag.upperBound - drag.lowerBound >= 300 {
                                onSelect(drag.lowerBound, drag.upperBound)
                            }
                            drag = nil
                        }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            let factor = Double(value.magnification / pinch)
                            pinch = value.magnification
                            onZoom(factor, time(value.startAnchor.x * width))
                        }
                        .onEnded { _ in pinch = 1 }
                )
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        hover = time(point.x)
                        wheel.pointer = hover
                    case .ended:
                        hover = nil
                        wheel.pointer = nil
                    }
                }
            }
            .frame(height: height)
            // The strip is a clock drawn flat: it runs left to right in every language.
            .environment(\.layoutDirection, .leftToRight)
            .onAppear { wheel.start() }
            // The saved entry has arrived, so the dragged copy can go.
            .onChange(of: entries) { moving = nil }
            .onDisappear { wheel.stop() }
            .zIndex(1)

            Text(readout)
                .font(.caption)
                .foregroundStyle(Brand.muted)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The pointer is followed across the window, because the entry itself moves under it.
    private func dragging(_ entry: TimeEntry, _ part: EntryDrag.Part, scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { moving = moved(entry, part, by: Double($0.translation.width / scale)) }
            .onEnded { value in
                let result = moved(entry, part, by: Double(value.translation.width / scale))
                if result == entry { moving = nil } else { model.update(result) }
            }
    }

    private func moved(_ entry: TimeEntry, _ part: EntryDrag.Part, by seconds: Double) -> TimeEntry {
        EntryDrag.dragged(entry, part, by: seconds, in: dayStart...dayEnd)
    }

    private func edge(_ entry: TimeEntry, _ part: EntryDrag.Part, scale: CGFloat) -> some View {
        Color.clear
            .frame(width: 6)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active = phase { NSCursor.resizeLeftRight.set() } else { NSCursor.arrow.set() }
            }
            .highPriorityGesture(dragging(entry, part, scale: scale))
            .accessibilityHidden(true)
    }

    private func entryChip(_ entry: TimeEntry) -> some View {
        let color = model.color(for: entry.projectID)
        let name = entry.title.isEmpty ? model.tree.shownName(entry.projectID) : entry.title
        return Button { onOpenEntry(entry) } label: {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(name)
                    .font(.caption)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Brand.ink, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L10n.reading("\(name) · " + Clock.range(entry.start, entry.end, spaced: true)))
        .accessibilityAction(named: Text(L("Start 5 minutes earlier"))) { model.update(moved(entry, .start, by: -300)) }
        .accessibilityAction(named: Text(L("Start 5 minutes later"))) { model.update(moved(entry, .start, by: 300)) }
        .accessibilityAction(named: Text(L("End 5 minutes earlier"))) { model.update(moved(entry, .end, by: -300)) }
        .accessibilityAction(named: Text(L("End 5 minutes later"))) { model.update(moved(entry, .end, by: 300)) }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize, scale: CGFloat) {
        // Lanes.
        let entryLane = CGRect(x: 0, y: entryTop, width: size.width, height: entryHeight)
        let activityLane = CGRect(x: 0, y: activityTop, width: size.width, height: activityHeight)
        context.fill(Path(roundedRect: entryLane, cornerRadius: 5), with: .color(Brand.track.opacity(0.55)))
        context.fill(Path(roundedRect: activityLane, cornerRadius: 5), with: .color(Brand.track))

        // Time grid and labels: hours when the whole day shows, down to five minutes zoomed in.
        let step = TimelineZoom.tickStep(pointsPerSecond: Double(scale))
        var tick = dayStart + ((lo - dayStart) / step).rounded(.up) * step
        while tick <= hi + 1 {
            let x = CGFloat(tick - lo) * scale
            let onHour = (tick - dayStart).truncatingRemainder(dividingBy: 3600) == 0
            var line = Path()
            line.move(to: CGPoint(x: x, y: axisHeight))
            line.addLine(to: CGPoint(x: x, y: size.height))
            context.stroke(line, with: .color(Brand.hairline.opacity(onHour ? 1 : 0.6)), lineWidth: 1)
            // A label needs room to its right before the strip ends.
            if CGFloat(hi - tick) * scale >= 30 {
                let date = Date(timeIntervalSince1970: tick)
                let label = onHour
                    ? date.formatted(L10n.date.hour())
                    : Self.minuteLabel(date)
                context.draw(Text(label).font(Brand.mono(10)).foregroundStyle(onHour ? Brand.muted : Brand.muted.opacity(0.8)),
                             at: CGPoint(x: x + 3, y: 0), anchor: .topLeading)
            }
            tick += step
        }

        // Activity, coloured by app or by project.
        var clip = context
        clip.clip(to: Path(roundedRect: activityLane, cornerRadius: 5))
        for activity in activities {
            let start = max(activity.start, lo), end = min(activity.end, hi)
            guard end > start else { continue }
            let rect = CGRect(x: CGFloat(start - lo) * scale, y: activityTop,
                              width: max(1, CGFloat(end - start) * scale), height: activityHeight)
            clip.fill(Path(rect), with: .color(color(activity)))
        }

        // Focus rounds: solid ink when finished, an outline when stopped early.
        for round in focus {
            let start = max(round.start, lo), end = min(round.end, hi)
            guard end > start else { continue }
            let rect = CGRect(x: CGFloat(start - lo) * scale, y: focusTop,
                              width: max(2, CGFloat(end - start) * scale), height: focusHeight)
            let shape = Path(roundedRect: rect, cornerRadius: focusHeight / 2)
            if round.completed {
                context.fill(shape, with: .color(Brand.ink))
            } else {
                context.stroke(shape, with: .color(Brand.ink.opacity(0.6)), lineWidth: 1)
            }
        }

        if showNow {
            let now = Date().timeIntervalSince1970
            if now >= lo && now <= hi {
                let x = CGFloat(now - lo) * scale
                var line = Path()
                line.move(to: CGPoint(x: x, y: axisHeight))
                line.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(line, with: .color(Brand.signal), lineWidth: 2)
            }
        }
    }

    private static var uses12Hour: Bool {
        (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: L10n.locale) ?? "").contains("a")
    }

    /// "2:15" between hour labels, with no AM or PM and no leading zero; "14:15" on a 24-hour clock.
    private static func minuteLabel(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0, minute = parts.minute ?? 0
        let shown = uses12Hour ? (hour % 12 == 0 ? 12 : hour % 12) : hour
        return "\(shown):" + String(format: "%02d", minute)
    }

    private var readout: String {
        if let drag {
            return L("New entry \(Clock.time(drag.lowerBound)) – \(Clock.time(drag.upperBound)) · \(L10n.duration(drag.upperBound - drag.lowerBound))")
        }
        guard let hover = shownHover else {
            return L("Drag across the timeline to add time by hand, for a meeting or anything away from the Mac.")
        }
        var parts = [Clock.time(hover)]
        if let entry = entries.last(where: { $0.start <= hover && hover < $0.end }) {
            parts.append(L("Entry: \(entry.title.isEmpty ? model.tree.shownName(entry.projectID) : entry.title)"))
        }
        if let round = focus.last(where: { $0.start <= hover && hover < $0.end }) {
            parts.append(L("Focus") + (round.intent.isEmpty ? "" : ": " + round.intent))
        }
        if !activities.contains(where: { $0.start <= hover && hover < $0.end }), parts.count == 1 {
            parts.append(L("nothing tracked"))
        }
        return parts.joined(separator: " · ")
    }
}


/// What was in front at the moment under the pointer: app, window or tab, address, project.
private struct ActivityHoverCard: View {
    @Environment(AppModel.self) private var model
    let activity: Activity
    let time: Double
    /// The app's colour on the lane, when the lane is coloured by app.
    var appColor: Color?

    private var address: String {
        if !activity.url.isEmpty {
            let host = hostOf(activity.url)
            let path = URLComponents(string: activity.url)?.path ?? ""
            return path.count > 1 ? host + path : host
        }
        return activity.path
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(Clock.time(time)).font(Brand.mono(15, .medium))
                Spacer()
                Text(Clock.range(activity.start, activity.end) + " · " + L10n.duration(activity.duration))
                    .font(Brand.mono(10.5))
                    .foregroundStyle(Brand.muted)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if let appColor { ProjectDot(color: appColor) }
                    SectionLabel(activity.app)
                }
                if !activity.title.isEmpty {
                    Text(activity.title).fontWeight(.medium).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                if !address.isEmpty {
                    Text(address).font(.caption).foregroundStyle(Brand.muted).lineLimit(1).truncationMode(.middle)
                }
            }
            Hairline()
            HStack(spacing: 6) {
                // One coloured dot per card: the app's when the lane shows apps, else the project's.
                if appColor == nil { ProjectDot(color: model.color(for: activity.projectID)) }
                Text(model.tree.shownPath(activity.projectID)).lineLimit(1)
                Spacer(minLength: 8)
                if activity.projectID != nil {
                    Text(activity.manual ? L("filed by hand") : L("filed by a rule")).foregroundStyle(Brand.muted)
                }
            }
            .font(.caption)
        }
        .padding(12)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Brand.hairline))
        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
    }
}

/// Sideways swipes and ⌘-scrolling over the timeline, which SwiftUI has no gesture for.
/// Only events over the strip are taken; scrolling the page up and down passes through.
@MainActor
final class WheelMonitor {
    /// The time under the pointer, or nil when the pointer is elsewhere.
    var pointer: Double?
    private var token: Any?
    private var secondsPerPoint: Double = 1
    private var zoomed = false
    private var onZoom: ((Double, Double) -> Void)?
    private var onPan: ((Double) -> Void)?

    func configure(secondsPerPoint: Double, zoomed: Bool,
                   onZoom: @escaping (Double, Double) -> Void, onPan: @escaping (Double) -> Void) {
        self.secondsPerPoint = secondsPerPoint
        self.zoomed = zoomed
        self.onZoom = onZoom
        self.onPan = onPan
    }

    func start() {
        guard token == nil else { return }
        token = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            // Local monitors run on the main thread. Only the deltas cross into the main actor.
            let step = Wheel(dx: Double(event.scrollingDeltaX), dy: Double(event.scrollingDeltaY),
                             precise: event.hasPreciseScrollingDeltas,
                             command: event.modifierFlags.contains(.command))
            let taken = MainActor.assumeIsolated { self?.handle(step) ?? false }
            return taken ? nil : event
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
    }

    private struct Wheel: Sendable {
        let dx: Double
        let dy: Double
        let precise: Bool
        let command: Bool
    }

    private func handle(_ step: Wheel) -> Bool {
        guard let pointer else { return false }
        // A mouse wheel moves in lines, a trackpad in points.
        let unit: Double = step.precise ? 1 : 12
        let dx = step.dx * unit
        let dy = step.dy * unit
        if step.command, abs(dy) > abs(dx) {
            onZoom?(exp(dy * 0.01), pointer)
            return true
        }
        guard zoomed, abs(dx) > abs(dy) else { return false }
        onPan?(-dx * secondsPerPoint)
        return true
    }
}
