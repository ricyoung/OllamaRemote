import Foundation
import Testing
@testable import OllamaRemoteFeature

/// Provider wiring against a mocked server. Runs on the Mac (full app module).
@Suite("OpenAI-Compatible Provider", .serialized)
struct OpenAICompatibleProviderTests {

    private func provider(body: String, status: Int = 200) -> OpenAICompatibleProvider {
        CustomServerMockURLProtocol.response = (status, body)
        CustomServerMockURLProtocol.lastRequest = nil
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CustomServerMockURLProtocol.self]
        let server = CustomServerConfig(displayName: "Mock", baseURL: URL(string: "http://10.0.0.9:1234/v1")!)
        return OpenAICompatibleProvider(configuration: server, httpClient: HTTPClient(configuration: configuration))
    }

    @Test("Lists models from GET /models")
    func fetchModelsParsesOpenAIList() async throws {
        let models = try await provider(body: #"{"data":[{"id":"qwen3:8b"},{"id":"llama"}]}"#).fetchModels()
        #expect(models.map(\.id) == ["qwen3:8b", "llama"])
        #expect(models.allSatisfy { $0.provider == .customServer })
        #expect(CustomServerMockURLProtocol.lastRequest?.url?.absoluteString == "http://10.0.0.9:1234/v1/models")
    }

    @Test("Sends no auth header when the server needs no key")
    func noKeyMeansNoAuthHeader() async throws {
        _ = try await provider(body: #"{"data":[]}"#).fetchModels()
        #expect(CustomServerMockURLProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test("Non-streamed replies drop think blocks")
    func nonStreamingChatStripsThink() async throws {
        let body = #"{"id":"1","choices":[{"message":{"role":"assistant","content":"<think>a</think>B"},"finish_reason":"stop"}]}"#
        let request = ChatRequest(model: "m", messages: [.init(role: "user", content: "hi")], stream: false)
        let response = try await provider(body: body).chat(request: request)
        #expect(response.content == "B")
    }

    @Test("Streams answer and reasoning over SSE")
    func streams() async throws {
        let body = [
            #"data: {"choices":[{"delta":{"reasoning_content":"plan"}}]}"#,
            #"data: {"choices":[{"delta":{"content":"Hello"}}]}"#,
            "data: [DONE]", ""
        ].joined(separator: "\n")
        let request = ChatRequest(model: "m", messages: [.init(role: "user", content: "hi")])
        var answer = "", reasoning = ""
        for try await chunk in await provider(body: body).chatStream(request: request) {
            answer += chunk.delta
            reasoning += chunk.reasoningDelta
        }
        #expect(answer == "Hello")
        #expect(reasoning == "plan")
        #expect(CustomServerMockURLProtocol.lastRequest?.url?.path() == "/v1/chat/completions")
    }
}

/// Serves one canned response and remembers the last request.
private final class CustomServerMockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var response: (status: Int, body: String) = (200, "")
    nonisolated(unsafe) static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.response.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.response.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
