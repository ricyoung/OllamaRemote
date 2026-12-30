import Foundation
import SwiftData
import Testing
@testable import OllamaRemoteFeature

// MARK: - A reply that fails partway

@Suite("Chat Reply Failures", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct ChatReplyFailureTests {

    private struct Outcome {
        let completed: Bool
        let reply: Message
        let service: ChatService
        /// Messages stop working once their container is released.
        let container: ModelContainer
    }

    private func reply(to lines: [String]) async throws -> Outcome {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FailingStreamMockURLProtocol.self]
        FailingStreamMockURLProtocol.responseBody = lines.joined(separator: "\n")
        defer { FailingStreamMockURLProtocol.responseBody = nil }

        let service = ChatService(
            providerFactory: ProviderFactory(
                httpClient: HTTPClient(configuration: configuration),
                keychainService: .shared
            )
        )
        let container = try ModelContainer(
            for: Conversation.self, Message.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let conversation = Conversation(title: "Failure test", providerType: .localOllama)
        container.mainContext.insert(conversation)

        let completed = await service.sendMessage(
            content: "Hi",
            in: conversation,
            using: .local(LocalOllamaConfig(displayName: "Mock Ollama")),
            model: "m"
        ) { _ in }
        return Outcome(
            completed: completed,
            reply: try #require(conversation.sortedMessages.last),
            service: service,
            container: container
        )
    }

    @Test("Text that arrived before a failure is kept, with the server's reason beside it")
    func partialReplyIsKept() async throws {
        let result = try await reply(to: [
            #"{"model":"m","message":{"role":"assistant","content":"Half an answer"},"done":false}"#,
            #"{"error":"model runner has unexpectedly stopped"}"#
        ])
        #expect(!result.completed)
        #expect(result.reply.content == "Half an answer")
        #expect(result.reply.errorText?.contains("model runner has unexpectedly stopped") == true)
        #expect(!result.reply.isStreaming)
        #expect(result.service.error != nil)
    }

    @Test("A failure before any text leaves the reply empty and records the reason")
    func failureWithoutText() async throws {
        let result = try await reply(to: [#"{"error":"out of memory"}"#])
        #expect(result.reply.content.isEmpty)
        #expect(result.reply.errorText?.contains("out of memory") == true)
    }

    @Test("A stream that closes without a done message still ends, keeping held-back text")
    func streamClosesEarly() async throws {
        let result = try await reply(to: [
            #"{"model":"m","message":{"role":"assistant","content":"1 <"},"done":false}"#
        ])
        #expect(result.reply.content == "1 <")
        #expect(!result.reply.isStreaming)
        #expect(result.reply.errorText == nil)
    }
}

// MARK: - What is sent back to the model

@Suite("Chat History")
@MainActor
struct ChatHistoryTests {

    @Test("A partial reply is sent back, but never its error")
    func errorIsNotSent() {
        let failed = Message(content: "Half", role: .assistant)
        failed.errorText = "The server reported an error"
        let history = ChatService.history(from: [
            Message(content: "Question", role: .user), failed, Message(content: "Go on", role: .user)
        ])
        #expect(history.map(\.role) == ["user", "assistant", "user"])
        #expect(history.map(\.content) == ["Question", "Half", "Go on"])
    }

    /// Some chat templates reject two user messages in a row.
    @Test("An empty reply is left out and the user messages around it are joined")
    func emptyReplyIsDropped() {
        let failed = Message(content: "", role: .assistant)
        failed.errorText = "Timed out"
        let history = ChatService.history(from: [
            Message(content: "Question", role: .user), failed, Message(content: "Try again", role: .user)
        ])
        #expect(history.map(\.role) == ["user"])
        #expect(history.map(\.content) == ["Question\n\nTry again"])
    }
}

// MARK: - Apple Intelligence context limit

@Suite("Apple Intelligence Prompt Trimming")
struct AppleIntelligencePromptTests {

    private let messages = [
        ChatRequest.ChatMessage(role: "user", content: "one"),
        ChatRequest.ChatMessage(role: "assistant", content: "two"),
        ChatRequest.ChatMessage(role: "user", content: "three"),
        ChatRequest.ChatMessage(role: "assistant", content: "four"),
        ChatRequest.ChatMessage(role: "user", content: "five")
    ]

    @Test("A chat that fits is sent whole")
    func fits() async {
        let prompt = await AppleIntelligenceProvider.prompt(from: messages, limit: 1_000) { $0.count }
        #expect(prompt == "one\n\nAssistant: two\n\nthree\n\nAssistant: four\n\nfive")
    }

    @Test("The oldest messages go first, and the prompt starts with the user")
    func dropsOldest() async {
        // "Assistant: two…" onwards would fit in 45, but starts with a reply.
        let prompt = await AppleIntelligenceProvider.prompt(from: messages, limit: 45) { $0.count }
        #expect(prompt == "three\n\nAssistant: four\n\nfive")
    }

    @Test("The newest message is always sent, even when it is over the limit")
    func keepsNewest() async {
        let prompt = await AppleIntelligenceProvider.prompt(from: messages, limit: 1) { $0.count }
        #expect(prompt == "five")
    }

    @Test("The estimate counts one token per character for Chinese, and fewer for English")
    func estimate() {
        #expect(AppleIntelligenceProvider.estimatedTokenCount("你好世界") == 4)
        #expect(AppleIntelligenceProvider.estimatedTokenCount("abcdef") == 2)
        #expect(AppleIntelligenceProvider.estimatedTokenCount("a") == 1)
    }
}

/// Serves one canned NDJSON body for every request.
private final class FailingStreamMockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var responseBody: String?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let body = Self.responseBody,
              let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
