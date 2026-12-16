import Foundation
import Testing
@testable import OllamaRemoteFeature

/// Regression tests for the minor findings from the custom-servers review.
@Suite("Custom Server Review Follow-ups")
struct ReviewFollowUpTests {

    // A preset tested without a key used to say "rejected the API key".
    @Test("A server that needs a key and has none asks for one before testing")
    func missingKey() {
        var draft = ServerDraft.from(preset: ServerPreset.all[0])
        #expect(draft.needsKeyBeforeTesting(hasStoredKey: false))
        #expect(!draft.needsKeyBeforeTesting(hasStoredKey: true))
        draft.apiKey = "sk-123"
        #expect(!draft.needsKeyBeforeTesting(hasStoredKey: false))
        #expect(!ServerDraft().needsKeyBeforeTesting(hasStoredKey: false))
    }

    // HTTP 400/500 used to read "Can't reach the server".
    @Test("A server that answers with an error says so", arguments: [400, 500, 503])
    func serverError(status: Int) {
        #expect(ServerConnectionTester.classify(status: status, body: Data(), error: nil) == .serverError(status))
        #expect(ServerTestResult.serverError(status).message.contains("HTTP \(status)"))
    }

    // Non-streamed replies (follow-ups) failed on servers that omit id or role.
    @Test("Non-streamed replies decode without id, role or with null content")
    func lenientCompletion() throws {
        #expect(try OpenAIStreamParser.completionText(from: Data(#"{"choices":[{"message":{"content":"Hi"}}]}"#.utf8)) == "Hi")
        #expect(try OpenAIStreamParser.completionText(from: Data(#"{"choices":[{"message":{"content":null}}]}"#.utf8)) == "")
        #expect(throws: OpenAIStreamParser.StreamError.server("busy")) {
            try OpenAIStreamParser.completionText(from: Data(#"{"error":{"message":"busy"}}"#.utf8))
        }
    }

    // A stream that closed without [DONE] lost held-back text and never finished.
    @Test("Ending a stream without [DONE] flushes held-back text once")
    func endWithoutDone() throws {
        var parser = OpenAIStreamParser()
        let first = try parser.consume(#"data: {"choices":[{"delta":{"content":"Hello <"}}]}"#)
        #expect(first?.delta == "Hello ")
        let flushed = parser.endOfStream()
        let final = try #require(flushed)
        #expect(final.delta == "<")
        #expect(final.isFinished)
        let again = parser.endOfStream()
        #expect(again == nil)
    }

    @Test("After [DONE] there is nothing left to flush")
    func endAfterDone() throws {
        var parser = OpenAIStreamParser()
        _ = try parser.consume("data: [DONE]")
        let flushed = parser.endOfStream()
        #expect(flushed == nil)
    }

    // Entries this build couldn't read were dropped on the next save.
    @Test("Unreadable stored entries survive a save")
    func preservesUnreadable() throws {
        let server = CustomServerConfig(displayName: "A", baseURL: URL(string: "http://10.0.0.2:8000/v1")!)
        let stored = "[\(String(decoding: try JSONEncoder().encode(server), as: UTF8.self)), {\"future\":\"format\"}]"
        let loaded = CustomServerConfig.decodeStored(Data(stored.utf8))
        #expect(loaded.servers.map(\.displayName) == ["A"])
        #expect(loaded.unreadable.count == 1)

        let saved = try #require(CustomServerConfig.encodeStored([server], unreadable: loaded.unreadable))
        let again = CustomServerConfig.decodeStored(saved)
        #expect(again.servers.count == 1)
        #expect(again.unreadable.count == 1)
        let raw = try #require(String(data: again.unreadable[0], encoding: .utf8))
        #expect(raw.contains("future"))
    }

    // Testing an edited address sent the stored key to the new host.
    @Test("A stored key is only reused for the same scheme, host and port")
    func storedKeyReuse() {
        let old = URL(string: "https://ai.example.com/v1")!
        #expect(ServerDraft.mayReuseStoredKey(from: old, to: URL(string: "https://ai.example.com/v2")!))
        #expect(!ServerDraft.mayReuseStoredKey(from: old, to: URL(string: "https://evil.example.com/v1")!))
        #expect(!ServerDraft.mayReuseStoredKey(from: old, to: URL(string: "http://ai.example.com/v1")!))
        #expect(!ServerDraft.mayReuseStoredKey(from: old, to: URL(string: "https://ai.example.com:8443/v1")!))
    }

    // Settings rows used the generic icon for every custom server.
    @Test("A custom server shows its preset's icon")
    func presetIcon() {
        let groq = CustomServerConfig(displayName: "Groq", baseURL: URL(string: "https://api.groq.com/openai/v1")!, presetID: "groq")
        #expect(groq.iconName == "bolt")
        let plain = CustomServerConfig(displayName: "X", baseURL: URL(string: "http://10.0.0.2:8000/v1")!)
        #expect(plain.iconName == "server.rack")
    }

    // Ports above 65535 were accepted.
    @Test("Out-of-range ports are refused", arguments: ["10.0.0.2:99999", "http://10.0.0.2:0"])
    func portRange(input: String) {
        #expect(throws: ServerURLError.invalid) {
            try CustomServerConfig.normalizedBaseURL(from: input)
        }
    }
}
