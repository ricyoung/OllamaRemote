import Foundation
import MLX
import MLXLLM
import MLXLMCommon

public actor OnDeviceProvider: LLMProvider {
    public let configuration: AnyProviderConfiguration

    private var loadedModelContainer: ModelContainer?
    private var loadedModelId: String?
    private var currentTask: Task<Void, Never>?

    /// Reply length when the request does not set one. Large enough for a full
    /// answer; the user can always stop generation.
    static let defaultMaxTokens = 2048
    /// Upper bound on the KV cache, in tokens. Beyond this the oldest context
    /// rotates out instead of growing memory until iOS terminates the app.
    static let maxKVTokens = 8192
    /// Freed MLX buffers kept for reuse. Small, so memory goes back to iOS.
    static let bufferCacheLimitBytes = 64 * 1024 * 1024

    public init(configuration: AnyProviderConfiguration = .onDevice(OnDeviceConfig())) {
        self.configuration = configuration
        Memory.cacheLimit = Self.bufferCacheLimitBytes
    }

    public func testConnection() async throws -> Bool {
        let hasModels = await MainActor.run {
            !LocalModelManager.shared.downloadedModels.isEmpty
        }
        return hasModels
    }

    public func cancelCurrentRequest() {
        currentTask?.cancel()
        currentTask = nil
    }

    public func fetchModels() async throws -> [LLMModel] {
        let downloadedIds = await MainActor.run {
            LocalModelManager.shared.downloadedModels
        }

        return LocalModel.availableModels
            .filter { downloadedIds.contains($0.id) }
            .map { model in
                LLMModel(
                    id: model.id,
                    name: model.displayName,
                    provider: .onDevice,
                    contextLength: min(model.contextLength, Self.maxKVTokens),
                    isFree: true
                )
            }
    }

    public func chat(request: ChatRequest) async throws -> ChatResponse {
        var fullContent = ""
        var usage: StreamChunk.TokenUsage?

        for try await chunk in chatStream(request: request) {
            fullContent += chunk.delta
            if chunk.isFinished {
                usage = chunk.usage
            }
        }

        return ChatResponse(
            content: fullContent,
            finishReason: .stop,
            usage: usage
        )
    }

    public func chatStream(request: ChatRequest) -> AsyncThrowingStream<StreamChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard let localModel = LocalModel.availableModels.first(where: { $0.id == request.model }) else {
                        throw OnDeviceError.modelNotFound(request.model)
                    }

                    guard localModel.format == .mlx else {
                        throw OnDeviceError.formatNotSupported("Only MLX format is supported")
                    }

                    guard let huggingFaceId = localModel.huggingFaceId else {
                        throw OnDeviceError.modelNotFound("Missing HuggingFace ID for \(localModel.displayName)")
                    }

                    try await self.runMLXInference(
                        model: localModel,
                        huggingFaceId: huggingFaceId,
                        request: request,
                        continuation: continuation
                    )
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

    private func runMLXInference(
        model: LocalModel,
        huggingFaceId: String,
        request: ChatRequest,
        continuation: AsyncThrowingStream<StreamChunk, Error>.Continuation
    ) async throws {
        let modelContainer = try await container(for: model, huggingFaceId: huggingFaceId)
        let transcript = try Self.transcript(from: request.messages)

        let generateParams = GenerateParameters(
            maxTokens: request.maxTokens ?? Self.defaultMaxTokens,
            maxKVSize: Self.maxKVTokens,
            temperature: Float(request.temperature ?? 0.7),
            topP: 0.9
        )

        let session = ChatSession(
            modelContainer,
            instructions: request.systemPrompt,
            history: transcript.history.map(Self.chatMessage),
            generateParameters: generateParams,
            // Qwen 3 / 3.5 chat templates (and the Bonsai models built on them) think
            // out loud by default. On a phone that spends most of the reply budget on
            // hidden reasoning, so ask for a direct answer.
            additionalContext: ["enable_thinking": false]
        )

        var tokenCount = 0
        var thinkFilter = ThinkTagFilter()

        for try await text in session.streamResponse(to: transcript.prompt) {
            try Task.checkCancellation()

            tokenCount += 1
            let visible = thinkFilter.consume(text)
            guard !visible.isEmpty else { continue }
            continuation.yield(StreamChunk(delta: visible, isFinished: false, usage: nil))
        }

        let remainder = thinkFilter.finish()
        if !remainder.isEmpty {
            continuation.yield(StreamChunk(delta: remainder, isFinished: false, usage: nil))
        }

        // Send final chunk with usage info
        let finalChunk = StreamChunk(
            delta: "",
            isFinished: true,
            usage: StreamChunk.TokenUsage(
                promptTokens: 0, // We don't track prompt tokens in this API
                completionTokens: tokenCount,
                totalTokens: tokenCount
            )
        )
        continuation.yield(finalChunk)
        continuation.finish()
    }

    /// Returns the loaded model, loading (and first unloading any other model) as needed.
    private func container(for model: LocalModel, huggingFaceId: String) async throws -> ModelContainer {
        if loadedModelId == model.id, let loadedModelContainer {
            return loadedModelContainer
        }

        // Release the previous model before loading the next one; two models at once
        // is the most common way to run out of memory on a phone.
        loadedModelContainer = nil
        loadedModelId = nil
        Memory.clearCache()

        try Self.checkMemory(for: model)

        let container = try await MLXHub.loadContainer(huggingFaceId: huggingFaceId)
        loadedModelContainer = container
        loadedModelId = model.id
        return container
    }

    /// Fails early, with a message the user can act on, when the model's weights
    /// clearly cannot fit in the memory iOS still allows this app to use.
    private static func checkMemory(for model: LocalModel) throws {
        guard model.fitsThisDevice else {
            throw OnDeviceError.insufficientMemory(
                model: model.displayName,
                detail: "It needs a device with at least \(model.minimumDeviceMemoryGB) GB of RAM."
            )
        }
        #if os(iOS)
        let available = UInt64(os_proc_available_memory())
        // Weights plus ~15% for activations and the first stretch of KV cache.
        let needed = UInt64(Double(model.downloadBytes) * 1.15)
        if available > 0, needed > available {
            let formatter = ByteCountFormatter()
            formatter.countStyle = .memory
            throw OnDeviceError.insufficientMemory(
                model: model.displayName,
                detail: "It needs about \(formatter.string(fromByteCount: Int64(needed))) but only "
                    + "\(formatter.string(fromByteCount: Int64(available))) is free. "
                    + "Close other apps or pick a smaller model."
            )
        }
        #endif
    }

    /// Splits chat messages into prior turns and the prompt to answer.
    ///
    /// System messages are dropped: the system prompt travels separately as
    /// `ChatRequest.systemPrompt` and becomes the session's instructions.
    static func transcript(
        from messages: [ChatRequest.ChatMessage]
    ) throws -> (history: [ChatRequest.ChatMessage], prompt: String) {
        var turns = messages.filter { $0.role == "user" || $0.role == "assistant" }
        guard let last = turns.last, last.role == "user" else {
            throw OnDeviceError.inferenceError("The conversation has no message to answer.")
        }
        turns.removeLast()
        return (turns, last.content)
    }

    private static func chatMessage(_ message: ChatRequest.ChatMessage) -> Chat.Message {
        message.role == "assistant" ? .assistant(message.content) : .user(message.content)
    }
}

/// Removes `<think>…</think>` reasoning from streamed text, including tags that
/// arrive split across chunks.
struct ThinkTagFilter {
    private static let openTag = "<think>"
    private static let closeTag = "</think>"

    private var buffer = ""
    private var insideThink = false
    /// Text removed from inside `<think>` blocks since the last `takeReasoning()`.
    private var capturedReasoning = ""
    /// Set after `</think>`: drop the blank lines models put before the answer,
    /// which may arrive in later chunks.
    private var trimLeadingNewlines = false

    /// Feeds one streamed chunk and returns the text that is safe to show now.
    mutating func consume(_ chunk: String) -> String {
        buffer += chunk
        var output = ""

        while true {
            let tag = insideThink ? Self.closeTag : Self.openTag
            if let range = buffer.range(of: tag) {
                if insideThink {
                    capturedReasoning += buffer[..<range.lowerBound]
                } else {
                    output += emit(buffer[..<range.lowerBound])
                }
                buffer.removeSubrange(..<range.upperBound)
                insideThink.toggle()
                if !insideThink {
                    trimLeadingNewlines = true
                }
                continue
            }

            // Hold back a possible partial tag at the end of the buffer.
            let keep = Self.partialTagSuffixLength(buffer, tag: tag)
            let cut = buffer.index(buffer.endIndex, offsetBy: -keep)
            if insideThink {
                capturedReasoning += buffer[..<cut]
            } else {
                output += emit(buffer[..<cut])
            }
            buffer = String(buffer[cut...])
            return output
        }
    }

    /// Returns whatever is still held back once the stream has ended.
    mutating func finish() -> String {
        defer { buffer = "" }
        if insideThink {
            capturedReasoning += buffer
            return ""
        }
        return emit(Substring(buffer))
    }

    /// Returns the reasoning removed since the last call, and clears it.
    mutating func takeReasoning() -> String {
        defer { capturedReasoning = "" }
        return capturedReasoning
    }

    /// Removes `<think>` blocks from a complete (non-streamed) reply.
    static func strip(_ text: String) -> String {
        var filter = ThinkTagFilter()
        return filter.consume(text) + filter.finish()
    }

    private mutating func emit(_ text: Substring) -> String {
        guard trimLeadingNewlines else { return String(text) }
        let trimmed = text.drop(while: \.isNewline)
        if !trimmed.isEmpty {
            trimLeadingNewlines = false
        }
        return String(trimmed)
    }

    private static func partialTagSuffixLength(_ text: String, tag: String) -> Int {
        let maxLength = min(text.count, tag.count - 1)
        guard maxLength > 0 else { return 0 }
        for length in stride(from: maxLength, through: 1, by: -1)
        where tag.hasPrefix(text.suffix(length)) {
            return length
        }
        return 0
    }
}

public enum OnDeviceError: LocalizedError {
    case modelNotFound(String)
    case modelNotDownloaded(String)
    case modelLoadFailed
    case formatNotSupported(String)
    case inferenceError(String)
    case insufficientMemory(model: String, detail: String)

    public var errorDescription: String? {
        switch self {
        case .modelNotFound(let name):
            return "Model not found: \(name)"
        case .modelNotDownloaded(let name):
            return "Model not downloaded: \(name). Please download it first."
        case .modelLoadFailed:
            return "Failed to load the model"
        case .formatNotSupported(let reason):
            return "Format not supported: \(reason)"
        case .inferenceError(let reason):
            return "Inference error: \(reason)"
        case .insufficientMemory(let model, let detail):
            return "Not enough memory to run \(model). \(detail)"
        }
    }
}
