import Foundation
import Testing
@testable import OllamaRemoteFeature

@Suite("Provider factory draft providers", .serialized)
@MainActor
struct ProviderFactoryDraftTests {

    @Test("A draft provider never replaces the provider chats use")
    func draftProviderLeavesCacheAlone() async {
        let factory = ProviderFactory()
        let saved = LocalOllamaConfig(host: "saved.local", port: 11434)
        var draft = saved
        draft.host = "draft.local"

        let chatProvider = factory.provider(for: .local(saved))
        let draftProvider = factory.makeProvider(for: .local(draft))
        let chatProviderAfterDraft = factory.provider(for: .local(saved))

        #expect(await draftProvider.configuration.baseURL.host == "draft.local")
        #expect(chatProviderAfterDraft === chatProvider)
        #expect(await chatProviderAfterDraft.configuration.baseURL.host == "saved.local")
    }

    @Test("Load Models asks the host typed in the form")
    func draftProviderFetchesFromDraftHost() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TagsMockURLProtocol.self]
        TagsMockURLProtocol.requestedURLs = []
        defer { TagsMockURLProtocol.requestedURLs = [] }
        let factory = ProviderFactory(httpClient: HTTPClient(configuration: configuration))

        let saved = LocalOllamaConfig(host: "saved.local", port: 11434)
        _ = factory.provider(for: .local(saved))
        var draft = saved
        draft.host = "draft.local"
        draft.port = 22445

        let models = try await factory.makeProvider(for: .local(draft)).fetchModels()

        #expect(models.map(\.id) == ["llama3:latest", "mimo-v2.6:latest"])
        // fetchModels also asks /api/ps which models are loaded; every request must go to the draft host.
        let requested = TagsMockURLProtocol.requestedURLs.map(\.absoluteString)
        #expect(requested.contains("http://draft.local:22445/api/tags"))
        #expect(requested.allSatisfy { $0.hasPrefix("http://draft.local:22445/") })
    }

    @Test("Load Models reports a server error instead of an empty list")
    func draftProviderSurfacesServerError() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TagsMockURLProtocol.self]
        TagsMockURLProtocol.failWithStatus = 500
        defer { TagsMockURLProtocol.failWithStatus = nil }
        let factory = ProviderFactory(httpClient: HTTPClient(configuration: configuration))

        await #expect(throws: (any Error).self) {
            _ = try await factory.makeProvider(for: .local(LocalOllamaConfig(host: "draft.local"))).fetchModels()
        }
    }
}

/// Answers `/api/tags` with two models, or with an HTTP error when `failWithStatus` is set.
private final class TagsMockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var requestedURLs: [URL] = []
    nonisolated(unsafe) static var failWithStatus: Int?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.requestedURLs.append(url)
        let status = Self.failWithStatus ?? 200
        let body = status == 200
            ? #"{"models":[{"name":"llama3:latest"},{"name":"mimo-v2.6:latest"}]}"#
            : #"{"error":"boom"}"#
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
