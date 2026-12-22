import AppKit
import SwiftUI
import TicklessCore

/// The AI features in one place: the provider and key that summaries and Ask Tickless share, a
/// switch for each use, and the MCP server outside assistants can start. Everything is off until
/// switched on here, and the last card says what leaves the Mac as a result.
struct IntegrationsView: View {
    @Environment(AppModel.self) private var model
    @State private var client: MCPClient = .claudeCode
    @State private var copied = false
    @State private var newKey = ""
    @State private var showingSetup = false

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(eyebrow: eyebrow, title: "Integrations") { EmptyView() }
            Hairline()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    providerCard
                    usesCard
                    assistantsCard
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
        let on = [model.summariesReady, model.askReady, model.mcpEnabled].filter { $0 }.count
        let base = on == 0 ? "All off · everything stays on this Mac" : "\(on) of 3 on"
        return model.aiEngine.isCloud ? base + " · AI provider: \(model.aiEngine.provider)" : base
    }

    // MARK: - AI provider

    private var providerCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            IntegrationHeader(title: "AI provider",
                              detail: "One key for AI summaries and Ask Tickless. Added once, used by both.",
                              on: model.providerReady && !keyRejected, state: providerState) { EmptyView() }
            HStack(alignment: .top, spacing: 8) {
                EngineTile(title: "On this Mac", detail: "Built into macOS. Summaries only.",
                           selected: model.aiEngine == .device) { choose(.device) }
                ForEach(SummaryEngineKind.cloud) { engine in
                    EngineTile(title: engine.provider,
                               detail: model.hasAIKey(for: engine) ? "Key saved" : "With your own key",
                               selected: model.aiEngine == engine) { choose(engine) }
                }
            }
            .padding(.top, 14)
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
                Text(providerFooter)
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

    private var keyRejected: Bool {
        if case .rejected = model.keyStatus(for: model.aiEngine) { return true }
        return false
    }

    private var providerState: String {
        switch model.aiEngine {
        case .off: return "Not chosen"
        case .device: return "On this Mac"
        case .claude, .openai, .gemini:
            guard model.hasAIKey(for: model.aiEngine) else { return "Needs a key" }
            return keyRejected ? "Key not accepted" : "Connected"
        }
    }

    /// The model and the key for the provider that is chosen.
    private func providerSetup(_ engine: SummaryEngineKind) -> some View {
        let status = model.keyStatus(for: engine)
        let checking = status == .checking
        return VStack(alignment: .leading, spacing: 12) {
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
                    if checking {
                        ProgressView().controlSize(.small)
                        Text("Checking…").foregroundStyle(Brand.muted)
                    } else if case .rejected = status {
                        StateLabel(on: false, text: "Saved, but not accepted")
                    } else {
                        StateLabel(on: true, text: "Saved in your keychain")
                    }
                    Button("Check again") { Task { await model.recheckAIKey(for: engine) } }
                        .buttonStyle(.brandSecondary)
                        .disabled(checking)
                    Button("Remove") { model.setAIKey("", for: engine) }
                        .buttonStyle(.brandSecondary)
                        .disabled(checking)
                } else {
                    SecureField("Key", text: $newKey, prompt: Text(keyPrompt(engine)))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 240)
                        .onSubmit(saveKey)
                        .disabled(checking)
                    Button(checking ? "Checking…" : "Save", action: saveKey)
                        .buttonStyle(.brandPrimary)
                        .disabled(checking || newKey.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            switch status {
            case .rejected(let reason):
                Label(reason, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(Brand.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            case .connected(let when):
                Text("Checked \(checkedTime(when)). \(engine.provider) accepted the key.")
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
            default:
                if !model.hasAIKey(for: engine) {
                    Text("Save checks the key with one small request to \(engine.provider), which sends none of your data. A key that is not accepted is not kept.")
                        .font(.caption)
                        .foregroundStyle(Brand.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func checkedTime(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(date) ? "today at \(time)" : date.formatted(date: .abbreviated, time: .shortened)
    }

    private func keyPrompt(_ engine: SummaryEngineKind) -> String {
        switch engine {
        case .claude: return "sk-ant-…"
        case .openai: return "sk-…"
        default: return "Paste your key"
        }
    }

    private var providerFooter: String {
        let engine = model.aiEngine
        switch engine {
        case .off:
            return ""
        case .device:
            return "Summaries are written by the model built into macOS. Nothing leaves this Mac. Ask Tickless needs Claude, OpenAI or Gemini."
        case .claude, .openai, .gemini:
            let kept = "Your key is stored in the macOS keychain and read only when a request is made. Nothing is sent until you press Write summary or ask a question."
            switch engine {
            case .claude: return kept + " If Claude declines a request, the API may answer with a fallback model."
            case .openai: return kept + " Tickless asks OpenAI not to store the responses."
            default: return kept
            }
        }
    }

    // MARK: - Uses

    private var askAvailable: Bool { model.askOn && model.aiEngine.isCloud }

    private var usesCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Use it for").font(.system(size: 15, weight: .semibold)).foregroundStyle(Brand.ink)
            divider
            SwitchRow(title: "AI summaries",
                      detail: "A short written account of a day or a week. On Reports, as Recap this day on the Timeline, and as Draft notes on time entries.",
                      isOn: Binding(get: { model.summariesOn && model.aiEngine != .off }, set: { model.setSummariesOn($0) }))
                .disabled(model.aiEngine == .off)
            divider
            SwitchRow(title: "Ask Tickless",
                      detail: model.aiEngine.isCloud
                          ? "Ask questions about your time on the Ask screen. Tickless looks the answer up on this Mac and sends \(model.aiEngine.provider) only what answers the question."
                          : "Ask questions about your time on the Ask screen. Needs Claude, OpenAI or Gemini with your own key.",
                      isOn: Binding(get: { model.askOn && model.aiEngine.isCloud }, set: { model.setAskOn($0) }))
                .disabled(!model.aiEngine.isCloud)
            VStack(spacing: 12) {
                SwitchRow(title: "Let Ask Tickless add entries and file activity",
                          detail: "Each change comes back as a card. Nothing is written until you press Add.",
                          isOn: Binding(get: { model.askAllowWrites }, set: { model.setAskAllowWrites($0) }))
                SwitchRow(title: "Hide window titles, addresses and file paths",
                          detail: "\(model.aiEngine.isCloud ? model.aiEngine.provider : "The provider") still sees apps, projects and durations.",
                          isOn: Binding(get: { model.askHideDetails }, set: { model.setAskHideDetails($0) }))
            }
            .padding(.leading, 14)
            .overlay(alignment: .leading) { Rectangle().fill(Brand.hairline).frame(width: 1) }
            .padding(.leading, 16)
            .padding(.top, 12)
            .disabled(!askAvailable)
            .opacity(askAvailable ? 1 : 0.5)
            if model.askReady {
                HStack {
                    Spacer()
                    Button("Open Ask") { model.pane = .ask }
                        .buttonStyle(.brandSecondary)
                }
                .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18)
    }

    // MARK: - Outside assistants

    private var assistantsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            IntegrationHeader(title: "Outside assistants",
                              detail: "Claude Code, Claude Desktop, Codex or the Gemini CLI, through the MCP server. Needs no key here.",
                              on: model.mcpEnabled, state: model.mcpEnabled ? "On" : "Off") {
                Toggle("Let AI assistants read my time", isOn: Binding(
                    get: { model.mcpEnabled }, set: { model.setMCPEnabled($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                Button(showingSetup ? "Hide setup" : "Show setup") { showingSetup.toggle() }
                    .buttonStyle(.brandSecondary)
            }
            if showingSetup {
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

    // MARK: - What leaves this Mac

    private var ledgerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("What leaves this Mac")
            LedgerRow(name: "AI summaries", leaves: model.summariesReady && model.aiEngine.isCloud, what: summariesLeave)
            Hairline()
            LedgerRow(name: "Ask Tickless", leaves: model.askReady, what: askLeave)
            Hairline()
            LedgerRow(name: "Outside assistants", leaves: model.mcpEnabled, what: assistantsLeave)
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
        model.summariesReady && model.aiEngine.isCloud
            ? "A table of the period to \(model.aiEngine.provider), when you press Write summary" : "Nothing"
    }

    private var askLeave: String {
        guard model.askReady else { return "Nothing" }
        return model.askHideDetails
            ? "Your question and the tool results that answer it, without titles, addresses or paths, to \(model.aiEngine.provider)"
            : "Your question and the tool results that answer it, to \(model.aiEngine.provider)"
    }

    // MARK: - Pieces

    private var divider: some View {
        Hairline().padding(.vertical, 14)
    }

    /// The key is kept only once the provider accepts it; a refused one stays in the field to fix.
    private func saveKey() {
        let engine = model.aiEngine, key = newKey
        guard !key.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Task {
            await model.saveCheckedAIKey(key, for: engine)
            if model.hasAIKey(for: engine) { newKey = "" }
        }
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

/// One of the providers. The chosen one carries an ink outline.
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
