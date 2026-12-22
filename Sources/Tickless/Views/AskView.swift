import SwiftUI
import TicklessCore
import TicklessMCP

/// Questions about your time, answered by the provider chosen in Integrations with the user's own
/// key. Lookups run on this Mac; changes come back as cards that wait for Add.
struct AskView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var composing: Bool

    static var suggestions: [String] { [
        L("Where did my week go?"),
        L("What was I doing at 11:00?"),
        L("Draft my standup for today"),
        L("What is still unassigned this week?"),
    ] }

    var body: some View {
        let session = model.ask!
        VStack(spacing: 0) {
            PaneHeader(eyebrow: eyebrow, title: L("Ask")) {
                if !session.isEmpty {
                    Button(L("New question")) { session.clear() }
                        .buttonStyle(.brandSecondary)
                        .disabled(session.busy)
                }
            }
            Hairline()
            if model.askReady {
                conversation(session)
                composer(session)
            } else {
                setup
            }
        }
        .onAppear { composing = model.askReady }
    }

    private var eyebrow: String {
        guard model.askReady else { return L("Off") }
        let engine = model.aiEngine
        return L("\(engine.modelLabel(model.aiModel(for: engine)) ?? engine.provider) · with your key")
    }

    // MARK: - Not set up

    private var setup: some View {
        VStack(spacing: 14) {
            ContentUnavailableView {
                Label(L("Ask about your time"), systemImage: "bubble.left.and.text.bubble.right")
            } description: {
                Text(setupMessage)
            }
            Button(L("Open Integrations")) { model.pane = .integrations }
                .buttonStyle(.brandPrimary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var setupMessage: String {
        if model.aiEngine == .device {
            return L("Ask Tickless needs Claude, OpenAI or Gemini with your own key. The model on this Mac writes summaries only.")
        }
        if !model.aiEngine.isCloud || !model.hasAIKey(for: model.aiEngine) {
            return L("Add an API key for Claude, OpenAI or Gemini in Integrations, then switch on Ask Tickless.")
        }
        return L("Switch on Ask Tickless in Integrations to ask questions such as “where did my week go?”")
    }

    // MARK: - The conversation

    private func conversation(_ session: AskSession) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if session.isEmpty {
                        Text(L("Ask anything about your tracked time. Tickless looks the answer up on this Mac and sends \(model.aiEngine.provider) only what answers the question."))
                            .foregroundStyle(Brand.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(session.rows) { row in
                        rowView(row, session: session).id(row.id)
                    }
                    if session.busy {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(L("Looking it up…")).foregroundStyle(Brand.muted)
                        }
                        .id("busy")
                    }
                }
                .frame(maxWidth: 720, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: session.rows.count) { _, _ in
                withAnimation { proxy.scrollTo(session.rows.last?.id, anchor: .bottom) }
            }
            .onChange(of: session.busy) { _, busy in
                if busy { withAnimation { proxy.scrollTo("busy", anchor: .bottom) } }
            }
        }
    }

    @ViewBuilder
    private func rowView(_ row: AskSession.Row, session: AskSession) -> some View {
        switch row.item {
        case .question(let text):
            HStack {
                Spacer(minLength: 120)
                Text(text)
                    .foregroundStyle(Brand.paper)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Brand.ink, in: UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12,
                                                                      bottomTrailingRadius: 4, topTrailingRadius: 12))
            }
        case .lookups(let names):
            VStack(alignment: .leading, spacing: 5) {
                SectionLabel(names.count == 1 ? L("Looked up on this Mac") : L("Looked up on this Mac · \(L10n.count(names.count, .tools))"))
                ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                    Label(name, systemImage: "checkmark")
                        .font(.caption)
                        .foregroundStyle(Brand.muted)
                        .labelStyle(LookupLabelStyle())
                }
            }
            .padding(10)
            .frame(maxWidth: 560, alignment: .leading)
            .background(Brand.track, in: RoundedRectangle(cornerRadius: 8))
        case .answer(let text):
            Text(Self.markdown(text))
                .foregroundStyle(Brand.ink)
                .lineSpacing(3)
                .textSelection(.enabled)
                .frame(maxWidth: 620, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        case .proposal(let card):
            ProposalCard(card: card, onAdd: { session.add(row.id) }, onDiscard: { session.discard(row.id) })
        case .failure(let text):
            Label(text, systemImage: "exclamationmark.triangle")
                .foregroundStyle(Brand.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Answers may use bold and lists; anything that does not parse shows as written.
    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    // MARK: - Composer

    private func composer(_ session: AskSession) -> some View {
        @Bindable var session = session
        return VStack(alignment: .leading, spacing: 10) {
            if session.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Self.suggestions, id: \.self) { text in
                        Button(text) { session.draft = text; session.send() }
                            .buttonStyle(.brandSecondary)
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(L("Ask about your time"), text: $session.draft,
                          prompt: Text(L("Ask about your time…")), axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...5)
                    .focused($composing)
                    .onSubmit { session.send() }
                    .padding(.vertical, 5)
                Button(L("Send")) { session.send() }
                    .buttonStyle(.brandPrimary)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(session.busy || session.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(10)
            .card()
            HStack(spacing: 4) {
                Text(sentNote).font(.caption).foregroundStyle(Brand.muted)
                Button(L("Change in Integrations")) { model.pane = .integrations }
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
        .frame(maxWidth: 720, alignment: .leading)
        .padding(.horizontal, 28)
        .padding(.bottom, 20)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sentNote: String {
        let provider = model.aiEngine.provider
        return model.askHideDetails
            ? L("Sent to \(provider) with your key: your question and what the tools returned, without window titles, addresses or paths.")
            : L("Sent to \(provider) with your key: your question and what the tools returned, including window titles and addresses.")
    }
}

private struct LookupLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: 9, weight: .bold))
            configuration.title
        }
    }
}

/// A change the assistant wants to make, with the buttons that decide it.
private struct ProposalCard: View {
    @Environment(AppModel.self) private var model
    let card: AskSession.Proposal
    let onAdd: () -> Void
    let onDiscard: () -> Void

    private var proposal: WriteProposal { card.proposal }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(proposal.kind == .newEntry ? L("Proposed change · New time entry") : L("Proposed change · File activity"))
            if proposal.fields.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        if proposal.projectID != nil { ProjectDot(color: model.color(for: proposal.projectID)) }
                        Text(proposal.headline).fontWeight(.semibold).foregroundStyle(Brand.ink)
                    }
                    Text(proposal.detail).font(.callout).foregroundStyle(Brand.muted)
                }
            } else {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                    ForEach(proposal.fields, id: \.label) { field in
                        GridRow {
                            Text(L10n.text(field.label)).foregroundStyle(Brand.muted)
                            HStack(spacing: 6) {
                                if field.label == "Project", proposal.projectID != nil {
                                    ProjectDot(color: model.color(for: proposal.projectID))
                                }
                                Text(field.value)
                                    .font(field.label == "When" ? Brand.mono(12) : .body)
                                    .foregroundStyle(Brand.ink)
                            }
                        }
                    }
                }
            }
            footer
        }
        .padding(14)
        .frame(maxWidth: 560, alignment: .leading)
        .card()
        .opacity(card.state == .discarded ? 0.6 : 1)
    }

    @ViewBuilder
    private var footer: some View {
        switch card.state {
        case .pending:
            HStack(spacing: 8) {
                Button(proposal.kind == .newEntry ? L("Add entry") : L("Add"), action: onAdd)
                    .buttonStyle(.brandPrimary)
                Button(L("Discard"), action: onDiscard)
                    .buttonStyle(.brandSecondary)
            }
        case .added:
            StateLabel(on: true, text: proposal.kind == .newEntry ? L("Added to your time entries") : L("Filed"))
        case .discarded:
            StateLabel(on: false, text: L("Discarded. Nothing changed."))
        case .failed(let reason):
            Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(Brand.ink)
        }
    }
}
