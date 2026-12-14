import Foundation
import Testing
@testable import OllamaRemoteFeature

// MARK: - Apple Intelligence streaming (issue #14)

@Suite("Apple Intelligence Snapshot Deltas")
struct AppleIntelligenceDeltaTests {

    @Test("First snapshot is emitted in full")
    func firstSnapshot() {
        #expect(AppleIntelligenceProvider.delta(from: "", to: "Hello") == "Hello")
    }

    @Test("Only the new suffix of a cumulative snapshot is emitted")
    func cumulativeSuffix() {
        #expect(AppleIntelligenceProvider.delta(from: "Hello", to: "Hello, world") == ", world")
    }

    @Test("Newlines pass through as real newlines, not escaped text")
    func newlinesPreserved() {
        let delta = AppleIntelligenceProvider.delta(from: "Line one", to: "Line one\nLine two")
        #expect(delta == "\nLine two")
        #expect(!delta.contains("\\n"))
    }

    @Test("Unchanged snapshot emits nothing")
    func unchangedSnapshot() {
        #expect(AppleIntelligenceProvider.delta(from: "Same", to: "Same").isEmpty)
    }

    @Test("Rewritten snapshot emits nothing instead of duplicating text")
    func rewrittenSnapshot() {
        #expect(AppleIntelligenceProvider.delta(from: "Hello", to: "Goodbye").isEmpty)
    }

    @Test("Combining character appended at the boundary is emitted")
    func combiningCharacterBoundary() {
        // "e" followed by a combining acute accent forms a single grapheme "é".
        let delta = AppleIntelligenceProvider.delta(from: "caf" + "e", to: "caf" + "e\u{0301}")
        #expect(delta == "\u{0301}")
    }
}

// MARK: - System prompt (issue #8)

@Suite("Chat System Prompt")
struct ChatSystemPromptTests {

    private let history = [
        ChatRequest.ChatMessage(role: "user", content: "Hi"),
        ChatRequest.ChatMessage(role: "assistant", content: "Hello!"),
        ChatRequest.ChatMessage(role: "user", content: "How are you?")
    ]

    @Test("No system prompt leaves history unchanged")
    func noSystemPrompt() {
        let messages = ChatService.buildMessages(history: history, systemPrompt: nil)
        #expect(messages.map(\.role) == ["user", "assistant", "user"])
    }

    @Test("Whitespace-only system prompt is ignored", arguments: ["", "   ", "\n\t"])
    func blankSystemPrompt(prompt: String) {
        let messages = ChatService.buildMessages(history: history, systemPrompt: prompt)
        #expect(messages.count == history.count)
        #expect(ChatService.normalizedSystemPrompt(prompt) == nil)
    }

    @Test("System prompt is prepended as a trimmed system message")
    func systemPromptPrepended() throws {
        let messages = ChatService.buildMessages(history: history, systemPrompt: "  Be brief.\n")
        #expect(messages.count == history.count + 1)
        let first = try #require(messages.first)
        #expect(first.role == "system")
        #expect(first.content == "Be brief.")
        #expect(messages.dropFirst().map(\.content) == history.map(\.content))
    }
}

// MARK: - Keep screen on (issue #20)

@MainActor
private final class IdleTimerRecorder {
    var values: [Bool] = []
}

@MainActor
@Suite("Screen Awake Service")
struct ScreenAwakeServiceTests {

    private func makeService() -> (ScreenAwakeService, IdleTimerRecorder) {
        let recorder = IdleTimerRecorder()
        let service = ScreenAwakeService { recorder.values.append($0) }
        return (service, recorder)
    }

    @Test("Screen stays awake during generation and sleeps after")
    func generationLifecycle() {
        let (service, recorder) = makeService()
        service.beginGeneration()
        #expect(service.shouldKeepAwake)
        service.endGeneration()
        #expect(!service.shouldKeepAwake)
        #expect(recorder.values == [true, false])
    }

    @Test("Overlapping generations keep the screen awake until all finish")
    func overlappingGenerations() {
        let (service, recorder) = makeService()
        service.beginGeneration()
        service.beginGeneration()
        service.endGeneration()
        #expect(service.shouldKeepAwake)
        service.endGeneration()
        #expect(!service.shouldKeepAwake)
        #expect(recorder.values.last == false)
    }

    @Test("Unbalanced end does not go negative")
    func unbalancedEnd() {
        let (service, _) = makeService()
        service.endGeneration()
        #expect(service.activeGenerations == 0)
        service.beginGeneration()
        #expect(service.shouldKeepAwake)
    }

    @Test("Keep-awake setting holds the screen on after generation ends")
    func keepAwakeSetting() {
        let (service, recorder) = makeService()
        service.keepAwakeWhileOpen = true
        service.beginGeneration()
        service.endGeneration()
        #expect(service.shouldKeepAwake)
        service.keepAwakeWhileOpen = false
        #expect(!service.shouldKeepAwake)
        #expect(recorder.values.last == false)
    }
}

// MARK: - Streaming timeouts (issue #11)

@Suite("HTTP Client Timeouts")
struct HTTPClientTimeoutTests {

    @Test("Streaming idle timeout allows slow local model loads")
    func streamingIdleTimeout() {
        #expect(HTTPClient.streamingIdleTimeout >= 300)
        #expect(HTTPClient.streamingIdleTimeout > HTTPClient.defaultRequestTimeout)
    }

    @Test("Total request duration is no longer capped at five minutes")
    func resourceDuration() {
        #expect(HTTPClient.maximumResourceDuration > 300)
    }
}

// MARK: - Chat header model chip

@Suite("Model Short Names")
struct ModelShortNameTests {

    @Test("Namespace before the last slash is dropped, tag is kept")
    func dropsNamespace() {
        #expect(LLMModel.shortName("richardyoung/qwen4-35b-a3b-rebel-think-uncensored:Q2_K")
                == "qwen4-35b-a3b-rebel-think-uncensored:Q2_K")
    }

    @Test("Names without a namespace are unchanged", arguments: [
        "llama3.2:3b", "Apple Intelligence", "Qwen: Qwen 4 35B"
    ])
    func unchanged(name: String) {
        #expect(LLMModel.shortName(name) == name)
    }

    @Test("Trailing slash keeps the original name")
    func trailingSlash() {
        #expect(LLMModel.shortName("org/") == "org/")
    }
}
