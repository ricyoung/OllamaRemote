import Foundation

public actor OpenRouterProvider: LLMProvider {
    public let configuration: AnyProviderConfiguration
    private let config: OpenRouterConfig
    private let httpClient: HTTPClient
    private let keychainService: KeychainService
    private var currentTask: Task<Void, Never>?

    public init(
        configuration: OpenRouterConfig,
        httpClient: HTTPClient = .shared,
        keychainService: KeychainService = .shared
    ) {
        self.configuration = .openRouter(configuration)
        self.config = configuration
        self.httpClient = httpClient
        self.keychainService = keychainService
    }

    private func authHeaders() async throws -> [String: String] {
        guard let apiKey = try await keychainService.retrieve(key: config.apiKeyReference) else {
            throw ProviderError.missingAPIKey
        }
        var headers = [
            "Authorization": "Bearer \(apiKey)",
            "Content-Type": "application/json"
        ]
        headers.merge(config.attributionHeaders) { _, attribution in attribution }
        return headers
    }

    public func testConnection() async throws -> Bool {
        let url = config.baseURL.appendingPathComponent("models")
        let headers = try await authHeaders()
        let _: OpenRouterModelsResponse = try await httpClient.get(url: url, headers: headers)
        return true
    }

    /// OpenRouter's public model list. Needs no API key, so the model picker can
    /// show what is free before the user signs up.
    public static func publicCatalog(httpClient: HTTPClient = .shared) async throws -> [CloudModelPick] {
        guard let url = URL(string: "https://openrouter.ai/api/v1/models") else {
            throw ProviderError.invalidConfiguration
        }
        let response: OpenRouterModelsResponse = try await httpClient.get(url: url)
        return response.data.compactMap(\.cloudPick)
    }

    public func fetchModels() async throws -> [LLMModel] {
        let url = config.baseURL.appendingPathComponent("models")
        let headers = try await authHeaders()
        let response: OpenRouterModelsResponse = try await httpClient.get(url: url, headers: headers)
        // Image, audio and video generators can't hold a chat; leave them out.
        return response.data.filter(\.isChatModel).map { model in
            LLMModel(
                id: model.id,
                name: model.name ?? model.id,
                provider: .openRouter,
                contextLength: model.context_length,
                isFree: model.isFree
            )
        }
    }

    public func chat(request: ChatRequest) async throws -> ChatResponse {
        let url = config.baseURL.appendingPathComponent("chat/completions")
        let headers = try await authHeaders()

        let body = OpenAIChatRequest(
            model: Self.routedModelId(request.model, freeOnly: config.preferFreeModels),
            messages: request.messages,
            stream: false,
            temperature: request.temperature,
            maxTokens: request.maxTokens
        )

        let response: OpenAIChatResponse = try await httpClient.post(url: url, body: body, headers: headers)
        let content = response.choices.first?.message.content ?? ""
        let usage = response.usage.map {
            StreamChunk.TokenUsage(
                promptTokens: $0.prompt_tokens,
                completionTokens: $0.completion_tokens,
                totalTokens: $0.total_tokens
            )
        }

        return ChatResponse(content: content, finishReason: .stop, usage: usage)
    }

    public func chatStream(request: ChatRequest) -> AsyncThrowingStream<StreamChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                // The shared lenient parser: it reads reasoning, strips inline
                // <think> tags, and turns an error OpenRouter sends mid-stream
                // (e.g. the upstream provider failed) into a readable error.
                // Token counts and cost come after the finish reason.
                var parser = OpenAIStreamParser(waitsForUsage: true)
                do {
                    let url = config.baseURL.appendingPathComponent("chat/completions")
                    let headers = try await authHeaders()

                    let body = OpenAIChatRequest(
                        model: Self.routedModelId(request.model, freeOnly: config.preferFreeModels),
                        messages: request.messages,
                        stream: true,
                        temperature: request.temperature,
                        maxTokens: request.maxTokens
                    )

                    for try await line in await httpClient.streamSSE(url: url, body: body, headers: headers) {
                        guard let chunk = try parser.consume(line) else { continue }
                        continuation.yield(chunk)
                        if chunk.isFinished {
                            break
                        }
                    }
                    if let final = parser.endOfStream() {
                        continuation.yield(final)
                    }
                    continuation.finish()
                } catch {
                    // The answer had already ended and only its usage was lost.
                    if parser.answerIsComplete, let final = parser.endOfStream() {
                        continuation.yield(final)
                        continuation.finish()
                        return
                    }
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

    /// The model id to send. In free-only mode a model is sent as its ":free"
    /// variant; the "openrouter/free" auto-router is already free and has none.
    static func routedModelId(_ modelId: String, freeOnly: Bool) -> String {
        guard freeOnly, !modelId.hasSuffix(":free"), modelId != "openrouter/free" else {
            return modelId
        }
        return modelId + ":free"
    }
}
