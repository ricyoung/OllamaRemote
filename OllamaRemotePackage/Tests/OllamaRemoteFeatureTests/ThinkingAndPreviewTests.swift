import Foundation
import Testing
@testable import OllamaRemoteFeature

// MARK: - Thinking models

@Suite("Think Tag Reasoning Capture")
struct ThinkTagReasoningTests {

    @Test("Reasoning inside think tags is captured, answer is passed through")
    func capturesReasoning() {
        var filter = ThinkTagFilter()
        let answer = filter.consume("<think>Let me check.</think>\n\nParis.") + filter.finish()
        #expect(answer == "Paris.")
        #expect(filter.takeReasoning() == "Let me check.")
        #expect(filter.takeReasoning().isEmpty)
    }

    @Test("Tags split across chunks still separate reasoning and answer")
    func splitTags() {
        var filter = ThinkTagFilter()
        var answer = ""
        var reasoning = ""
        for chunk in ["<thi", "nk>step one", " step two</th", "ink>Answer"] {
            answer += filter.consume(chunk)
            reasoning += filter.takeReasoning()
        }
        answer += filter.finish()
        reasoning += filter.takeReasoning()
        #expect(answer == "Answer")
        #expect(reasoning == "step one step two")
    }

    @Test("A stream that ends mid-thought keeps the reasoning, not the answer")
    func unterminatedThink() {
        var filter = ThinkTagFilter()
        let answer = filter.consume("<think>still going") + filter.finish()
        #expect(answer.isEmpty)
        #expect(filter.takeReasoning() == "still going")
    }

    @Test("Non-streamed replies are stripped of think blocks")
    func stripComplete() {
        #expect(ThinkTagFilter.strip("<think>x</think>Hello") == "Hello")
        #expect(ThinkTagFilter.strip("No thinking here") == "No thinking here")
    }
}

@Suite("Ollama Stream Splitter")
struct OllamaStreamSplitterTests {

    private func chunk(_ json: String) throws -> OllamaStreamChunk {
        try JSONDecoder().decode(OllamaStreamChunk.self, from: Data(json.utf8))
    }

    @Test("The separate thinking field becomes reasoning, not answer text")
    func thinkingField() throws {
        var splitter = OllamaStreamSplitter()
        let result = splitter.split(try chunk(
            #"{"model":"m","message":{"role":"assistant","content":"","thinking":"Hmm."},"done":false}"#
        ))
        #expect(result.delta.isEmpty)
        #expect(result.reasoningDelta == "Hmm.")
        #expect(!result.isFinished)
    }

    @Test("Chunks without a thinking field still decode")
    func noThinkingField() throws {
        var splitter = OllamaStreamSplitter()
        let result = splitter.split(try chunk(
            #"{"model":"m","message":{"role":"assistant","content":"Hi"},"done":true}"#
        ))
        #expect(result.delta == "Hi")
        #expect(result.reasoningDelta.isEmpty)
        #expect(result.isFinished)
    }

    @Test("Inline think tags in content are moved to reasoning")
    func inlineTags() throws {
        var splitter = OllamaStreamSplitter()
        let first = splitter.split(try chunk(
            #"{"model":"m","message":{"role":"assistant","content":"<think>plan</think>Done"},"done":true}"#
        ))
        #expect(first.delta == "Done")
        #expect(first.reasoningDelta == "plan")
    }
}

@Suite("OpenAI-Compatible Reasoning Deltas")
struct OpenAIReasoningDeltaTests {

    @Test("OpenRouter reasoning and reasoning_content are both read")
    func reasoningFields() throws {
        let json = #"{"id":"1","choices":[{"delta":{"reasoning":"a","reasoning_content":"b"},"finish_reason":null}]}"#
        let decoded = try JSONDecoder().decode(OpenAIStreamChunk.self, from: Data(json.utf8))
        let delta = try #require(decoded.choices.first?.delta)
        #expect(delta.content == nil)
        #expect(delta.reasoningText == "ab")
    }
}

// MARK: - Conversation previews

@Suite("Conversation Preview Text")
struct ConversationPreviewTests {

    @Test("Inline markdown is removed")
    func inlineMarkdown() {
        #expect(ConversationRowView.plainPreview("The **Apple Newton** was a *PDA*.")
                == "The Apple Newton was a PDA.")
    }

    @Test("Headings, bullets and code fences are dropped; lines are joined")
    func blockMarkdown() {
        let text = "## Summary\n- First point\n```swift\nlet x = 1\n```\n1. Second"
        #expect(ConversationRowView.plainPreview(text) == "Summary First point let x = 1 Second")
    }

    @Test("Long previews are cut to the limit")
    func limit() {
        #expect(ConversationRowView.plainPreview(String(repeating: "a", count: 100)).count == 60)
    }
}

// MARK: - Streaming update throttle (issue #13)

@Suite("Update Throttle")
struct UpdateThrottleTests {

    @Test("Fires first, then at most once per interval")
    func throttles() {
        var throttle = UpdateThrottle(interval: .milliseconds(100))
        let start = ContinuousClock.now
        #expect(throttle.shouldFire(at: start))
        #expect(!throttle.shouldFire(at: start.advanced(by: .milliseconds(50))))
        #expect(!throttle.shouldFire(at: start.advanced(by: .milliseconds(99))))
        #expect(throttle.shouldFire(at: start.advanced(by: .milliseconds(100))))
        #expect(!throttle.shouldFire(at: start.advanced(by: .milliseconds(150))))
        #expect(throttle.shouldFire(at: start.advanced(by: .milliseconds(250))))
    }
}

@Suite("Conversation Preview Performance")
struct ConversationPreviewLengthTests {

    @Test("Very long replies still give a short preview")
    func longReply() {
        let reply = String(repeating: "**word** ", count: 50_000)
        let preview = ConversationRowView.plainPreview(reply)
        #expect(preview.count <= 60)
        #expect(preview.hasPrefix("word word"))
    }
}

// MARK: - Loaded models (issue #4)

@Suite("Ollama Loaded Models")
struct OllamaLoadedModelsTests {

    @Test("/api/ps names match either the name or model field")
    func loadedNames() throws {
        let json = #"{"models":[{"name":"qwen3:8b","model":"qwen3:8b-q4"},{"name":"mimo-v2.6:latest"}]}"#
        let decoded = try JSONDecoder().decode(OllamaRunningModelsResponse.self, from: Data(json.utf8))
        #expect(decoded.loadedNames == ["qwen3:8b", "qwen3:8b-q4", "mimo-v2.6:latest"])
    }

    @Test("An empty /api/ps means nothing is loaded")
    func nothingLoaded() throws {
        let decoded = try JSONDecoder().decode(OllamaRunningModelsResponse.self, from: Data(#"{"models":[]}"#.utf8))
        #expect(decoded.loadedNames.isEmpty)
    }

    @Test("Models decoded without isLoaded stay unknown")
    func decodesWithoutLoadedFlag() throws {
        let json = #"{"id":"m","name":"m","provider":"local","isFree":true}"#
        let model = try JSONDecoder().decode(LLMModel.self, from: Data(json.utf8))
        #expect(model.isLoaded == nil)
    }
}
