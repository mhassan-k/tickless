import AppKit
import ServiceManagement
import SwiftUI
import TicklessCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var newKind: ExclusionKind = .app
    @State private var newValue = ""
    @State private var confirmErase = false

    var body: some View {
        VStack(spacing: 0) {
        PaneHeader(eyebrow: model.aiEngine.isCloud || model.mcpEnabled ? L("Nothing leaves this Mac unless you ask") : L("Everything stays on this Mac"),
                   title: L("Privacy & Settings")) { EmptyView() }
        Hairline()
        Form {
            Section(L("Appearance and language")) {
                Picker(L("Appearance"), selection: Binding(
                    get: { model.appearance }, set: { model.setAppearance($0) })) {
                    ForEach(L10n.inSegmentOrder(AppearanceChoice.allCases)) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker(L("Language"), selection: Binding(
                    get: { model.languageChoice }, set: { model.setLanguage($0) })) {
                    ForEach(LanguageChoice.allCases) { Text($0.label).tag($0) }
                }
                if model.menusNeedReopening {
                    Text(L("The menus, window buttons and save window change the next time you open Tickless."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section(L("Tracking")) {
                Toggle(L("Track automatically"), isOn: Binding(
                    get: { !model.paused }, set: { model.setPaused(!$0) }))
                Toggle(L("Open at login"), isOn: Binding(
                    get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) }))
                if model.loginItemNeedsApproval {
                    HStack {
                        Label(L("macOS is waiting for you to allow Tickless under Login Items."),
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                        Spacer()
                        Button(L("Open Login Items…")) { SMAppService.openSystemSettingsLoginItems() }
                            .buttonStyle(.brandSecondary)
                    }
                }
                Stepper(value: Binding(get: { model.idleMinutes }, set: { model.setIdleMinutes($0) }), in: 1...60) {
                    Text(L("Stop counting after \(L10n.count(model.idleMinutes, .minutes)) without keyboard or mouse"))
                }
                Toggle(L("Keep counting while a video or call holds the display awake"), isOn: Binding(
                    get: { model.countMediaAsActive }, set: { model.setCountMediaAsActive($0) }))
                Text(L("When you come back from a break, the idle time is removed back to your last input. Use the Timeline to add what you did away from the Mac."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(L("Quick bar")) {
                Picker(L("Shortcut"), selection: Binding(
                    get: { model.quickShortcut }, set: { model.setQuickShortcut($0) })) {
                    ForEach(QuickShortcut.allCases) { Text($0.label).tag($0) }
                }
                if model.quickShortcutRefused {
                    Label(L("Another app is using this shortcut. Pick a different one."), systemImage: "exclamationmark.triangle")
                        .font(.caption)
                }
                Text(L("Opens one line over any app to add or change time, such as “Acme call 2-3pm”. It is read on this Mac and sent nowhere."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(L("Permissions")) {
                LabeledContent(L("Window titles and documents")) {
                    HStack {
                        StateLabel(on: model.accessibilityGranted,
                                    text: model.accessibilityGranted ? L("Reading") : L("Not allowed"))
                        if !model.accessibilityGranted {
                            Button(model.accessibilityAsked ? L("Ask again") : L("Allow…")) { model.allowAccessibility() }
                                .buttonStyle(.brandPrimary)
                        }
                    }
                }
                ForEach(model.browsers) { browser in
                    LabeledContent(L("\(browser.name) tabs")) {
                        HStack {
                            StateLabel(on: browser.access == .reading, text: browserText(browser.access))
                            if browser.access != .reading {
                                Button(L("Ask again")) { model.askBrowserAgain(browser) }
                                    .buttonStyle(.brandSecondary)
                            }
                        }
                    }
                }
                Text(L("Accessibility lets Tickless read window titles, the tab in front and open documents, and notice the moment you switch between them. Safari and Chrome-family browsers also hand over the page address themselves; macOS asks once per browser. Other browsers are read through Accessibility. Private and incognito windows are never recorded."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                if model.exclusions.isEmpty {
                    Text(L("Nothing excluded.")).foregroundStyle(.secondary)
                }
                ForEach(model.exclusions) { exclusion in
                    HStack {
                        Text(L10n.text(exclusion.kind.label)).foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
                        Text(exclusion.value)
                        Spacer()
                        Button { model.deleteExclusion(exclusion.id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .help(L("Track this again"))
                    }
                }
                HStack {
                    Picker(L("Kind"), selection: $newKind) {
                        ForEach(ExclusionKind.allCases) { Text(L10n.text($0.label)).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 110)
                    TextField(L("Value"), text: $newValue, prompt: Text(placeholder))
                        .labelsHidden()
                        .onSubmit(addExclusion)
                    Button(L("Add"), action: addExclusion)
                        .buttonStyle(.brandSecondary)
                        .disabled(newValue.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text(L("Never track"))
            } footer: {
                Text(L("Matching apps, websites (including subdomains) and window titles or addresses containing a keyword are never written to disk. Private windows in Chrome-family browsers and Firefox are skipped automatically. Safari does not tell other apps whether a window is private, so list sensitive sites here or pause tracking."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent(L("AI provider")) {
                    StateLabel(on: model.providerReady, text: model.aiEngine == .off ? L("Not chosen") : model.aiEngine.shownLabel)
                }
                LabeledContent(L("AI summaries")) {
                    StateLabel(on: model.summariesReady, text: model.summariesReady ? L("On") : L("Off"))
                }
                LabeledContent(L("Ask Tickless")) {
                    StateLabel(on: model.askReady, text: model.askReady ? L("On") : L("Off"))
                }
                LabeledContent(L("Outside assistants")) {
                    StateLabel(on: model.mcpEnabled, text: model.mcpEnabled ? L("On") : L("Off"))
                }
                HStack {
                    Spacer()
                    Button(L("Open Integrations")) { model.pane = .integrations }
                        .buttonStyle(.brandSecondary)
                }
            } header: {
                Text(L("AI features"))
            } footer: {
                Text(L("All are off until you switch them on. Their switches, and what each one sends off this Mac, are on the Integrations screen."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack(spacing: 8) {
                    Button(L("Send feedback…")) { model.openFeedback(.idea) }
                        .buttonStyle(.brandPrimary)
                    Button(L("Report a problem…")) { model.openFeedback(.problem) }
                        .buttonStyle(.brandSecondary)
                    Spacer()
                }
            } header: {
                Text(L("Feedback"))
            } footer: {
                Text(L("Tickless sends nothing by itself. Feedback opens as a GitHub issue in your browser, with what you wrote and, if you choose, a few counts about how the app is set up. You read all of it before it goes."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(L("Your data")) {
                LabeledContent(L("Stored at")) {
                    Text(AppModel.databaseURL.path)
                        .font(.caption)
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                HStack {
                    Button(L("Show in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([AppModel.databaseURL])
                    }
                    .buttonStyle(.brandSecondary)
                    Spacer()
                    Button(L("Erase recorded activity…"), role: .destructive) { confirmErase = true }
                        .buttonStyle(.brandSecondary)
                }
                Text(model.aiEngine.isCloud
                     ? L("Everything stays in this one file on your Mac. The only network requests Tickless makes are the summaries and questions you send \(model.aiEngine.provider).")
                     : L("Everything stays in this one file on your Mac. Tickless makes no network connections."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onPaper()
        }
        .confirmationDialog(L("Erase all recorded activity, time entries and focus rounds?"), isPresented: $confirmErase) {
            Button(L("Erase everything recorded"), role: .destructive) { model.eraseRecordedData() }
        } message: {
            Text(L("Projects, rules and settings are kept. This cannot be undone."))
        }
    }

    private var placeholder: String {
        switch newKind {
        case .app: return L("App name, e.g. 1Password")
        case .domain: return L("Website, e.g. mybank.com")
        case .keyword: return L("Word in a title or address")
        }
    }

    private func addExclusion() {
        model.addExclusion(kind: newKind, value: newValue)
        newValue = ""
    }
}

private func browserText(_ access: BrowserAccess) -> String {
    switch access {
    case .reading: return L("Reading addresses")
    case .denied: return L("Not allowed")
    case .unavailable: return L("Titles only")
    }
}
