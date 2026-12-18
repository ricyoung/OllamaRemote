import Foundation
import Testing
@testable import OllamaRemoteFeature

@Suite("OpenAI-Compatible Stream Parser")
struct OpenAIStreamParserTests {

    private func run(_ lines: [String]) throws -> (answer: String, reasoning: String, finished: Bool) {
        var parser = OpenAIStreamParser()
        var answer = "", reasoning = "", finished = false
        for line in lines {
            guard let chunk = try parser.consume(line) else { continue }
            answer += chunk.delta
            reasoning += chunk.reasoningDelta
            if chunk.isFinished { finished = true; break }
        }
        return (answer, reasoning, finished)
    }

    @Test("Content, reasoning fields and inline think tags are separated")
    func streamsContentAndReasoning() throws {
        let result = try run([
            #"data: {"id":"1","choices":[{"delta":{"reasoning_content":"plan"},"finish_reason":null}]}"#,
            #"data: {"id":"1","choices":[{"delta":{"content":"<think>x</think>Hi"},"finish_reason":null}]}"#,
            "data: [DONE]"
        ])
        #expect(result.answer == "Hi")
        #expect(result.reasoning == "planx")
        #expect(result.finished)
    }

    @Test("Comments, blank lines and event lines are ignored")
    func ignoresNonDataLines() throws {
        let result = try run([
            ": keep-alive", "", "event: message",
            #"data: {"choices":[{"delta":{"content":"ok"},"finish_reason":"stop"}]}"#
        ])
        #expect(result.answer == "ok")
        #expect(result.finished)
    }

    @Test("Chunks without an id (some servers omit it) still parse")
    func noID() throws {
        let result = try run([#"data:{"choices":[{"delta":{"content":"a"}}]}"#, "data: [DONE]"])
        #expect(result.answer == "a")
    }

    @Test("A stream that ends inside a think block yields no stray answer text")
    func endsInsideThink() throws {
        let result = try run([#"data: {"choices":[{"delta":{"content":"<think>still"}}]}"#, "data: [DONE]"])
        #expect(result.answer.isEmpty)
        #expect(result.reasoning == "still")
    }

    @Test("An error object in the stream throws its message")
    func streamError() {
        var parser = OpenAIStreamParser()
        #expect(throws: OpenAIStreamParser.StreamError.server("model not loaded")) {
            _ = try parser.consume(#"data: {"error":{"message":"model not loaded"}}"#)
        }
    }
}

@Suite("Think Tag Filter (shared)")
struct SharedThinkTagFilterTests {
    @Test("Strips a complete think block")
    func strip() {
        #expect(ThinkTagFilter.strip("<think>a</think>B") == "B")
    }
}
