import Foundation
import Observation
import TicklessCore
import TicklessMCP

/// The Ask screen's conversation. The provider sees the question and the results of the tools it
/// asks for; the tools themselves run on this Mac. A tool that would change data never runs when
/// asked: it becomes a card, and only the user's Add makes the change.
@MainActor
@Observable
final class AskSession {
    enum ProposalState: Equatable {
        case pending
        case added
        case discarded
        case failed(String)
    }

    struct Proposal: Equatable {
        let proposal: WriteProposal
        var state: ProposalState = .pending
    }

    enum Item: Equatable {
        case question(String)
        /// The tools one round used, as the app names them.
        case lookups([String])
        case answer(String)
        case proposal(Proposal)
        case failure(String)
    }

    struct Row: Identifiable, Equatable {
        let id: Int
        var item: Item
    }

    private(set) var rows: [Row] = []
    private(set) var busy = false
    /// The text in the composer. Other screens can fill it before switching here.
    var draft = ""

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var conversation: AssistantConversation?
    @ObservationIgnored private var nextID = 0
    /// What the user did with cards since the last question, told to the model with the next one.
    @ObservationIgnored private var outcomes: [String] = []

    /// The most rounds of tool calls one question may take.
    static let mostRounds = 8

    init(model: AppModel) {
        self.model = model
    }

    var isEmpty: Bool { rows.isEmpty }

    func clear() {
        guard !busy else { return }
        rows = []
        conversation = nil
        outcomes = []
    }

    private func append(_ item: Item) {
        rows.append(Row(id: nextID, item: item))
        nextID += 1
    }

    func send() {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !busy else { return }
        draft = ""
        Task { await ask(question) }
    }

    func ask(_ question: String) async {
        guard let model, !busy else { return }
        let engine = model.aiEngine
        guard model.askReady, let key = Summarizer.savedKey(engine) else {
            append(.question(question))
            append(.failure(L("Ask Tickless needs Claude, OpenAI or Gemini with a saved key. Set it up in Integrations.")))
            return
        }
        // A new provider starts a new conversation: one provider cannot read another's turns.
        if conversation?.engine != engine { conversation = AssistantConversation(engine: engine) }
        guard var conversation else { return }
        let before = conversation

        busy = true
        defer { busy = false }
        append(.question(question))
        let told = outcomes.isEmpty ? "" : "(Since the last question: " + outcomes.joined(separator: " ") + ")\n\n"
        outcomes = []
        conversation.addUser(told + question)

        let modelID = model.aiModel(for: engine)
        let tools = LocalTools(store: model.store)
        let offered = LocalTools.tools(allowWrites: model.askAllowWrites)
        let provider = engine.provider

        for _ in 0..<Self.mostRounds {
            var request = URLRequest(url: conversation.endpoint(model: modelID))
            request.httpMethod = "POST"
            for (field, value) in conversation.headers(model: modelID) { request.setValue(value, forHTTPHeaderField: field) }
            switch engine {
            case .openai: request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            case .gemini: request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            default: request.setValue(key, forHTTPHeaderField: "x-api-key")
            }
            request.httpBody = conversation.requestBody(model: modelID,
                                                        instructions: AssistantPrompt.instructions(now: Date()),
                                                        tools: offered)

            let reply: AssistantReply
            switch await Summarizer.send(request, provider: provider) {
            case .failure(let failure):
                return fail(failure.message, restoring: before)
            case .success(let (status, data)):
                switch conversation.absorb(status: status, data: data) {
                case .failure(let failure): return fail(failure.message, restoring: before)
                case .success(let value): reply = value
                }
            }

            if !reply.text.isEmpty { append(.answer(reply.text)) }
            guard !reply.calls.isEmpty else {
                self.conversation = conversation
                return
            }

            var outputs: [AssistantToolOutput] = []
            var looked: [String] = []
            for call in reply.calls {
                if LocalTools.writes(call.name) {
                    guard model.askAllowWrites else {
                        outputs.append(AssistantToolOutput(call: call, text: """
                        Changes are not allowed. The user can allow them in Tickless, under Integrations, \
                        with "Let Ask Tickless add entries and file activity".
                        """, isError: true))
                        continue
                    }
                    switch tools.propose(call) {
                    case .success(let proposal):
                        append(.proposal(Proposal(proposal: proposal)))
                        outputs.append(AssistantToolOutput(call: call, text: """
                        Nothing has changed yet. The user sees this as a card with Add and Discard and decides. \
                        Do not propose the same change again.
                        """, isError: false))
                    case .failure(let refused):
                        outputs.append(refused)
                    }
                } else {
                    looked.append(Self.describe(call))
                    outputs.append(tools.read(call, hideDetails: model.askHideDetails))
                }
            }
            if !looked.isEmpty { append(.lookups(looked)) }
            conversation.addToolOutputs(outputs)
        }
        // Too many rounds: keep what was said, and leave the conversation where a new question can follow.
        self.conversation = before
        append(.failure(L("This took more lookups than Ask Tickless allows for one question. Try asking something narrower.")))
    }

    private func fail(_ message: String, restoring before: AssistantConversation) {
        // The question is forgotten with the failure, so the next one starts from a clean turn.
        conversation = before
        append(.failure(message))
    }

    // MARK: - Cards

    func add(_ rowID: Int) {
        guard let model, let index = rows.firstIndex(where: { $0.id == rowID }),
              case .proposal(var card) = rows[index].item, card.state == .pending else { return }
        let done = LocalTools(store: model.store).commit(card.proposal)
        if done.output.isError {
            card.state = .failed(done.output.text)
        } else {
            card.state = .added
            outcomes.append("The user pressed Add, so this was done: \(card.proposal.headline).")
            model.record(done.change)
            model.dataChanged()
        }
        rows[index].item = .proposal(card)
    }

    func discard(_ rowID: Int) {
        guard let index = rows.firstIndex(where: { $0.id == rowID }),
              case .proposal(var card) = rows[index].item, card.state == .pending else { return }
        card.state = .discarded
        outcomes.append("The user discarded this, so it was not done: \(card.proposal.headline).")
        rows[index].item = .proposal(card)
    }

    // MARK: - Naming lookups

    /// A tool call in a few words: its name, then the period or search it covered.
    static func describe(_ call: AssistantToolCall) -> String {
        let arguments = call.argumentObject
        var parts = [L10n.text(LocalTools.title(call.name))]
        if let query = arguments["query"] as? String { parts.append("\u{201C}\(query)\u{201D}") }
        let from = arguments["from"] as? String, to = arguments["to"] as? String
        switch (from, to) {
        case let (from?, to?) where from != to: parts.append(L("\(from) to \(to)"))
        case let (from?, _): parts.append(from)
        case let (nil, to?): parts.append(L("until \(to)"))
        default: break
        }
        if let at = arguments["at"] as? String { parts.append(at) }
        if let grouping = arguments["group_by"] as? String { parts.append(L("by \(grouping)")) }
        if let project = arguments["project"] as? String { parts.append(project) }
        return parts.joined(separator: " · ")
    }
}
