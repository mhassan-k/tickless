import AppKit
import ServiceManagement
import SwiftUI
import TicklessCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var newKind: ExclusionKind = .app
    @State private var newValue = ""
    @State private var confirmErase = false
    @State private var newKey = ""
    @State private var copied = ""

    var body: some View {
        VStack(spacing: 0) {
        PaneHeader(eyebrow: model.aiEngine == .claude || model.mcpEnabled ? "Nothing leaves this Mac unless you ask" : "Everything stays on this Mac",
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
                        AccessLabel(on: model.accessibilityGranted,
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
                            AccessLabel(on: browser.access == .reading, text: browserText(browser.access))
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
                Toggle("Let AI assistants read my time", isOn: Binding(
                    get: { model.mcpEnabled }, set: { model.setMCPEnabled($0) }))
                Toggle("Let assistants add entries and file activity", isOn: Binding(
                    get: { model.mcpAllowWrites }, set: { model.setMCPAllowWrites($0) }))
                    .disabled(!model.mcpEnabled)
                Toggle("Hide window titles, addresses and file paths from assistants", isOn: Binding(
                    get: { model.mcpHideDetails }, set: { model.setMCPHideDetails($0) }))
                    .disabled(!model.mcpEnabled)
                LabeledContent("Connect an assistant") {
                    HStack {
                        Button(copied == "code" ? "Copied" : "Copy Claude Code command") {
                            copy(MCPSettings.claudeCodeCommand(executable: model.mcpExecutablePath), as: "code")
                        }
                        .buttonStyle(.brandSecondary)
                        Button(copied == "desktop" ? "Copied" : "Copy Claude Desktop config") {
                            copy(MCPSettings.claudeDesktopConfig(executable: model.mcpExecutablePath), as: "desktop")
                        }
                        .buttonStyle(.brandSecondary)
                    }
                }
            } header: {
                Text("AI assistants")
            } footer: {
                Text("Tickless includes an MCP server, a small program an assistant such as Claude can start to answer questions like \u{201C}what did I work on this week?\u{201D}. It opens no network connection itself, and it answers nothing until the first switch is on. What an assistant reads is sent to that assistant\u{2019}s provider.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("Write summaries with", selection: Binding(
                    get: { model.aiEngine }, set: { model.setAIEngine($0) })) {
                    ForEach(SummaryEngineKind.allCases) { Text($0.label).tag($0) }
                }
                if model.aiEngine == .device, case .unavailable(let reason) = Summarizer.deviceStatus {
                    Label(reason, systemImage: "exclamationmark.triangle").font(.caption)
                }
                if model.aiEngine == .claude {
                    Picker("Model", selection: Binding(
                        get: { model.aiModel }, set: { model.setAIModel($0) })) {
                        ForEach(ClaudeModel.allCases) { Text($0.label).tag($0) }
                    }
                    LabeledContent("Claude API key") {
                        if model.hasClaudeKey {
                            HStack {
                                AccessLabel(on: true, text: "Saved in your keychain")
                                Button("Remove") { model.setClaudeKey("") }
                                    .buttonStyle(.brandSecondary)
                            }
                        } else {
                            HStack {
                                SecureField("Key", text: $newKey, prompt: Text("sk-ant-…"))
                                    .labelsHidden()
                                    .frame(width: 240)
                                    .onSubmit(saveKey)
                                Button("Save", action: saveKey)
                                    .buttonStyle(.brandSecondary)
                                    .disabled(newKey.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                        }
                    }
                }
            } header: {
                Text("AI summaries")
            } footer: {
                Text(summaryFooter)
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
                Text(model.aiEngine == .claude
                     ? "Everything stays in this one file on your Mac. The only network request Tickless makes is the summary you ask Claude for."
                     : "Everything stays in this one file on your Mac. Tickless makes no network connections.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onPaper()
        }
        .confirmationDialog("Erase all recorded activity and time entries?", isPresented: $confirmErase) {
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

    private var summaryFooter: String {
        switch model.aiEngine {
        case .off:
            return "Off. Turn this on to get a short written account of a day or a week on the Reports screen."
        case .device:
            return "Summaries are written by the model built into macOS. Nothing leaves this Mac."
        case .claude:
            return "When you press Write summary on the Reports screen, Tickless sends a short table of that period to the Claude API with your own key: minutes, project, app, and the window title or site name. You can read the exact text first. Nothing is sent at any other time. Your key is stored in the macOS keychain. If Claude declines a request, the API may answer with a fallback model."
        }
    }

    private func saveKey() {
        model.setClaudeKey(newKey)
        newKey = ""
    }

    private func copy(_ text: String, as what: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = what
        Task {
            try? await Task.sleep(for: .seconds(2))
            if copied == what { copied = "" }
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

/// A permission's state as a dot and a word: filled ink when it works, hollow when it does not.
private struct AccessLabel: View {
    let on: Bool
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(on ? Brand.ink : Color.clear)
                .overlay(Circle().strokeBorder(on ? Brand.ink : Brand.muted, lineWidth: 1.5))
                .frame(width: 8, height: 8)
            Text(text).foregroundStyle(on ? Brand.ink : Brand.muted)
        }
    }
}
