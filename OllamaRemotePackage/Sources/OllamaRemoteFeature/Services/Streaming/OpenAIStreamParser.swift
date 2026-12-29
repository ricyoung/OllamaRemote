import Foundation

/// Turns the server-sent event lines of an OpenAI-compatible chat stream into
/// `StreamChunk`s. Lenient on purpose: servers such as llama.cpp, LM Studio and
/// vLLM differ in which optional fields they send.
struct OpenAIStreamParser {
    enum StreamError: LocalizedError, Equatable {
        case server(String)

        var errorDescription: String? {
            switch self {
            case .server(let message): "The server reported an error: \(message)"
            }
        }
    }

    private var thinkFilter = ThinkTagFilter()
    private var finished = false
    private let waitsForUsage: Bool
    /// True once the server has sent a finish reason, so the answer is complete
    /// even if the usage message after it never arrives.
    private(set) var answerIsComplete = false

    /// - Parameter waitsForUsage: OpenRouter sends token counts and cost in a
    ///   message after the finish reason. Pass true to keep reading for it. Leave
    ///   it false for servers that may hold the connection open and send nothing.
    init(waitsForUsage: Bool = false) {
        self.waitsForUsage = waitsForUsage
    }

    /// Feeds one line. Returns a chunk when the line carries text or ends the
    /// stream, and nil for comments, blank lines and other events.
    mutating func consume(_ line: String) throws -> StreamChunk? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)

        if payload == "[DONE]" {
            return finish()
        }

        let event = try JSONDecoder().decode(Event.self, from: Data(payload.utf8))
        if let message = event.error?.message {
            throw StreamError.server(message)
        }

        let choice = event.choices?.first
        let content = choice?.delta?.content ?? ""
        let answer = thinkFilter.consume(content)
        let reasoning = (choice?.delta?.reasoning ?? "")
            + (choice?.delta?.reasoning_content ?? "")
            + thinkFilter.takeReasoning()

        if choice?.finish_reason != nil {
            answerIsComplete = true
        }
        let usage = event.usage?.tokenUsage
        let isLastEvent = waitsForUsage ? usage != nil : choice?.finish_reason != nil
        if isLastEvent {
            let final = finish()
            return StreamChunk(
                delta: answer + final.delta,
                reasoningDelta: reasoning + final.reasoningDelta,
                isFinished: true,
                usage: usage
            )
        }
        guard !answer.isEmpty || !reasoning.isEmpty else { return nil }
        return StreamChunk(delta: answer, reasoningDelta: reasoning, isFinished: false)
    }

    /// Call when the connection closes. Returns the final chunk if the server
    /// never sent `[DONE]` or a finish reason, so held-back text isn't lost.
    mutating func endOfStream() -> StreamChunk? {
        finished ? nil : finish()
    }

    /// The answer text of a non-streamed completion. Lenient like the stream:
    /// `id`, `role` and `content` may be missing or null.
    static func completionText(from data: Data) throws -> String {
        let completion = try JSONDecoder().decode(Completion.self, from: data)
        if let message = completion.error?.message {
            throw StreamError.server(message)
        }
        return ThinkTagFilter.strip(completion.choices?.first?.message?.content ?? "")
    }

    private struct Completion: Decodable {
        let choices: [Choice]?
        let error: Event.ErrorBody?

        struct Choice: Decodable {
            let message: Message?
        }

        struct Message: Decodable {
            let content: String?
        }
    }

    /// Flushes held-back text when the stream ends.
    private mutating func finish() -> StreamChunk {
        finished = true
        let answer = thinkFilter.finish()
        return StreamChunk(delta: answer, reasoningDelta: thinkFilter.takeReasoning(), isFinished: true)
    }

    private struct Event: Decodable {
        let choices: [Choice]?
        let error: ErrorBody?
        let usage: Usage?

        struct Usage: Decodable {
            let prompt_tokens: Int?
            let completion_tokens: Int?
            let total_tokens: Int?
            let cost: Double?

            var tokenUsage: StreamChunk.TokenUsage {
                let prompt = prompt_tokens ?? 0
                let completion = completion_tokens ?? 0
                return StreamChunk.TokenUsage(
                    promptTokens: prompt,
                    completionTokens: completion,
                    totalTokens: total_tokens ?? prompt + completion,
                    cost: cost
                )
            }
        }

        struct Choice: Decodable {
            let delta: Delta?
            let finish_reason: String?
        }

        struct Delta: Decodable {
            let content: String?
            let reasoning: String?
            let reasoning_content: String?
        }

        struct ErrorBody: Decodable {
            let message: String?
        }
    }
}
