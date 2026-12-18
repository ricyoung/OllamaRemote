import Foundation
import Testing
@testable import OllamaRemoteFeature

@Suite("Server Presets")
struct ServerPresetTests {

    @Test("Every preset uses https")
    func allPresetsUseHTTPS() {
        #expect(!ServerPreset.all.isEmpty)
        #expect(ServerPreset.all.allSatisfy { $0.baseURL.scheme == "https" })
    }

    @Test("Groq keys start with gsk_")
    func groqPrefix() throws {
        let groq = try #require(ServerPreset.all.first { $0.id == "groq" })
        #expect(groq.keyLooksValid("gsk_abc"))
        #expect(!groq.keyLooksValid("sk-abc"))
    }

    @Test("A preset with no known prefix accepts any key")
    func noPrefixAcceptsAnything() throws {
        let together = try #require(ServerPreset.all.first { $0.id == "together" })
        #expect(together.keyLooksValid("anything"))
    }

    @Test("A draft from a preset is filled in and expects a key")
    func draftFromPreset() throws {
        let groq = try #require(ServerPreset.all.first { $0.id == "groq" })
        let draft = ServerDraft.from(preset: groq)
        #expect(draft.name == "Groq")
        #expect(draft.urlText == "https://api.groq.com/openai/v1")
        #expect(draft.presetID == "groq")
        #expect(draft.requiresAPIKey)
    }
}

@Suite("Server Draft")
struct ServerDraftTests {

    @Test("A typed address becomes a config named after its host")
    func manualDraft() throws {
        var draft = ServerDraft()
        draft.urlText = "10.10.0.51:1234"
        let config = try draft.makeConfig()
        #expect(config.displayName == "10.10.0.51")
        #expect(config.baseURL.absoluteString == "http://10.10.0.51:1234/v1")
        #expect(!config.requiresAPIKey)
        #expect(config.authPrefix == "Bearer ")
    }

    @Test("Typing a key means the server requires one; a custom header drops Bearer")
    func keyAndHeader() throws {
        var draft = ServerDraft()
        draft.name = "Internal"
        draft.urlText = "https://ai.example.com"
        draft.apiKey = "  secret  "
        draft.authHeaderName = "X-API-Key"
        draft.useBearerPrefix = false
        let config = try draft.makeConfig()
        #expect(config.displayName == "Internal")
        #expect(config.requiresAPIKey)
        #expect(config.authHeaderName == "X-API-Key")
        #expect(config.authPrefix == "")
    }

    @Test("Editing keeps the server's id")
    func editKeepsID() throws {
        let original = CustomServerConfig(displayName: "A", baseURL: URL(string: "http://10.0.0.2:8000/v1")!)
        var draft = ServerDraft.from(server: original)
        draft.name = "B"
        let edited = try draft.makeConfig(id: original.id)
        #expect(edited.id == original.id)
        #expect(edited.displayName == "B")
    }

    @Test("A bad address surfaces the URL error")
    func badAddress() {
        var draft = ServerDraft()
        draft.urlText = "http://ai.example.com"
        #expect(throws: ServerURLError.insecureHostname("ai.example.com")) {
            try draft.makeConfig()
        }
    }
}

@Suite("Server Connection Test Results")
struct ServerTestClassificationTests {

    private let ok = Data(#"{"data":[{"id":"a"}]}"#.utf8)

    @Test("A model list is a success with its count")
    func success() {
        #expect(ServerConnectionTester.classify(status: 200, body: ok, error: nil) == .ok(modelCount: 1))
    }

    @Test("401 and 403 mean the key was rejected", arguments: [401, 403])
    func unauthorized(status: Int) {
        #expect(ServerConnectionTester.classify(status: status, body: Data(), error: nil) == .unauthorized)
    }

    @Test("404 means there is no /models endpoint")
    func noModels() {
        #expect(ServerConnectionTester.classify(status: 404, body: Data(), error: nil) == .noModelsEndpoint)
    }

    @Test("An HTML page is not an OpenAI-compatible server")
    func html() {
        let page = Data("<html>Welcome</html>".utf8)
        #expect(ServerConnectionTester.classify(status: 200, body: page, error: nil) == .notOpenAICompatible)
    }

    @Test("No connection is unreachable")
    func unreachable() {
        let result = ServerConnectionTester.classify(status: nil, body: nil, error: URLError(.cannotConnectToHost))
        guard case .unreachable = result else {
            Issue.record("Expected unreachable, got \(result)")
            return
        }
    }

    @Test("Every result has a message for the form", arguments: [
        ServerTestResult.ok(modelCount: 2), .unauthorized, .noModelsEndpoint,
        .unreachable("x"), .notOpenAICompatible
    ])
    func messages(result: ServerTestResult) {
        #expect(!result.message.isEmpty)
    }
}
