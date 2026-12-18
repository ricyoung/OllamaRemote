import Foundation

/// Talks to any OpenAI-compatible server the user added (LM Studio, llama.cpp,
/// vLLM, Jan, a hosted service or an internal gateway).
public actor OpenAICompatibleProvider: LLMProvider {
    public let configuration: AnyProviderConfiguration
    private let config: CustomServerConfig
    private let httpClient: HTTPClient
    private let keychainService: KeychainService
    private var currentTask: Task<Void, Never>?

    public init(
        configuration: CustomServerConfig,
        httpClient: HTTPClient = .shared,
        keychainService: KeychainService = .shared
    ) {
        self.configuration = .custom(configuration)
        self.config = configuration
        self.httpClient = httpClient
        self.keychainService = keychainService
    }

    /// Request headers. The key goes in the server's chosen header, and only
    /// when the server needs one.
    func headers() async throws -> [String: String] {
        guard config.requiresAPIKey else { return [:] }
        guard let key = try await keychainService.retrieve(key: config.apiKeyReference), !key.isEmpty else {
            throw ProviderError.missingAPIKey
        }
        return [config.authHeaderName: config.authPrefix + key]
    }

    public func testConnection() async throws -> Bool {
        _ = try await fetchModels()
        return true
    }

    public func fetchModels() async throws -> [LLMModel] {
        let url = config.baseURL.appendingPathComponent("models")
        let requestHeaders = try await headers()
        let response: OpenAIModelsResponse = try await httpClient.get(url: url, headers: requestHeaders)
        return response.data.map { model in
            LLMModel(id: model.id, name: model.id, provider: .customServer, isFree: true)
        }
    }

    public func chat(request: ChatRequest) async throws -> ChatResponse {
        let url = config.baseURL.appendingPathComponent("chat/completions")
        let body = OpenAIChatRequest(
            model: request.model,
            messages: request.messages,
            stream: false,
            temperature: request.temperature,
            maxTokens: request.maxTokens
        )
        let requestHeaders = try await headers()
        // Decoded leniently: some servers omit `id` or `role`, or send null content.
        let data = try await httpClient.postData(url: url, body: body, headers: requestHeaders)
        let content = try OpenAIStreamParser.completionText(from: data)
        return ChatResponse(content: content, finishReason: .stop, usage: nil)
    }

    public func chatStream(request: ChatRequest) -> AsyncThrowingStream<StreamChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let url = config.baseURL.appendingPathComponent("chat/completions")
                    let body = OpenAIChatRequest(
                        model: request.model,
                        messages: request.messages,
                        stream: true,
                        temperature: request.temperature,
                        maxTokens: request.maxTokens
                    )
                    var parser = OpenAIStreamParser()
                    let requestHeaders = try await headers()
                    let lines = await httpClient.streamSSE(
                        url: url,
                        body: body,
                        headers: requestHeaders,
                        requestTimeout: HTTPClient.streamingIdleTimeout
                    )
                    for try await line in lines {
                        guard let chunk = try parser.consume(line) else { continue }
                        continuation.yield(chunk)
                        if chunk.isFinished {
                            break
                        }
                    }
                    // The connection closed without [DONE]: flush held-back text.
                    if let final = parser.endOfStream() {
                        continuation.yield(final)
                    }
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
}
