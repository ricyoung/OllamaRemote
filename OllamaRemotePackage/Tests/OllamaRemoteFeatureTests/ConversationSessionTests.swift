import Foundation
import SwiftData
import Testing
@testable import OllamaRemoteFeature

// MARK: - Chat sessions survive view rebuilds (fold / unfold, iPad resize)

@Suite("Conversation Session Store")
@MainActor
struct ConversationSessionStoreTests {

    @Test("The same conversation always gets the same session")
    func sameSessionPerConversation() {
        let store = ConversationSessionStore()
        let id = UUID()
        #expect(store.session(for: id) === store.session(for: id))
    }

    @Test("Different conversations get separate sessions")
    func separateSessions() {
        let store = ConversationSessionStore()
        let first = store.session(for: UUID())
        let second = store.session(for: UUID())
        #expect(first !== second)
    }

    @Test("Draft and follow-ups are still there when a rebuilt view asks again")
    func stateSurvivesRebuild() {
        let store = ConversationSessionStore()
        let id = UUID()
        let before = store.session(for: id)
        before.draft = "half-typed question"
        before.followUpQuestions = ["Why?", "How?"]

        // A fold rebuilds ChatView, which looks its session up again.
        let after = store.session(for: id)
        #expect(after.draft == "half-typed question")
        #expect(after.followUpQuestions == ["Why?", "How?"])
    }

    @Test("Removing a session forgets its state")
    func removeSession() {
        let store = ConversationSessionStore()
        let id = UUID()
        store.session(for: id).draft = "draft"

        store.removeSession(for: id)

        #expect(store.existingSession(for: id) == nil)
        #expect(store.session(for: id).draft.isEmpty)
    }

    @Test("Removing all sessions forgets every conversation")
    func removeAllSessions() {
        let store = ConversationSessionStore()
        let first = UUID()
        let second = UUID()
        _ = store.session(for: first)
        _ = store.session(for: second)

        store.removeAllSessions()

        #expect(store.existingSession(for: first) == nil)
        #expect(store.existingSession(for: second) == nil)
    }

    @Test("AppState keeps one store for the app")
    func appStateStore() {
        let state = AppState()
        let id = UUID()
        #expect(state.conversationSessions.session(for: id) === state.conversationSessions.session(for: id))
    }
}

@Suite("Conversation Session Streaming", .serialized)
@MainActor
struct ConversationSessionStreamingTests {

    @Test("A reply keeps streaming into the session after the view is rebuilt")
    func replySurvivesRebuild() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ChatStreamMockURLProtocol.self]
        ChatStreamMockURLProtocol.responseBody = [
            #"{"model":"m","message":{"role":"assistant","content":"Hello"},"done":false}"#,
            #"{"model":"m","message":{"role":"assistant","content":", Duo"},"done":false}"#,
            #"{"model":"m","message":{"role":"assistant","content":""},"done":true}"#
        ].joined(separator: "\n")
        defer { ChatStreamMockURLProtocol.responseBody = nil }

        let factory = ProviderFactory(httpClient: HTTPClient(configuration: configuration), keychainService: .shared)
        let store = ConversationSessionStore(providerFactory: factory)
        let provider = AnyProviderConfiguration.local(LocalOllamaConfig(displayName: "Mock Ollama"))

        let container = try ModelContainer(
            for: Conversation.self, Message.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let conversation = Conversation(title: "Fold test", providerType: .localOllama)
        container.mainContext.insert(conversation)

        let session = store.session(for: conversation.id)
        await session.send(
            "Hi",
            in: conversation,
            using: provider,
            model: "m",
            systemPrompt: nil,
            wantsFollowUps: false
        )

        // The rebuilt view finds the same session, so it sees the stream and can stop it.
        let rebuilt = store.session(for: conversation.id)
        #expect(rebuilt === session)

        let deadline = Date().addingTimeInterval(5)
        while rebuilt.isStreaming && Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        let reply = try #require(conversation.sortedMessages.last)
        #expect(!rebuilt.isStreaming)
        #expect(reply.role == .assistant)
        #expect(reply.content == "Hello, Duo")
        #expect(!reply.isStreaming)
    }
}

extension ConversationSessionStreamingTests {
    /// Follow-up questions never appeared because send() returned before the
    /// reply had streamed, so they were generated against an empty message.
    @Test("send() returns only after the reply has finished")
    func sendWaitsForReply() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ChatStreamMockURLProtocol.self]
        ChatStreamMockURLProtocol.responseBody = [
            #"{"model":"m","message":{"role":"assistant","content":"","thinking":"Plan."},"done":false}"#,
            #"{"model":"m","message":{"role":"assistant","content":"Done"},"done":false}"#,
            #"{"model":"m","message":{"role":"assistant","content":""},"done":true}"#
        ].joined(separator: "\n")
        defer { ChatStreamMockURLProtocol.responseBody = nil }

        let factory = ProviderFactory(httpClient: HTTPClient(configuration: configuration), keychainService: .shared)
        let session = ConversationSessionStore(providerFactory: factory)
            .session(for: UUID())
        let provider = AnyProviderConfiguration.local(LocalOllamaConfig(displayName: "Mock Ollama"))

        let container = try ModelContainer(
            for: Conversation.self, Message.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let conversation = Conversation(title: "Wait test", providerType: .localOllama)
        container.mainContext.insert(conversation)

        let completed = await session.chatService.sendMessage(
            content: "Hi",
            in: conversation,
            using: provider,
            model: "m"
        ) { _ in }

        // No polling: the reply is already complete when sendMessage returns.
        let reply = try #require(conversation.sortedMessages.last)
        #expect(completed)
        #expect(!session.isStreaming)
        #expect(!reply.isStreaming)
        #expect(reply.content == "Done")
        #expect(reply.reasoning == "Plan.")
    }

    /// Details showed the provider a chat was created with, even after its
    /// messages went to another one.
    @Test("Sending records the provider and model the chat used")
    func sendRecordsProvider() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ChatStreamMockURLProtocol.self]
        ChatStreamMockURLProtocol.responseBody =
            #"{"model":"m","message":{"role":"assistant","content":"Hi"},"done":true}"#
        defer { ChatStreamMockURLProtocol.responseBody = nil }

        let factory = ProviderFactory(httpClient: HTTPClient(configuration: configuration), keychainService: .shared)
        let session = ConversationSessionStore(providerFactory: factory)
            .session(for: UUID())
        let provider = AnyProviderConfiguration.local(LocalOllamaConfig(displayName: "Mock Ollama"))

        let container = try ModelContainer(
            for: Conversation.self, Message.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let conversation = Conversation(title: "Switched", providerType: .appleIntelligence)
        container.mainContext.insert(conversation)

        await session.chatService.sendMessage(
            content: "Hi",
            in: conversation,
            using: provider,
            model: "mimo-v2.6:latest"
        ) { _ in }

        #expect(conversation.providerType == .localOllama)
        #expect(conversation.providerId == provider.id)
        #expect(conversation.selectedModel == "mimo-v2.6:latest")
    }
}

/// Serves one canned NDJSON body for every request.
private final class ChatStreamMockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var responseBody: String?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let body = Self.responseBody,
              let url = request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: 200,
                  httpVersion: nil,
                  headerFields: ["Content-Type": "application/x-ndjson"]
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
