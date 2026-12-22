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
            PaneHeader(eyebrow: eyebrow, title: L("Integrations")) { EmptyView() }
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
        let base = on == 0 ? L("All off · everything stays on this Mac") : L("\(on) of 3 on")
        return model.aiEngine.isCloud ? base + " · " + L("AI provider: \(model.aiEngine.provider)") : base
    }

    // MARK: - AI provider

    private var providerCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            IntegrationHeader(title: L("AI provider"),
                              detail: L("One key for AI summaries and Ask Tickless. Added once, used by both."),
                              on: model.providerReady && !keyRejected, state: providerState) { EmptyView() }
            HStack(alignment: .top, spacing: 8) {
                EngineTile(title: L("On this Mac"), detail: L("Built into macOS. Summaries only."),
                           selected: model.aiEngine == .device) { choose(.device) }
                ForEach(SummaryEngineKind.cloud) { engine in
                    EngineTile(title: engine.provider,
                               detail: model.hasAIKey(for: engine) ? L("Key saved") : L("With your own key"),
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
        case .off: return L("Not chosen")
        case .device: return L("On this Mac")
        case .claude, .openai, .gemini:
            guard model.hasAIKey(for: model.aiEngine) else { return L("Needs a key") }
            return keyRejected ? L("Key not accepted") : L("Connected")
        }
    }

    /// The model and the key for the provider that is chosen.
    private func providerSetup(_ engine: SummaryEngineKind) -> some View {
        let status = model.keyStatus(for: engine)
        let checking = status == .checking
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("Model"))
                Spacer()
                Picker(L("Model"), selection: Binding(get: { model.aiModel(for: engine) },
                                                   set: { model.setAIModel($0, for: engine) })) {
                    ForEach(engine.models) { Text($0.label).tag($0.id) }
                }
                .labelsHidden()
                .fixedSize()
            }
            HStack {
                Text(L("\(engine.provider) API key"))
                Spacer()
                if model.hasAIKey(for: engine) {
                    if checking {
                        ProgressView().controlSize(.small)
                        Text(L("Checking…")).foregroundStyle(Brand.muted)
                    } else if case .rejected = status {
                        StateLabel(on: false, text: L("Saved, but not accepted"))
                    } else {
                        StateLabel(on: true, text: L("Saved in your keychain"))
                    }
                    Button(L("Check again")) { Task { await model.recheckAIKey(for: engine) } }
                        .buttonStyle(.brandSecondary)
                        .disabled(checking)
                    Button(L("Remove")) { model.setAIKey("", for: engine) }
                        .buttonStyle(.brandSecondary)
                        .disabled(checking)
                } else {
                    SecureField(L("Key"), text: $newKey, prompt: Text(keyPrompt(engine)))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 240)
                        .onSubmit(saveKey)
                        .disabled(checking)
                    Button(checking ? L("Checking…") : L("Save"), action: saveKey)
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
                Text(L("Checked \(checkedTime(when)). \(engine.provider) accepted the key."))
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
            default:
                if !model.hasAIKey(for: engine) {
                    Text(L("Save checks the key with one small request to \(engine.provider), which sends none of your data. A key that is not accepted is not kept."))
                        .font(.caption)
                        .foregroundStyle(Brand.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func checkedTime(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? L("today at \(L10n.time(date))") : L10n.dateAndTime(date)
    }

    private func keyPrompt(_ engine: SummaryEngineKind) -> String {
        switch engine {
        case .claude: return "sk-ant-…"
        case .openai: return "sk-…"
        default: return L("Paste your key")
        }
    }

    private var providerFooter: String {
        let engine = model.aiEngine
        switch engine {
        case .off:
            return ""
        case .device:
            return L("Summaries are written by the model built into macOS. Nothing leaves this Mac. Ask Tickless needs Claude, OpenAI or Gemini.")
        case .claude, .openai, .gemini:
            let kept = L("Your key is stored in the macOS keychain and read only when a request is made. Nothing is sent until you press Write summary or ask a question.")
            switch engine {
            case .claude: return kept + " " + L("If Claude declines a request, the API may answer with a fallback model.")
            case .openai: return kept + " " + L("Tickless asks OpenAI not to store the responses.")
            default: return kept
            }
        }
    }

    // MARK: - Uses

    private var askAvailable: Bool { model.askOn && model.aiEngine.isCloud }

    private var usesCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Use it for")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Brand.ink)
            divider
            SwitchRow(title: L("AI summaries"),
                      detail: L("A short written account of a day or a week. On Reports, as Recap this day on the Timeline, and as Draft notes on time entries."),
                      isOn: Binding(get: { model.summariesOn && model.aiEngine != .off }, set: { model.setSummariesOn($0) }))
                .disabled(model.aiEngine == .off)
            divider
            SwitchRow(title: L("Ask Tickless"),
                      detail: model.aiEngine.isCloud
                          ? L("Ask questions about your time on the Ask screen. Tickless looks the answer up on this Mac and sends \(model.aiEngine.provider) only what answers the question.")
                          : L("Ask questions about your time on the Ask screen. Needs Claude, OpenAI or Gemini with your own key."),
                      isOn: Binding(get: { model.askOn && model.aiEngine.isCloud }, set: { model.setAskOn($0) }))
                .disabled(!model.aiEngine.isCloud)
            VStack(spacing: 12) {
                SwitchRow(title: L("Let Ask Tickless add entries and file activity"),
                          detail: L("Each change comes back as a card. Nothing is written until you press Add."),
                          isOn: Binding(get: { model.askAllowWrites }, set: { model.setAskAllowWrites($0) }))
                SwitchRow(title: L("Hide window titles, addresses and file paths"),
                          detail: model.aiEngine.isCloud
                              ? L("\(model.aiEngine.provider) still sees apps, projects and durations.")
                              : L("The provider still sees apps, projects and durations."),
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
                    Button(L("Open Ask")) { model.pane = .ask }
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
            IntegrationHeader(title: L("Outside assistants"),
                              detail: L("Claude Code, Claude Desktop, Codex or the Gemini CLI, through the MCP server. Needs no key here."),
                              on: model.mcpEnabled, state: model.mcpEnabled ? L("On") : L("Off")) {
                Toggle(L("Let AI assistants read my time"), isOn: Binding(
                    get: { model.mcpEnabled }, set: { model.setMCPEnabled($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                Button(showingSetup ? L("Hide setup") : L("Show setup")) { showingSetup.toggle() }
                    .buttonStyle(.brandSecondary)
            }
            if showingSetup {
                divider
                VStack(spacing: 12) {
                    SwitchRow(title: L("Let assistants add entries and file activity"),
                              detail: L("Off means read only."),
                              isOn: Binding(get: { model.mcpAllowWrites }, set: { model.setMCPAllowWrites($0) }))
                    SwitchRow(title: L("Hide window titles, addresses and file paths"),
                              detail: L("Assistants still see apps, projects and durations."),
                              isOn: Binding(get: { model.mcpHideDetails }, set: { model.setMCPHideDetails($0) }))
                }
                .disabled(!model.mcpEnabled)
                .opacity(model.mcpEnabled ? 1 : 0.5)
                divider
                connect
                divider
                abilities
                divider
                Text(L("Tickless includes an MCP server, a small program an assistant starts on this Mac. It opens no network connection itself, and it answers nothing until the switch at the top is on. What an assistant reads is sent to that assistant’s provider."))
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
                SectionLabel(L("Connect"))
                Spacer()
                Picker(L("Assistant"), selection: $client) {
                    ForEach(L10n.inSegmentOrder(MCPClient.allCases)) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            HStack(alignment: .top, spacing: 8) {
                Text(snippet)
                    .font(Brand.code(11.5))
                    .foregroundStyle(Brand.ink)
                    .textSelection(.enabled)
                    .lineLimit(client.isCommand ? 2 : 8)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Brand.sunken, in: RoundedRectangle(cornerRadius: 6))
                    .environment(\.layoutDirection, .leftToRight)
                Button(copied ? L("Copied") : L("Copy"), action: copy)
                    .buttonStyle(.brandPrimary)
            }
            Text(L10n.text(client.hint))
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
            SectionLabel(L("What an assistant can do"))
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: 7) {
                ForEach(MCPSettings.abilities, id: \.title) { ability in
                    StateLabel(on: model.mcpEnabled && (!ability.writes || model.mcpAllowWrites), text: L10n.text(ability.title))
                }
            }
        }
    }

    // MARK: - What leaves this Mac

    private var ledgerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(L("What leaves this Mac"))
            LedgerRow(name: L("AI summaries"), leaves: model.summariesReady && model.aiEngine.isCloud, what: summariesLeave)
            Hairline()
            LedgerRow(name: L("Ask Tickless"), leaves: model.askReady, what: askLeave)
            Hairline()
            LedgerRow(name: L("Outside assistants"), leaves: model.mcpEnabled, what: assistantsLeave)
        }
        .card(padding: 18)
    }

    private var assistantsLeave: String {
        guard model.mcpEnabled else { return L("Nothing") }
        return model.mcpHideDetails
            ? L("What a connected assistant asks for, without titles, addresses or paths")
            : L("What a connected assistant asks for")
    }

    private var summariesLeave: String {
        model.summariesReady && model.aiEngine.isCloud
            ? L("A table of the period to \(model.aiEngine.provider), when you press Write summary") : L("Nothing")
    }

    private var askLeave: String {
        guard model.askReady else { return L("Nothing") }
        return model.askHideDetails
            ? L("Your question and the tool results that answer it, without titles, addresses or paths, to \(model.aiEngine.provider)")
            : L("Your question and the tool results that answer it, to \(model.aiEngine.provider)")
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
