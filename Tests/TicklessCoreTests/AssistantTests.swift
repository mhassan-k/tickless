import Foundation
import Testing
@testable import TicklessCore

private let tools = [
    AssistantTool(name: "get_summary", description: "Totals.", schema: [
        "type": "object",
        "properties": ["from": ["type": "string"]],
        "required": [String](),
    ]),
    AssistantTool(name: "assign_project", description: "Files activity.", schema: [
        "type": "object",
        "properties": [
            "activity_ids": ["type": "array", "items": ["type": "integer"]],
            "project": ["type": ["string", "null"]],
        ],
        "required": ["activity_ids", "project"],
    ]),
    AssistantTool(name: "list_projects", description: "Projects.", schema: [
        "type": "object", "properties": [String: Any](), "required": [String](),
    ]),
]

private func object(_ data: Data) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func reply(_ json: String) -> Data { Data(json.utf8) }

@Suite struct ClaudeConversationTests {
    @Test func theRequestOffersTheToolsAndKeepsTheSummarySettings() throws {
        var conversation = AssistantConversation(engine: .claude)
        conversation.addUser("Where did my week go?")
        let body = try object(conversation.requestBody(model: "claude-sonnet-5-5", instructions: "Be brief.", tools: tools))
        #expect(body["model"] as? String == "claude-sonnet-5-5")
        #expect(body["system"] as? String == "Be brief.")
        #expect(body["fallbacks"] as? String == "default")
        #expect((body["output_config"] as? [String: Any])?["effort"] as? String == "low")
        #expect(body["tool_choice"] == nil)
        let offered = try #require(body["tools"] as? [[String: Any]])
        #expect(offered.map { $0["name"] as? String } == ["get_summary", "assign_project", "list_projects"])
        #expect(offered[0]["input_schema"] != nil)
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.count == 1)
        #expect(conversation.endpoint(model: "claude-sonnet-5-5") == ClaudeMessages.endpoint)
        #expect(conversation.headers(model: "claude-haiku-5-5")["anthropic-beta"] == nil)
    }

    @Test func aToolUseReplyIsKeptWholeAndItsResultsGoBackInOneMessage() throws {
        var conversation = AssistantConversation(engine: .claude)
        conversation.addUser("How long on the website?")
        let result = conversation.absorb(status: 200, data: reply("""
        {"stop_reason":"tool_use","content":[
          {"type":"thinking","thinking":"","signature":"abc"},
          {"type":"text","text":"Let me look."},
          {"type":"tool_use","id":"toolu_1","name":"get_summary","input":{"from":"2026-12-16"}},
          {"type":"tool_use","id":"toolu_2","name":"list_projects","input":{}}]}
        """))
        let answer = try result.get()
        #expect(answer.text == "Let me look.")
        #expect(answer.calls.map(\.id) == ["toolu_1", "toolu_2"])
        #expect(answer.calls[0].argumentObject["from"] as? String == "2026-12-16")

        conversation.addToolOutputs([
            AssistantToolOutput(call: answer.calls[0], text: "{\"total\":\"4h 12m\"}", isError: false),
            AssistantToolOutput(call: answer.calls[1], text: "No projects.", isError: true),
        ])
        let body = try object(conversation.requestBody(model: "claude-opus-5-5", instructions: "", tools: tools))
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.count == 3)
        // The thinking block goes back exactly as it came, signature included.
        let assistant = try #require(messages[1]["content"] as? [[String: Any]])
        #expect(assistant.first?["signature"] as? String == "abc")
        let results = try #require(messages[2]["content"] as? [[String: Any]])
        #expect(results.count == 2)
        #expect(results[0]["tool_use_id"] as? String == "toolu_1")
        #expect(results[1]["is_error"] as? Bool == true)
    }

    @Test func aRefusalOrACutOffRunsNoToolsAndIsNotKept() {
        var conversation = AssistantConversation(engine: .claude)
        conversation.addUser("Hi")
        let refused = conversation.absorb(status: 200, data: reply("""
        {"stop_reason":"refusal","content":[{"type":"tool_use","id":"t","name":"get_summary","input":{}}]}
        """))
        #expect(refused == .failure(SummaryFailure.declined("Claude")))
        let cut = conversation.absorb(status: 200, data: reply(#"{"stop_reason":"max_tokens","content":[]}"#))
        #expect(cut == .failure(SummaryFailure.cutOff))
        #expect(conversation.count == 1)
    }

    @Test func anHTTPErrorSaysWhatItMeans() {
        var conversation = AssistantConversation(engine: .claude)
        let result = conversation.absorb(status: 401, data: reply(#"{"error":{"message":"invalid x-api-key"}}"#))
        #expect(result == .failure(SummaryFailure("Claude did not accept the API key. Check it in Integrations.")))
    }
}

@Suite struct OpenAIConversationTests {
    @Test func functionToolsAreNotStrictAndNothingIsStored() throws {
        var conversation = AssistantConversation(engine: .openai)
        conversation.addUser("Hi")
        let body = try object(conversation.requestBody(model: "gpt-6.2-sol", instructions: "Be brief.", tools: tools))
        #expect(body["store"] as? Bool == false)
        #expect(body["include"] as? [String] == ["reasoning.encrypted_content"])
        #expect(body["instructions"] as? String == "Be brief.")
        let offered = try #require(body["tools"] as? [[String: Any]])
        #expect(offered.allSatisfy { $0["type"] as? String == "function" && $0["strict"] as? Bool == false })
        #expect(offered[1]["parameters"] != nil)
    }

    @Test func everyOutputItemIsKeptAndCallsAreAnsweredByCallID() throws {
        var conversation = AssistantConversation(engine: .openai)
        conversation.addUser("Hi")
        let answer = try conversation.absorb(status: 200, data: reply("""
        {"status":"completed","output":[
          {"type":"reasoning","id":"rs_1","encrypted_content":"xyz","summary":[]},
          {"type":"function_call","id":"fc_1","call_id":"call_9","name":"get_summary","arguments":"{\\"from\\":\\"today\\"}"}]}
        """)).get()
        #expect(answer.text.isEmpty)
        #expect(answer.calls == [AssistantToolCall(id: "call_9", name: "get_summary", arguments: #"{"from":"today"}"#)])
        conversation.addToolOutputs([AssistantToolOutput(call: answer.calls[0], text: "3h", isError: false)])
        let body = try object(conversation.requestBody(model: "gpt-6.2-sol", instructions: "", tools: []))
        let input = try #require(body["input"] as? [[String: Any]])
        #expect(input.count == 4)
        #expect(input[1]["encrypted_content"] as? String == "xyz")
        #expect(input[3]["type"] as? String == "function_call_output")
        #expect(input[3]["call_id"] as? String == "call_9")
    }
}

@Suite struct GeminiConversationTests {
    @Test func schemasAreRewrittenForGemini() throws {
        let rewritten = try #require(AssistantConversation.geminiSchema(tools[1].schema))
        let properties = try #require(rewritten["properties"] as? [String: Any])
        let project = try #require(properties["project"] as? [String: Any])
        #expect(project["type"] as? String == "string")
        #expect(project["nullable"] as? Bool == true)
        // A tool with no arguments is declared without parameters at all.
        #expect(AssistantConversation.geminiSchema(tools[2].schema) == nil)
        let empty = try #require(AssistantConversation.geminiSchema(tools[0].schema))
        #expect(empty["required"] == nil)
    }

    @Test func aFunctionCallIsKeptWithItsSignatureAndAnsweredByName() throws {
        var conversation = AssistantConversation(engine: .gemini)
        conversation.addUser("Hi")
        let answer = try conversation.absorb(status: 200, data: reply("""
        {"candidates":[{"finishReason":"STOP","content":{"role":"model","parts":[
          {"functionCall":{"name":"list_projects","args":{}},"thoughtSignature":"sig"}]}}]}
        """)).get()
        #expect(answer.calls.map(\.name) == ["list_projects"])
        conversation.addToolOutputs([AssistantToolOutput(call: answer.calls[0], text: "none", isError: false)])
        let body = try object(conversation.requestBody(model: "gemini-helium", instructions: "", tools: tools))
        let contents = try #require(body["contents"] as? [[String: Any]])
        #expect(contents.count == 3)
        let modelParts = try #require(contents[1]["parts"] as? [[String: Any]])
        #expect(modelParts[0]["thoughtSignature"] as? String == "sig")
        let answerParts = try #require(contents[2]["parts"] as? [[String: Any]])
        let response = try #require(answerParts[0]["functionResponse"] as? [String: Any])
        #expect(response["name"] as? String == "list_projects")
        #expect((response["response"] as? [String: Any])?["result"] as? String == "none")
        let declarations = try #require((body["tools"] as? [[String: Any]])?.first?["functionDeclarations"] as? [[String: Any]])
        #expect(declarations.count == 3)
        #expect(declarations[2]["parameters"] == nil)
    }

    @Test func aBlockedReplyIsDeclined() {
        var conversation = AssistantConversation(engine: .gemini)
        let result = conversation.absorb(status: 200, data: reply(#"{"promptFeedback":{"blockReason":"SAFETY"}}"#))
        #expect(result == .failure(SummaryFailure.declined("Gemini")))
    }
}

@Suite struct AssistantPieceTests {
    @Test func longToolOutputIsCutWithANote() {
        let long = String(repeating: "a", count: AssistantConversation.longestToolOutput + 10)
        let clipped = AssistantConversation.clip(long)
        #expect(clipped.hasPrefix(String(repeating: "a", count: 100)))
        #expect(clipped.contains("too long"))
        #expect(AssistantConversation.clip("short") == "short")
    }

    @Test func theInstructionsEndWithTheDateSoTheirStartNeverChanges() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let one = AssistantPrompt.instructions(now: Date(timeIntervalSince1970: 1_773_100_800), calendar: calendar)
        let two = AssistantPrompt.instructions(now: Date(timeIntervalSince1970: 1_773_187_200), calendar: calendar)
        #expect(one.contains("Tuesday 10 March 2026, 00:00"))
        #expect(one.split(separator: "\n").dropLast() == two.split(separator: "\n").dropLast())
    }
}

@Suite struct KeyCheckTests {
    @Test func eachProviderIsAskedForItsModelList() throws {
        let claude = try #require(KeyCheck.request(.claude, key: "sk-ant-1"))
        #expect(claude.url?.absoluteString == "https://api.anthropic.com/v1/models?limit=1")
        #expect(claude.value(forHTTPHeaderField: "x-api-key") == "sk-ant-1")
        #expect(claude.value(forHTTPHeaderField: "anthropic-version") == ClaudeMessages.apiVersion)
        #expect(claude.httpMethod == "GET")
        let openai = try #require(KeyCheck.request(.openai, key: "sk-2"))
        #expect(openai.value(forHTTPHeaderField: "Authorization") == "Bearer sk-2")
        let gemini = try #require(KeyCheck.request(.gemini, key: "g-3"))
        #expect(gemini.value(forHTTPHeaderField: "x-goog-api-key") == "g-3")
        #expect(KeyCheck.request(.device, key: "x") == nil)
    }

    @Test func aWorkingKeyHasNoFailureAndAWrongOneSaysSo() {
        #expect(KeyCheck.failure(.claude, status: 200, data: Data()) == nil)
        let wrong = KeyCheck.failure(.openai, status: 401, data: Data())
        #expect(wrong?.message.hasPrefix("OpenAI did not accept the API key.") == true)
        let gemini = KeyCheck.failure(.gemini, status: 400,
                                      data: Data(#"{"error":{"message":"API key not valid."}}"#.utf8))
        #expect(gemini?.message.hasPrefix("Gemini did not accept the API key.") == true)
        let busy = KeyCheck.failure(.claude, status: 529, data: Data())
        #expect(busy?.message.hasPrefix("Claude is busy") == true)
    }
}
