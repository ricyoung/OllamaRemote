import Foundation
import FoundationModels

public actor AppleIntelligenceProvider: LLMProvider {
    public let configuration: AnyProviderConfiguration
    private var session: LanguageModelSession?
    private var currentTask: Task<Void, Never>?

    public init(configuration: AppleIntelligenceConfig = AppleIntelligenceConfig()) {
        self.configuration = .appleIntelligence(configuration)
    }

    /// Check if Apple Intelligence is available on this device
    public static var isAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    /// Get the reason why Apple Intelligence is unavailable
    public static var unavailabilityReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(let reason):
            switch reason {
            case .appleIntelligenceNotEnabled:
                return "Apple Intelligence is not enabled. Enable it in Settings > Apple Intelligence & Siri."
            case .deviceNotEligible:
                return "This device does not support Apple Intelligence."
            case .modelNotReady:
                return "The Apple Intelligence model is still being prepared. Please try again later."
            @unknown default:
                return "Apple Intelligence is unavailable."
            }
        }
    }

    public func testConnection() async throws -> Bool {
        return Self.isAvailable
    }

    public func fetchModels() async throws -> [LLMModel] {
        guard Self.isAvailable else { return [] }

        return [
            LLMModel(
                id: "apple-intelligence",
                name: "Apple Intelligence",
                provider: .appleIntelligence,
                contextLength: 4096,
                isFree: true
            )
        ]
    }

    public func chat(request: ChatRequest) async throws -> ChatResponse {
        var fullContent = ""

        for try await chunk in chatStream(request: request) {
            fullContent += chunk.delta
        }

        return ChatResponse(
            content: fullContent,
            finishReason: .stop,
            usage: nil
        )
    }

    public func chatStream(request: ChatRequest) -> AsyncThrowingStream<StreamChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard Self.isAvailable else {
                        throw AppleIntelligenceError.notAvailable(Self.unavailabilityReason ?? "Unknown reason")
                    }

                    // Create session with system instructions if provided
                    let session: LanguageModelSession
                    if let systemPrompt = request.systemPrompt, !systemPrompt.isEmpty {
                        session = LanguageModelSession {
                            systemPrompt
                        }
                    } else {
                        session = LanguageModelSession()
                    }

                    // Build the prompt from the messages that fit the model's context
                    let prompt = await Self.fittedPrompt(
                        from: request.messages,
                        instructions: request.systemPrompt ?? ""
                    )

                    // Stream the response
                    let stream = session.streamResponse(to: prompt)

                    // Each snapshot carries the full text generated so far, so
                    // forward only the newly generated suffix as the delta.
                    // (Using String(describing:) on the snapshot produced a debug
                    // description with escaped "\n" sequences — issue #14.)
                    var emitted = ""
                    for try await snapshot in stream {
                        try Task.checkCancellation()

                        let delta = Self.delta(from: emitted, to: snapshot.content)
                        emitted = snapshot.content
                        if !delta.isEmpty {
                            continuation.yield(StreamChunk(delta: delta, isFinished: false, usage: nil))
                        }
                    }

                    // Send final chunk
                    continuation.yield(StreamChunk(delta: "", isFinished: true, usage: nil))
                    continuation.finish()

                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            currentTask = task

            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    public func cancelCurrentRequest() {
        currentTask?.cancel()
        currentTask = nil
    }

    // MARK: - Private Methods

    /// Returns the text in `current` that was not yet present in `previous`.
    /// Snapshots are cumulative; if the model ever rewrites earlier text the
    /// change cannot be expressed as an append, so nothing new is emitted.
    static func delta(from previous: String, to current: String) -> String {
        // Compare by Unicode scalars so a combining character that merges with
        // the previous grapheme at the boundary is still treated as an append.
        let previousScalars = previous.unicodeScalars
        let currentScalars = current.unicodeScalars
        guard currentScalars.starts(with: previousScalars) else { return "" }
        return String(String.UnicodeScalarView(currentScalars.dropFirst(previousScalars.count)))
    }

    /// The conversation as a prompt that leaves a quarter of the model's context
    /// window for the reply, since prompt and reply share the window.
    private static func fittedPrompt(
        from messages: [ChatRequest.ChatMessage],
        instructions: String
    ) async -> String {
        let contextSize = SystemLanguageModel.default.contextSize
        let limit = contextSize - contextSize / 4 - (await tokenCount(instructions))
        return await prompt(from: messages, limit: limit, tokenCount: tokenCount)
    }

    /// Builds the prompt, leaving out the oldest messages when the whole chat is
    /// over `limit` tokens. What is left starts with a user message, and the
    /// newest message is always included.
    static func prompt(
        from messages: [ChatRequest.ChatMessage],
        limit: Int,
        tokenCount: (String) async -> Int
    ) async -> String {
        let whole = buildPrompt(from: messages)
        let starts = messages.indices.filter { messages[$0].role == "user" }
        guard var low = starts.indices.first, var high = starts.indices.last,
              await tokenCount(whole) > limit else {
            return whole
        }
        // Binary search for the earliest start that fits: counting tokens for
        // every possible start would be slow in a long chat.
        while low < high {
            let middle = (low + high) / 2
            let candidate = buildPrompt(from: Array(messages[starts[middle]...]))
            if await tokenCount(candidate) <= limit {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return buildPrompt(from: Array(messages[starts[low]...]))
    }

    /// The model's own token count, or an estimate where iOS can't provide one.
    private static func tokenCount(_ text: String) async -> Int {
        guard !text.isEmpty else { return 0 }
        if #available(iOS 26.4, *),
           let count = try? await SystemLanguageModel.default.tokenCount(for: text) {
            return count
        }
        return estimatedTokenCount(text)
    }

    /// A deliberately high estimate, from Apple's guidance of 3 to 4 characters
    /// per token for English and about one for Chinese, Japanese and Korean.
    static func estimatedTokenCount(_ text: String) -> Int {
        let ascii = text.unicodeScalars.count(where: \.isASCII)
        return (ascii + 2) / 3 + (text.unicodeScalars.count - ascii)
    }

    private static func buildPrompt(from messages: [ChatRequest.ChatMessage]) -> String {
        // Combine user and assistant messages into a conversation
        var prompt = ""

        for message in messages {
            if message.role == "user" {
                if !prompt.isEmpty {
                    prompt += "\n\n"
                }
                prompt += message.content
            } else if message.role == "assistant" {
                prompt += "\n\nAssistant: \(message.content)"
            }
        }

        return prompt
    }
}

// MARK: - Errors

public enum AppleIntelligenceError: LocalizedError {
    case notAvailable(String)
    case sessionFailed
    case generationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .notAvailable(let reason):
            return "Apple Intelligence is not available: \(reason)"
        case .sessionFailed:
            return "Failed to create Apple Intelligence session"
        case .generationFailed(let message):
            return "Generation failed: \(message)"
        }
    }
}
