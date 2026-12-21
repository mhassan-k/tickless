import Foundation
import Testing
@testable import TicklessCore

@Suite struct SummaryEngineTests {
    @Test func everyCloudEngineHasAProviderModelsAndItsOwnSetting() {
        #expect(SummaryEngineKind.cloud == [.claude, .openai, .gemini])
        for engine in SummaryEngineKind.cloud {
            #expect(engine.isCloud)
            #expect(!engine.provider.isEmpty)
            #expect(engine.models.count == 3)
            #expect(engine.models.contains { $0.id == engine.standardModel })
            #expect(engine.label == engine.provider + ", with your own key")
        }
        #expect(Set(SummaryEngineKind.cloud.map(\.modelSetting)).count == 3)
        // The Claude setting keeps its old name, so a choice made in 0.2 still holds.
        #expect(SummaryEngineKind.claude.modelSetting == "ai.model")
        #expect(!SummaryEngineKind.off.isCloud && !SummaryEngineKind.device.isCloud)
        #expect(SummaryEngineKind.device.models.isEmpty)
    }

    @Test func aModelThatIsNoLongerOfferedFallsBackToTheStandardOne() {
        #expect(SummaryEngineKind.openai.model("gpt-6.2-sol") == "gpt-6.2-sol")
        #expect(SummaryEngineKind.openai.model("gpt-4") == "gpt-6.3-astra")
        #expect(SummaryEngineKind.gemini.model(nil) == "gemini-helium")
        // A Claude model id is not an OpenAI one, even though both are stored as plain text.
        #expect(SummaryEngineKind.openai.model("claude-opus-5-5") == "gpt-6.3-astra")
        #expect(SummaryEngineKind.gemini.modelLabel("gemini-4-carbon") == "Gemini 4 Carbon")
        #expect(SummaryEngineKind.claude.modelLabel("gpt-6-luna") == nil)
    }
}

@Suite struct OpenAIResponsesTests {
    private func parse(_ status: Int, _ json: String) -> Result<String, SummaryFailure> {
        OpenAIResponses.parse(status: status, data: Data(json.utf8))
    }

    @Test func theRequestCarriesTheInstructionsTheTableAndAsksNotToBeStored() throws {
        let data = OpenAIResponses.requestBody(model: "gpt-6.2-sol", instructions: "Be brief.", table: "Tracked: 1h")
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(body["model"] as? String == "gpt-6.2-sol")
        #expect(body["instructions"] as? String == "Be brief.")
        #expect(body["input"] as? String == "Tracked: 1h")
        #expect(body["store"] as? Bool == false)
        #expect((body["reasoning"] as? [String: Any])?["effort"] as? String == "low")
        #expect(body["max_output_tokens"] as? Int == 16000)
        #expect(OpenAIResponses.endpoint.absoluteString == "https://api.openai.com/v1/responses")
    }

    @Test func theTextIsReadFromTheMessageEvenAfterAReasoningItem() {
        let reply = """
        {"status":"completed","output":[
          {"type":"reasoning","summary":[]},
          {"type":"message","role":"assistant","content":[{"type":"output_text","text":" I mostly wrote code. ","annotations":[]}]}]}
        """
        #expect(parse(200, reply) == .success("I mostly wrote code."))
    }

    @Test func aRefusalACutOffAndAnEmptyReplyAreFailures() {
        let refusal = #"{"status":"completed","output":[{"type":"message","content":[{"type":"refusal","refusal":"No."}]}]}"#
        #expect(parse(200, refusal) == .failure(SummaryFailure("OpenAI declined to summarize this period. Try a different period or model.")))
        let cut = #"{"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"},"output":[]}"#
        #expect(parse(200, cut) == .failure(SummaryFailure("The summary was cut off before it finished. Please try again.")))
        let filtered = #"{"status":"incomplete","incomplete_details":{"reason":"content_filter"},"output":[]}"#
        #expect(parse(200, filtered) == .failure(SummaryFailure("OpenAI declined to summarize this period. Try a different period or model.")))
        #expect(parse(200, #"{"status":"completed","output":[]}"#) == .failure(SummaryFailure("OpenAI sent back an empty summary. Please try again.")))
        #expect(parse(200, "not json") == .failure(SummaryFailure("OpenAI sent a reply that could not be read. Please try again.")))
    }

    @Test func errorsSayWhatToDoAndNeverEchoTheKeyError() {
        let wrongKey = #"{"error":{"message":"Incorrect API key provided: sk-abc.","type":"invalid_request_error","code":"invalid_api_key"}}"#
        #expect(parse(401, wrongKey) == .failure(SummaryFailure("OpenAI did not accept the API key. Check it in Integrations.")))
        let noModel = #"{"error":{"message":"The model does not exist.","code":"model_not_found"}}"#
        #expect(parse(404, noModel) == .failure(SummaryFailure("OpenAI does not know that model. Pick another one in Integrations.\nThe model does not exist.")))
        guard case .failure(let quota) = parse(429, #"{"error":{"message":"Credit balance exhausted.","code":"credit_balance_exhausted"}}"#) else {
            Issue.record("a 429 must be a failure")
            return
        }
        #expect(quota.message.hasPrefix("Too many requests, or the account is out of credit."))
        #expect(quota.message.hasSuffix("Credit balance exhausted."))
        guard case .failure(let busy) = parse(503, "") else {
            Issue.record("a 503 must be a failure")
            return
        }
        #expect(busy.message == "OpenAI is busy or unavailable right now. Please try again in a minute.")
    }
}

@Suite struct GeminiGenerateTests {
    private func parse(_ status: Int, _ json: String) -> Result<String, SummaryFailure> {
        GeminiGenerate.parse(status: status, data: Data(json.utf8))
    }

    @Test func theRequestPutsTheInstructionsAndTheTableWhereGeminiReadsThem() throws {
        let data = GeminiGenerate.requestBody(instructions: "Be brief.", table: "Tracked: 1h")
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let system = try #require(body["systemInstruction"] as? [String: Any])
        #expect((system["parts"] as? [[String: Any]])?.first?["text"] as? String == "Be brief.")
        let contents = try #require(body["contents"] as? [[String: Any]])
        #expect(contents.count == 1)
        #expect(contents[0]["role"] as? String == "user")
        #expect((contents[0]["parts"] as? [[String: Any]])?.first?["text"] as? String == "Tracked: 1h")
        let config = try #require(body["generationConfig"] as? [String: Any])
        #expect(config["maxOutputTokens"] as? Int == 16000)
        #expect((config["thinkingConfig"] as? [String: Any])?["thinkingLevel"] as? String == "low")
        #expect(GeminiGenerate.endpoint(model: "gemini-helium").absoluteString
                == "https://generativelanguage.googleapis.com/v1beta/models/gemini-helium:generateContent")
    }

    @Test func theTextIsReadWithoutTheModelsThoughts() {
        let reply = """
        {"candidates":[{"content":{"role":"model","parts":[
          {"text":"Let me think.","thought":true},{"text":"I mostly "},{"text":"wrote code."}]},"finishReason":"STOP","index":0}]}
        """
        #expect(parse(200, reply) == .success("I mostly wrote code."))
    }

    @Test func aBlockedPromptACutOffAndAnEmptyReplyAreFailures() {
        let declined = SummaryFailure("Gemini declined to summarize this period. Try a different period or model.")
        #expect(parse(200, #"{"promptFeedback":{"blockReason":"SAFETY"}}"#) == .failure(declined))
        #expect(parse(200, #"{"candidates":[{"finishReason":"SAFETY"}]}"#) == .failure(declined))
        let cut = #"{"candidates":[{"content":{"parts":[{"text":"I mostly"}]},"finishReason":"MAX_TOKENS"}]}"#
        #expect(parse(200, cut) == .failure(SummaryFailure("The summary was cut off before it finished. Please try again.")))
        #expect(parse(200, #"{"candidates":[]}"#) == .failure(SummaryFailure("Gemini sent back an empty summary. Please try again.")))
        #expect(parse(200, #"{"candidates":[{"content":{"parts":[]},"finishReason":"STOP"}]}"#)
                == .failure(SummaryFailure("Gemini sent back an empty summary. Please try again.")))
    }

    @Test func aWrongKeyIsRecognisedWhateverStatusItComesBackWith() {
        let key = SummaryFailure("Gemini did not accept the API key. Check it in Integrations.")
        let old = #"{"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT"}}"#
        #expect(parse(400, old) == .failure(key))
        #expect(parse(401, #"{"error":{"code":"authentication","message":"The API key is missing, invalid, or expired."}}"#) == .failure(key))
        // Any other 400 keeps its own words.
        guard case .failure(let other) = parse(400, #"{"error":{"code":400,"message":"Unknown name thinkingLevel."}}"#) else {
            Issue.record("a 400 must be a failure")
            return
        }
        #expect(other.message == "Gemini returned an error (400).\nUnknown name thinkingLevel.")
    }
}

@Suite struct MCPClientTests {
    private let path = "/Applications/Tickless.app/Contents/MacOS/tickless-mcp"

    @Test func everyClientGetsSomethingToPaste() {
        #expect(MCPClient.allCases.map(\.label) == ["Claude Code", "Claude Desktop", "Codex", "Gemini CLI"])
        #expect(MCPClient.claudeCode.snippet(executable: path) == "claude mcp add tickless -- " + path)
        #expect(MCPClient.codex.snippet(executable: path) == "codex mcp add tickless -- " + path)
        #expect(MCPClient.gemini.snippet(executable: path) == "gemini mcp add -s user tickless " + path)
        #expect(MCPClient.claudeDesktop.snippet(executable: path).contains("\"mcpServers\""))
        #expect(MCPClient.allCases.filter(\.isCommand).count == 3)
        for client in MCPClient.allCases { #expect(!client.hint.isEmpty) }
    }

    @Test func aPathWithASpaceIsQuotedInEveryCommand() {
        let odd = "/Users/someone/My Apps/Tickless.app/Contents/MacOS/tickless-mcp"
        for client in MCPClient.allCases where client.isCommand {
            #expect(client.snippet(executable: odd).hasSuffix("'" + odd + "'"))
        }
    }
}
