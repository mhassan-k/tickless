import SwiftUI
import TicklessCore

/// Everything captured in a period. "By category" shows it four ways at once (websites,
/// apps, windows and documents, keywords); "By app" drills from each app into its windows.
struct ActivitiesView: View {
    @Environment(AppModel.self) private var model
    @State private var range = DateRange()
    @State private var search = ""
    @State private var groups: [AppGroup] = []
    @State private var total: Double = 0
    @State private var expanded: Set<String> = []
    @State private var ruleDraft: RuleDraft?
    @State private var pendingDelete: PendingDelete?
    @State private var mode: Mode = .category
    @State private var breakdown = Breakdown()
    @State private var showAll: Set<String> = []

    enum Mode: String, CaseIterable, Identifiable {
        case category, app
        var id: String { rawValue }
        var label: String { self == .category ? L("By category") : L("By app") }
    }

    enum Kind { case website, app, window, keyword }

    struct ItemGroup: Identifiable {
        let id: String
        var title: String
        var url: String
        var path: String
        var seconds: Double = 0
        var projects: Set<Int64?> = []
        var activityIDs: [Int64] = []

        var headline: String {
            if !title.isEmpty { return title }
            if !url.isEmpty { return url }
            if !path.isEmpty { return (path as NSString).lastPathComponent }
            return L("No window title")
        }

        var detail: String {
            if !url.isEmpty { return hostOf(url) }
            return path
        }
    }

    struct AppGroup: Identifiable {
        let id: String
        var app: String
        var seconds: Double = 0
        var projects: Set<Int64?> = []
        var activityIDs: [Int64] = []
        var items: [ItemGroup] = []
        var hiddenItems = 0
    }

    struct PendingDelete: Identifiable {
        let id = UUID()
        let label: String
        let activityIDs: [Int64]
    }

    private struct LoadKey: Equatable {
        let range: DateRange
        let search: String
        let revision: Int
    }

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(eyebrow: range.summary, title: L("Activities"), detail: summary) {
                RangeBar(range: $range)
                Button(L("Export CSV…")) { export() }
                    .buttonStyle(.brandSecondary)
                    .disabled(groups.isEmpty)
            }
            HStack(spacing: 10) {
                Picker(L("Grouping"), selection: $mode) {
                    ForEach(L10n.inSegmentOrder(Mode.allCases)) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 12)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Brand.muted)
                    TextField(L("Search apps, titles and addresses"), text: $search)
                        .textFieldStyle(.plain)
                        .frame(width: 220)
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .foregroundStyle(Brand.muted)
                            .accessibilityLabel(L("Clear search"))
                    }
                }
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(Brand.surface, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Brand.hairline))
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 14)
            Hairline()

            if groups.isEmpty {
                EmptyState(symbol: "list.bullet.rectangle",
                           title: search.isEmpty ? L("Nothing tracked in this period") : L("No matches"),
                           message: search.isEmpty
                               ? L("Activity appears here on its own as you use your Mac.")
                               : L("Nothing captured in this period matches “\(search)”."))
            } else if mode == .category {
                ScrollView {
                    VStack(spacing: 12) {
                        HStack(alignment: .top, spacing: 12) {
                            categoryCard(L("Websites"), key: "sites", rows: breakdown.websites, hidden: breakdown.hidden.websites,
                                         kind: .website, empty: websitesHint)
                            categoryCard(L("Applications"), key: "apps", rows: breakdown.apps, hidden: 0,
                                         kind: .app, empty: "")
                        }
                        HStack(alignment: .top, spacing: 12) {
                            categoryCard(L("Windows and documents"), key: "windows", rows: breakdown.windows,
                                         hidden: breakdown.hidden.windows, kind: .window, empty: windowsHint)
                            categoryCard(L("Keywords"), key: "words", rows: breakdown.keywords, hidden: breakdown.hidden.keywords,
                                         kind: .keyword, empty: L("Keywords come from window titles and page addresses."))
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 20)
                }
            } else {
                List {
                    ForEach(groups) { group in
                        DisclosureGroup(isExpanded: Binding(
                            get: { expanded.contains(group.id) },
                            set: { if $0 { expanded.insert(group.id) } else { expanded.remove(group.id) } }
                        )) {
                            ForEach(group.items) { item in
                                itemRow(item, in: group)
                            }
                            if group.hiddenItems > 0 {
                                Text(L("…and \(L10n.count(group.hiddenItems, .shorterItems))"))
                                    .font(.caption)
                                    .foregroundStyle(Brand.muted)
                            }
                        } label: {
                            appRow(group)
                        }
                    }
                }
                .listStyle(.inset)
                .onPaper()
            }
        }
        .task(id: LoadKey(range: range, search: search, revision: model.revision)) { load() }
        .onChange(of: DemoStage.shared.activitiesByApp) { _, byApp in mode = byApp ? .app : .category }
        .onChange(of: DemoStage.shared.search) { _, text in search = text }
        .sheet(item: $ruleDraft) { RuleEditor(draft: $0) }
        .confirmationDialog(
            L("Delete this activity from your history?"),
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { pending in
            Button(L("Delete \(L10n.count(pending.activityIDs.count, .records))"), role: .destructive) {
                model.deleteActivities(pending.activityIDs)
            }
        } message: { pending in
            Text(L("“\(pending.label)” will be removed from this period. This cannot be undone."))
        }
    }

    // MARK: Categories

    private var summary: String {
        guard !groups.isEmpty else { return "" }
        let apps = L10n.count(groups.count, .apps)
        guard !breakdown.websites.isEmpty else { return L("\(L10n.duration(total)) in \(apps)") }
        let sites = L10n.count(breakdown.websites.count + breakdown.hidden.websites, .websites)
        return L("\(L10n.duration(total)) in \(apps) and \(sites)")
    }

    private var websitesHint: String {
        L("No page addresses in this period. Tickless asks each browser once for the tab in front; check Privacy & Settings if you turned one down.")
    }

    private var windowsHint: String {
        model.accessibilityGranted
            ? L("No window titles in this period.")
            : L("Window titles and documents need Accessibility. Allow it in the notice at the top.")
    }

    private func categoryCard(_ title: String, key: String, rows: [Breakdown.Row], hidden: Int,
                              kind: Kind, empty: String) -> some View {
        let open = showAll.contains(key)
        let shown = open ? rows : Array(rows.prefix(8))
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                SectionLabel(title)
                Spacer()
                if !rows.isEmpty {
                    Text("\(rows.count + hidden)").font(Brand.mono(10.5)).foregroundStyle(Brand.muted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)
            if rows.isEmpty {
                Text(empty)
                    .font(.callout)
                    .foregroundStyle(Brand.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            }
            ForEach(shown) { row in
                Hairline()
                categoryRow(row, kind: kind)
            }
            if rows.count > 8 {
                Hairline()
                Button(open ? L("Show fewer") : L("Show all \(rows.count)")) {
                    if open { showAll.remove(key) } else { showAll.insert(key) }
                }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(Brand.muted)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func detail(_ row: Breakdown.Row, kind: Kind) -> String {
        switch kind {
        case .website:
            return row.variety.count > 1 ? L10n.count(row.variety.count, .pages) : ""
        case .app:
            return row.variety.count > 1 ? L10n.count(row.variety.count, .windows) : ""
        case .window:
            return row.detail
        case .keyword:
            return ""
        }
    }

    private func categoryRow(_ row: Breakdown.Row, kind: Kind) -> some View {
        HStack(spacing: 10) {
            Text(L10n.duration(row.seconds))
                .font(Brand.mono(12))
                .foregroundStyle(Brand.ink)
                .frame(width: 62, alignment: .trailing)
            projectDots(row.projects)
            Text(row.label).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Text(detail(row, kind: kind)).font(.caption).foregroundStyle(Brand.muted).lineLimit(1)
            Menu { rowMenu(row, kind: kind) } label: {
                Image(systemName: "ellipsis").foregroundStyle(Brand.muted)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L("File under a project, make a rule, or stop tracking"))
            .accessibilityLabel(L("Actions for \(row.label)"))
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .contextMenu { rowMenu(row, kind: kind) }
    }

    /// The colour of the project a row is filed under; two dots when it is split across projects.
    private func projectDots(_ projects: Set<Int64?>) -> some View {
        let ids = projects.sorted { ($0 ?? -1) < ($1 ?? -1) }
        return HStack(spacing: -3) {
            ForEach(Array(ids.prefix(2).enumerated()), id: \.offset) { _, id in
                ProjectDot(color: model.color(for: id))
            }
        }
        .frame(width: 14, alignment: .leading)
        .help(ids.count == 1 ? model.tree.shownPath(ids[0]) : L10n.count(ids.count, .projects))
    }

    @ViewBuilder
    private func rowMenu(_ row: Breakdown.Row, kind: Kind) -> some View {
        let project: Int64? = row.projects.count == 1 ? (row.projects.first ?? nil) : nil
        Menu(L("File under")) { AssignMenu { model.assign(row.activityIDs, to: $0) } }
        Button(L("Let rules decide")) { model.letRulesDecide(row.activityIDs) }
        Divider()
        switch kind {
        case .website:
            Button(L("Always file \(row.label) under…")) {
                ruleDraft = RuleDraft(projectID: project, field: .url, keyword: row.label)
            }
            Button(L("Never track \(row.label)")) { model.addExclusion(kind: .domain, value: row.label) }
        case .app:
            Button(L("Always file \(row.label) under…")) {
                ruleDraft = RuleDraft(projectID: project, field: .app, keyword: row.label)
            }
            Button(L("Never track \(row.label)")) { model.addExclusion(kind: .app, value: row.label) }
        case .window:
            Button(L("New rule from this title…")) {
                ruleDraft = RuleDraft(projectID: project, field: .title, keyword: row.label)
            }
        case .keyword:
            Button(L("Always file “\(row.label)” under…")) {
                ruleDraft = RuleDraft(projectID: project, field: .any, keyword: row.label)
            }
        }
        Divider()
        Button(L("Show what is behind this")) {
            search = row.label
            mode = .app
        }
        Button(L("Delete from history…"), role: .destructive) {
            pendingDelete = PendingDelete(label: row.label, activityIDs: row.activityIDs)
        }
    }

    // MARK: Rows

    private func projectSummary(_ projects: Set<Int64?>) -> some View {
        Group {
            if projects.count == 1, let only = projects.first {
                ProjectLabel(projectID: only)
            } else {
                Text(L10n.count(projects.count, .projects)).foregroundStyle(Brand.muted)
            }
        }
        .frame(width: 170, alignment: .leading)
    }

    private func appRow(_ group: AppGroup) -> some View {
        HStack(spacing: 12) {
            Text(group.app).fontWeight(.medium).lineLimit(1)
            Spacer()
            projectSummary(group.projects)
            ShareBar(fraction: total > 0 ? group.seconds / total : 0)
            Text(L10n.duration(group.seconds)).font(Brand.mono(12, .medium)).frame(width: 76, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .contextMenu {
            Menu(L("File all under")) { AssignMenu { model.assign(group.activityIDs, to: $0) } }
            Button(L("Let rules decide")) { model.letRulesDecide(group.activityIDs) }
            Divider()
            Button(L("New rule for \(group.app)…")) {
                ruleDraft = RuleDraft(projectID: nil, field: .app, keyword: group.app)
            }
            Button(L("Never track \(group.app)")) { model.addExclusion(kind: .app, value: group.app) }
            Divider()
            Button(L("Delete from history…"), role: .destructive) {
                pendingDelete = PendingDelete(label: group.app, activityIDs: group.activityIDs)
            }
        }
    }

    private func itemRow(_ item: ItemGroup, in group: AppGroup) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.headline).lineLimit(1)
                if !item.detail.isEmpty {
                    Text(item.detail).font(.caption).foregroundStyle(Brand.muted).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
            projectSummary(item.projects)
            ShareBar(fraction: group.seconds > 0 ? item.seconds / group.seconds : 0)
            Text(L10n.duration(item.seconds)).font(Brand.mono(12)).frame(width: 76, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .contextMenu {
            Menu(L("File under")) { AssignMenu { model.assign(item.activityIDs, to: $0) } }
            Button(L("Let rules decide")) { model.letRulesDecide(item.activityIDs) }
            Divider()
            let host = hostOf(item.url)
            if !host.isEmpty {
                Button(L("New rule for \(host)…")) {
                    ruleDraft = RuleDraft(projectID: item.projects.first ?? nil, field: .url, keyword: host)
                }
                Button(L("Never track \(host)")) { model.addExclusion(kind: .domain, value: host) }
            }
            if !item.title.isEmpty {
                Button(L("New rule from this title…")) {
                    ruleDraft = RuleDraft(projectID: item.projects.first ?? nil, field: .title, keyword: item.title)
                }
            }
            if !item.path.isEmpty {
                Button(L("New rule for this folder…")) {
                    ruleDraft = RuleDraft(projectID: item.projects.first ?? nil, field: .path,
                                          keyword: (item.path as NSString).deletingLastPathComponent)
                }
            }
            Divider()
            Button(L("Delete from history…"), role: .destructive) {
                pendingDelete = PendingDelete(label: item.headline, activityIDs: item.activityIDs)
            }
        }
    }

    // MARK: Data

    private func matches(_ a: Activity, _ needle: String) -> Bool {
        needle.isEmpty || a.app.folded.contains(needle) || a.title.folded.contains(needle)
            || a.url.folded.contains(needle) || a.path.folded.contains(needle)
    }

    private func load() {
        let (from, to) = range.bounds
        let needle = search.trimmingCharacters(in: .whitespaces).folded
        var byApp: [String: AppGroup] = [:]
        var items: [String: [String: ItemGroup]] = [:]
        var sum = 0.0
        let found = model.store.activities(from: from, to: to).filter { matches($0, needle) }
        breakdown = Breakdown.build(activities: found, from: from, to: to)
        // A search opens the matching apps so the hits are visible straight away.
        if !needle.isEmpty { expanded = Set(found.map(\.bundleID)) }

        for a in found {
            let seconds = min(a.end, to) - max(a.start, from)
            guard seconds > 0 else { continue }
            sum += seconds
            var group = byApp[a.bundleID] ?? AppGroup(id: a.bundleID, app: a.app)
            group.seconds += seconds
            group.projects.insert(a.projectID)
            group.activityIDs.append(a.id)
            byApp[a.bundleID] = group

            let key = a.title + "\u{1}" + a.url + "\u{1}" + a.path
            var item = items[a.bundleID]?[key]
                ?? ItemGroup(id: a.bundleID + "\u{1}" + key, title: a.title, url: a.url, path: a.path)
            item.seconds += seconds
            item.projects.insert(a.projectID)
            item.activityIDs.append(a.id)
            items[a.bundleID, default: [:]][key] = item
        }

        let limit = 150
        groups = byApp.values.map { group in
            var group = group
            let sorted = (items[group.id] ?? [:]).values.sorted { ($0.seconds, $1.id) > ($1.seconds, $0.id) }
            group.items = Array(sorted.prefix(limit))
            group.hiddenItems = max(0, sorted.count - limit)
            return group
        }
        .sorted { ($0.seconds, $1.app) > ($1.seconds, $0.app) }
        total = sum
    }

    private func export() {
        let (from, to) = range.bounds
        let needle = search.trimmingCharacters(in: .whitespaces).folded
        let rows = model.store.activities(from: from, to: to).filter { matches($0, needle) }
        Exporter.save(CSV.activities(rows, tree: model.tree), suggestedName: "tickless-activities.csv")
    }
}

/// A thin bar showing one row's share of its parent total.
struct ShareBar: View {
    let fraction: Double
    var color: Color = Brand.ink

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Brand.track)
                Capsule().fill(color)
                    .frame(width: max(fraction > 0 ? 2 : 0, geo.size.width * CGFloat(min(1, max(0, fraction)))))
            }
        }
        .frame(width: 90, height: 5)
    }
}
