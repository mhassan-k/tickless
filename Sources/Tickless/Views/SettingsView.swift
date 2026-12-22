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
        PaneHeader(eyebrow: model.aiEngine.isCloud || model.mcpEnabled ? "Nothing leaves this Mac unless you ask" : "Everything stays on this Mac",
                   title: "Privacy & Settings") { EmptyView() }
        Hairline()
        Form {
            Section("Tracking") {
                Toggle("Track automatically", isOn: Binding(
                    get: { !model.paused }, set: { model.setPaused(!$0) }))
                Toggle("Open at login", isOn: Binding(
                    get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) }))
                if model.loginItemNeedsApproval {
                    HStack {
                        Label("macOS is waiting for you to allow Tickless under Login Items.",
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                        Spacer()
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                            .buttonStyle(.brandSecondary)
                    }
                }
                Stepper(value: Binding(get: { model.idleMinutes }, set: { model.setIdleMinutes($0) }), in: 1...60) {
                    Text("Stop counting after \(model.idleMinutes) min without keyboard or mouse")
                }
                Toggle("Keep counting while a video or call holds the display awake", isOn: Binding(
                    get: { model.countMediaAsActive }, set: { model.setCountMediaAsActive($0) }))
                Text("When you come back from a break, the idle time is removed back to your last input. Use the Timeline to add what you did away from the Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Permissions") {
                LabeledContent("Window titles and documents") {
                    HStack {
                        StateLabel(on: model.accessibilityGranted,
                                    text: model.accessibilityGranted ? "Reading" : "Not allowed")
                        if !model.accessibilityGranted {
                            Button(model.accessibilityAsked ? "Ask again" : "Allow…") { model.allowAccessibility() }
                                .buttonStyle(.brandPrimary)
                        }
                    }
                }
                ForEach(model.browsers) { browser in
                    LabeledContent("\(browser.name) tabs") {
                        HStack {
                            StateLabel(on: browser.access == .reading, text: browserText(browser.access))
                            if browser.access != .reading {
                                Button("Ask again") { model.askBrowserAgain(browser) }
                                    .buttonStyle(.brandSecondary)
                            }
                        }
                    }
                }
                Text("Accessibility lets Tickless read window titles, the tab in front and open documents, and notice the moment you switch between them. Safari and Chrome-family browsers also hand over the page address themselves; macOS asks once per browser. Other browsers are read through Accessibility. Private and incognito windows are never recorded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                if model.exclusions.isEmpty {
                    Text("Nothing excluded.").foregroundStyle(.secondary)
                }
                ForEach(model.exclusions) { exclusion in
                    HStack {
                        Text(exclusion.kind.label).foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
                        Text(exclusion.value)
                        Spacer()
                        Button { model.deleteExclusion(exclusion.id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .help("Track this again")
                    }
                }
                HStack {
                    Picker("Kind", selection: $newKind) {
                        ForEach(ExclusionKind.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 110)
                    TextField("Value", text: $newValue, prompt: Text(placeholder))
                        .labelsHidden()
                        .onSubmit(addExclusion)
                    Button("Add", action: addExclusion)
                        .buttonStyle(.brandSecondary)
                        .disabled(newValue.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Never track")
            } footer: {
                Text("Matching apps, websites (including subdomains) and window titles or addresses containing a keyword are never written to disk. Private windows in Chrome-family browsers and Firefox are skipped automatically. Safari does not tell other apps whether a window is private, so list sensitive sites here or pause tracking.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("AI provider") {
                    StateLabel(on: model.providerReady, text: model.aiEngine == .off ? "Not chosen" : model.aiEngine.label)
                }
                LabeledContent("AI summaries") {
                    StateLabel(on: model.summariesReady, text: model.summariesReady ? "On" : "Off")
                }
                LabeledContent("Ask Tickless") {
                    StateLabel(on: model.askReady, text: model.askReady ? "On" : "Off")
                }
                LabeledContent("Outside assistants") {
                    StateLabel(on: model.mcpEnabled, text: model.mcpEnabled ? "On" : "Off")
                }
                HStack {
                    Spacer()
                    Button("Open Integrations") { model.pane = .integrations }
                        .buttonStyle(.brandSecondary)
                }
            } header: {
                Text("AI features")
            } footer: {
                Text("All are off until you switch them on. Their switches, and what each one sends off this Mac, are on the Integrations screen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack(spacing: 8) {
                    Button("Send feedback…") { model.openFeedback(.idea) }
                        .buttonStyle(.brandPrimary)
                    Button("Report a problem…") { model.openFeedback(.problem) }
                        .buttonStyle(.brandSecondary)
                    Spacer()
                }
            } header: {
                Text("Feedback")
            } footer: {
                Text("Tickless sends nothing by itself. Feedback opens as a GitHub issue in your browser, with what you wrote and, if you choose, a few counts about how the app is set up. You read all of it before it goes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Your data") {
                LabeledContent("Stored at") {
                    Text(AppModel.databaseURL.path)
                        .font(.caption)
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                HStack {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([AppModel.databaseURL])
                    }
                    .buttonStyle(.brandSecondary)
                    Spacer()
                    Button("Erase recorded activity…", role: .destructive) { confirmErase = true }
                        .buttonStyle(.brandSecondary)
                }
                Text(model.aiEngine.isCloud
                     ? "Everything stays in this one file on your Mac. The only network requests Tickless makes are the summaries and questions you send \(model.aiEngine.provider)."
                     : "Everything stays in this one file on your Mac. Tickless makes no network connections.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onPaper()
        }
        .confirmationDialog("Erase all recorded activity, time entries and focus rounds?", isPresented: $confirmErase) {
            Button("Erase everything recorded", role: .destructive) { model.eraseRecordedData() }
        } message: {
            Text("Projects, rules and settings are kept. This cannot be undone.")
        }
    }

    private var placeholder: String {
        switch newKind {
        case .app: return "App name, e.g. 1Password"
        case .domain: return "Website, e.g. mybank.com"
        case .keyword: return "Word in a title or address"
        }
    }

    private func addExclusion() {
        model.addExclusion(kind: newKind, value: newValue)
        newValue = ""
    }
}

private func browserText(_ access: BrowserAccess) -> String {
    switch access {
    case .reading: return "Reading addresses"
    case .denied: return "Not allowed"
    case .unavailable: return "Titles only"
    }
}
