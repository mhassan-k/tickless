import AppKit
import SwiftUI
import TicklessCore

/// The AI features in one place: the MCP server an assistant can start, and written summaries.
/// Both are off until switched on here, and the last card says what leaves the Mac as a result.
struct IntegrationsView: View {
    @Environment(AppModel.self) private var model
    @State private var client: MCPClient = .claudeCode
    @State private var copied = false
    @State private var newKey = ""

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(eyebrow: eyebrow, title: "Integrations") { EmptyView() }
            Hairline()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    assistantsCard
                    summariesCard
                    ledgerCard
                }
                .frame(maxWidth: 780, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var eyebrow: String {
        let on = (model.mcpEnabled ? 1 : 0) + (model.summariesReady ? 1 : 0)
        return on == 0 ? "Both off · everything stays on this Mac" : "\(on) of 2 on"
    }

    // MARK: - AI assistants

    private var assistantsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            IntegrationHeader(title: "AI assistants",
                              detail: "Let an assistant such as Claude, Codex or Gemini answer questions about your time.",
                              on: model.mcpEnabled, state: model.mcpEnabled ? "On" : "Off") {
                Toggle("Let AI assistants read my time", isOn: Binding(
                    get: { model.mcpEnabled }, set: { model.setMCPEnabled($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            divider
            VStack(spacing: 12) {
                SwitchRow(title: "Let assistants add entries and file activity",
                          detail: "Off means read only.",
                          isOn: Binding(get: { model.mcpAllowWrites }, set: { model.setMCPAllowWrites($0) }))
                SwitchRow(title: "Hide window titles, addresses and file paths",
                          detail: "Assistants still see apps, projects and durations.",
                          isOn: Binding(get: { model.mcpHideDetails }, set: { model.setMCPHideDetails($0) }))
            }
            .disabled(!model.mcpEnabled)
            .opacity(model.mcpEnabled ? 1 : 0.5)
            divider
            connect
            divider
            abilities
            divider
            Text("Tickless includes an MCP server, a small program an assistant starts on this Mac. It opens no network connection itself, and it answers nothing until the switch at the top is on. What an assistant reads is sent to that assistant\u{2019}s provider.")
                .font(.caption)
                .foregroundStyle(Brand.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 18)
    }

    private var connect: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel("Connect")
                Spacer()
                Picker("Assistant", selection: $client) {
                    ForEach(MCPClient.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            HStack(alignment: .top, spacing: 8) {
                Text(snippet)
                    .font(Brand.mono(11.5))
                    .foregroundStyle(Brand.ink)
                    .textSelection(.enabled)
                    .lineLimit(client.isCommand ? 2 : 8)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Brand.sunken, in: RoundedRectangle(cornerRadius: 6))
                Button(copied ? "Copied" : "Copy", action: copy)
                    .buttonStyle(.brandPrimary)
            }
            Text(client.hint)
                .font(.caption)
                .foregroundStyle(Brand.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: client) { _, _ in copied = false }
    }

    private var snippet: String {
        client.snippet(executable: model.mcpExecutablePath)
    }

    private var abilities: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("What an assistant can do")
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: 7) {
                ForEach(MCPSettings.abilities, id: \.title) { ability in
                    StateLabel(on: model.mcpEnabled && (!ability.writes || model.mcpAllowWrites), text: ability.title)
                }
            }
        }
    }

    // MARK: - AI summaries

    private var summariesCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            IntegrationHeader(title: "AI summaries",
                              detail: "A short written account of a day or a week, on the Reports screen.",
                              on: model.summariesReady, state: engineState) {
                if model.aiEngine != .off {
                    Button("Open Reports") { model.pane = .reports }
                        .buttonStyle(.brandSecondary)
                }
            }
            HStack(alignment: .top, spacing: 8) {
                EngineTile(title: "Off", detail: "No summaries are written.",
                           selected: model.aiEngine == .off) { choose(.off) }
                EngineTile(title: "On this Mac", detail: "The model built into macOS. Nothing leaves this Mac.",
                           selected: model.aiEngine == .device) { choose(.device) }
            }
            .padding(.top, 14)
            SectionLabel("With your own API key")
                .padding(.top, 16)
                .padding(.bottom, 8)
            HStack(alignment: .top, spacing: 8) {
                ForEach(SummaryEngineKind.cloud) { engine in
                    EngineTile(title: engine.provider,
                               detail: model.hasAIKey(for: engine) ? "Key saved. Sent only when you press Write summary."
                                                                   : "Sent only when you press Write summary.",
                               selected: model.aiEngine == engine) { choose(engine) }
                }
            }
            if model.aiEngine == .device, case .unavailable(let reason) = Summarizer.deviceStatus {
                Label(reason, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Brand.ink)
                    .padding(.top, 12)
            }
            if model.aiEngine.isCloud {
                divider
                providerSetup(model.aiEngine)
            }
            if model.aiEngine != .off {
                divider
                Text(summaryFooter)
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card(padding: 18)
    }

    /// A key typed for one provider must not be saved under another.
    private func choose(_ engine: SummaryEngineKind) {
        newKey = ""
        model.setAIEngine(engine)
    }

    private var engineState: String {
        switch model.aiEngine {
        case .off: return "Off"
        case .device: return "On this Mac"
        case .claude, .openai, .gemini:
            return model.hasAIKey(for: model.aiEngine) ? model.aiEngine.provider : "Needs a key"
        }
    }

    /// The model and the key for the provider that is chosen.
    private func providerSetup(_ engine: SummaryEngineKind) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text("Model")
                Spacer()
                Picker("Model", selection: Binding(get: { model.aiModel(for: engine) },
                                                   set: { model.setAIModel($0, for: engine) })) {
                    ForEach(engine.models) { Text($0.label).tag($0.id) }
                }
                .labelsHidden()
                .fixedSize()
            }
            HStack {
                Text("\(engine.provider) API key")
                Spacer()
                if model.hasAIKey(for: engine) {
                    StateLabel(on: true, text: "Saved in your keychain")
                    Button("Remove") { model.setAIKey("", for: engine) }
                        .buttonStyle(.brandSecondary)
                } else {
                    SecureField("Key", text: $newKey, prompt: Text(keyPrompt(engine)))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 240)
                        .onSubmit(saveKey)
                    Button("Save", action: saveKey)
                        .buttonStyle(.brandPrimary)
                        .disabled(newKey.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func keyPrompt(_ engine: SummaryEngineKind) -> String {
        switch engine {
        case .claude: return "sk-ant-…"
        case .openai: return "sk-…"
        default: return "Paste your key"
        }
    }

    private var summaryFooter: String {
        let engine = model.aiEngine
        switch engine {
        case .off:
            return ""
        case .device:
            return "Summaries are written by the model built into macOS. Nothing leaves this Mac."
        case .claude, .openai, .gemini:
            let sent = "When you press Write summary on the Reports screen, Tickless sends a short table of that period to the \(engine.provider) API with your own key: minutes, project, app, and the window title or site name. You can read the exact text first. Nothing is sent at any other time. Your key is stored in the macOS keychain."
            switch engine {
            case .claude: return sent + " If Claude declines a request, the API may answer with a fallback model."
            case .openai: return sent + " Tickless asks OpenAI not to store the response."
            default: return sent
            }
        }
    }

    // MARK: - What leaves this Mac

    private var ledgerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("What leaves this Mac")
            LedgerRow(name: "AI assistants", leaves: model.mcpEnabled, what: assistantsLeave)
            Hairline()
            LedgerRow(name: "AI summaries", leaves: model.aiEngine.isCloud, what: summariesLeave)
        }
        .card(padding: 18)
    }

    private var assistantsLeave: String {
        guard model.mcpEnabled else { return "Nothing" }
        return model.mcpHideDetails
            ? "What a connected assistant asks for, without titles, addresses or paths"
            : "What a connected assistant asks for"
    }

    private var summariesLeave: String {
        model.aiEngine.isCloud
            ? "A table of the period to \(model.aiEngine.provider), when you press Write summary" : "Nothing"
    }

    // MARK: - Pieces

    private var divider: some View {
        Hairline().padding(.vertical, 14)
    }

    private func saveKey() {
        model.setAIKey(newKey, for: model.aiEngine)
        newKey = ""
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(snippet, forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}

/// The top of an integration's card: what it is, whether it is on, and its main control.
private struct IntegrationHeader<Trailing: View>: View {
    let title: String
    let detail: String
    let on: Bool
    let state: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Brand.ink)
                Text(detail).font(.callout).foregroundStyle(Brand.muted)
            }
            Spacer(minLength: 12)
            StateLabel(on: on, text: state)
            trailing
        }
    }
}

/// One permission: what it allows, a line on what off means, and its switch.
private struct SwitchRow: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Brand.ink)
                Text(detail).font(.caption).foregroundStyle(Brand.muted)
            }
            Spacer(minLength: 12)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

/// One of the three ways to write summaries. The chosen one carries an ink outline.
private struct EngineTile: View {
    let title: String
    let detail: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(selected ? Brand.ink : Color.clear)
                        .overlay(Circle().strokeBorder(selected ? Brand.ink : Brand.muted, lineWidth: 1.5))
                        .frame(width: 8, height: 8)
                    Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Brand.ink)
                }
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
            .padding(12)
            .background(Brand.paper, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(selected ? Brand.ink : Brand.hairline, lineWidth: selected ? 1.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// One line of the ledger: a feature, and what it sends off this Mac right now.
private struct LedgerRow: View {
    let name: String
    let leaves: Bool
    let what: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name).foregroundStyle(Brand.ink)
            Spacer(minLength: 12)
            StateLabel(on: leaves, text: what)
        }
    }
}
