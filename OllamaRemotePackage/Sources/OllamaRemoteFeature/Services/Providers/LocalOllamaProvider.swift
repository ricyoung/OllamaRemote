import Foundation

public actor LocalOllamaProvider: LLMProvider {
    public let configuration: AnyProviderConfiguration
    private let config: LocalOllamaConfig
    private let httpClient: HTTPClient
    private var currentTask: Task<Void, Never>?

    public init(configuration: LocalOllamaConfig, httpClient: HTTPClient = .shared) {
        self.configuration = .local(configuration)
        self.config = configuration
        self.httpClient = httpClient
    }

    public func testConnection() async throws -> Bool {
        let validated = try config.validated()
        let url = validated.baseURL.appendingPathComponent("api/tags")
        let _: OllamaModelsResponse = try await httpClient.get(url: url)
        return true
    }

    public func fetchModels() async throws -> [LLMModel] {
        let validated = try config.validated()
        let url = validated.baseURL.appendingPathComponent("api/tags")
        let response: OllamaModelsResponse = try await httpClient.get(url: url)
        let loaded = await loadedModelNames(baseURL: validated.baseURL)
        return response.models.map { model in
            LLMModel(
                id: model.name,
                name: model.name,
                provider: .localOllama,
                contextLength: nil,
                isFree: true,
                isLoaded: loaded.map { $0.contains(model.name) }
            )
        }
    }

    /// Models Ollama has in memory right now (issue #4). Nil when the server
    /// can't say (older Ollama, or the request fails); that never blocks the list.
    private func loadedModelNames(baseURL: URL) async -> Set<String>? {
        let url = baseURL.appendingPathComponent("api/ps")
        let response: OllamaRunningModelsResponse? = try? await httpClient.get(url: url)
        return response?.loadedNames
    }

    public func chat(request: ChatRequest) async throws -> ChatResponse {
        let validated = try config.validated()
        let url = validated.baseURL.appendingPathComponent("api/chat")
        let body = OllamaChatRequest(
            model: request.model,
            messages: request.messages,
            stream: false,
            temperature: request.temperature,
            maxTokens: request.maxTokens
        )
        let response: OllamaChatResponse = try await httpClient.post(url: url, body: body)
        return ChatResponse(
            content: ThinkTagFilter.strip(response.message.content),
            finishReason: .stop,
            usage: nil
        )
    }

    public func chatStream(request: ChatRequest) -> AsyncThrowingStream<StreamChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let validated = try config.validated()
                    let url = validated.baseURL.appendingPathComponent("api/chat")
                    let body = OllamaChatRequest(
                        model: request.model,
                        messages: request.messages,
                        stream: true,
                        temperature: request.temperature,
                        maxTokens: request.maxTokens
                    )

                    var splitter = OllamaStreamSplitter()
                    for try await data in await httpClient.streamNDJSON(url: url, body: body) {
                        let chunk = try splitter.consume(data)
                        continuation.yield(chunk)
                        if chunk.isFinished {
                            break
                        }
                    }
                    // The connection closed without a done message: flush held-back text.
                    if let final = splitter.endOfStream() {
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
