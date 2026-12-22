import AppKit
import SwiftUI
import TicklessCore

enum Pane: String, CaseIterable, Identifiable {
    case day, focus, activities, reports, billing, ask, projects, integrations, settings
    var id: String { rawValue }

    var label: String {
        switch self {
        case .day: return "Timeline"
        case .focus: return "Focus"
        case .activities: return "Activities"
        case .reports: return "Reports"
        case .billing: return "Time Entries"
        case .ask: return "Ask"
        case .projects: return "Projects & Rules"
        case .integrations: return "Integrations"
        case .settings: return "Privacy & Settings"
        }
    }

    var symbol: String {
        switch self {
        case .day: return "calendar.day.timeline.left"
        case .focus: return "timer"
        case .activities: return "list.bullet.rectangle"
        case .reports: return "chart.bar"
        case .billing: return "clock.badge.checkmark"
        case .ask: return "bubble.left.and.text.bubble.right"
        case .projects: return "folder"
        case .integrations: return "point.3.connected.trianglepath.dotted"
        case .settings: return "hand.raised"
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let pane = model.pane
        HStack(spacing: 0) {
            Sidebar()
            Rectangle().fill(Brand.hairline).frame(width: 1)
            VStack(spacing: 0) {
                if !model.accessibilityGranted && !DebugSnapshots.active {
                    AccessibilityBanner()
                }
                switch pane {
                case .day: DayView()
                case .focus: FocusView()
                case .activities: ActivitiesView()
                case .reports: ReportsView()
                case .billing: BillingView()
                case .ask: AskView()
                case .projects: ProjectsView()
                case .integrations: IntegrationsView()
                case .settings: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Brand.paper)
        }
        .ignoresSafeArea(.container, edges: .top)
        .navigationTitle(L10n.text(pane.label))
        .onChange(of: model.pane, initial: true) { _, pane in model.noteScreenOpened(pane) }
        .sheet(item: Binding(get: { model.feedbackKind }, set: { model.feedbackKind = $0 })) { kind in
            FeedbackSheet(report: model.feedbackReport(kind))
        }
        .alert(L("Something went wrong"), isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

/// The wordmark, the nine screens, and what the tracker is doing right now.
private struct Sidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Wordmark()
                .padding(.horizontal, 10)
                .padding(.top, 46)
                .padding(.bottom, 22)
            VStack(spacing: 2) {
                ForEach([Pane.day, .focus, .activities, .reports, .billing, .ask]) { item($0) }
            }
            SectionLabel(L("Set up"))
                .padding(.horizontal, 10)
                .padding(.top, 22)
                .padding(.bottom, 8)
            VStack(spacing: 2) {
                ForEach([Pane.projects, .integrations, .settings]) { item($0) }
            }
            Spacer(minLength: 16)
            VStack(alignment: .leading, spacing: 8) {
                TrackerStatusView()
                Hairline()
                HStack {
                    Text(L("Today")).foregroundStyle(Brand.muted)
                    Spacer()
                    Text(MenuBarView.short(model.todaySeconds)).font(Brand.mono(12, .medium))
                }
                .font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 12)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .frame(width: 216)
        .frame(maxHeight: .infinity)
        .background(Brand.sunken)
    }

    private func item(_ pane: Pane) -> some View {
        let selected = model.pane == pane
        return Button { model.pane = pane } label: {
            Text(L10n.text(pane.label))
                .font(.system(size: 13, weight: selected ? .medium : .regular))
                .foregroundStyle(selected ? Brand.paper : Brand.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(selected ? Brand.ink : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Shown until the user lets Tickless read window titles. It goes away on its own
/// the moment access is allowed: there is nothing to press afterwards.
struct AccessibilityBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.accessibilityAsked
                     ? L("Turn on Tickless in the Accessibility list that just opened.")
                     : L("Tickless is recording which app is in front, but not window titles, tabs or documents."))
                    .fontWeight(.medium)
                Text(model.accessibilityAsked
                     ? L("This notice disappears by itself as soon as the switch is on. If Tickless is missing from the list, press Ask again.")
                     : L("Allow Accessibility once to capture those too. Everything stays on this Mac."))
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
            }
            Spacer(minLength: 12)
            if model.accessibilityAsked {
                Button(L("Ask again")) { model.allowAccessibility() }
                    .buttonStyle(.brandSecondary)
            } else {
                Button(L("Allow…")) { model.allowAccessibility() }
                    .buttonStyle(.brandPrimary)
            }
        }
        .card(padding: 14)
        .padding(.horizontal, 28)
        .padding(.top, 30)
    }
}
