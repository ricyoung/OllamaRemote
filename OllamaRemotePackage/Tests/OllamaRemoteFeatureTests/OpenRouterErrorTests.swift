import Foundation
import Testing
@testable import OllamaRemoteFeature

/// Model errors used to read only "HTTP error: 404" / "HTTP error: 402" because
/// the server's explanation in the response body was thrown away.
@Suite("Server Error Messages")
struct ServerErrorMessageTests {

    @Test("OpenAI/OpenRouter style error bodies are read", arguments: [
        (#"{"error":{"message":"No endpoints found matching your data policy","code":404}}"#, "No endpoints found matching your data policy"),
        (#"{"error":"model not found"}"#, "model not found"),
        (#"{"message":"Too many requests"}"#, "Too many requests"),
        (#"{"detail":"Invalid model"}"#, "Invalid model"),
    ])
    func readsMessage(body: String, expected: String) {
        #expect(NetworkError.serverMessage(from: Data(body.utf8)) == expected)
    }

    @Test("Bodies without a message give nil")
    func noMessage() {
        #expect(NetworkError.serverMessage(from: Data("<html>502</html>".utf8)) == nil)
        #expect(NetworkError.serverMessage(from: Data()) == nil)
    }

    @Test("402 explains that credits are needed, with the server's reason")
    func paymentRequired() throws {
        let text = try #require(NetworkError.httpError(statusCode: 402, message: "Insufficient credits").errorDescription)
        #expect(text.contains("credits"))
        #expect(text.contains("Insufficient credits"))
    }

    @Test("404 says the model isn't available right now")
    func notFound() throws {
        let text = try #require(NetworkError.httpError(statusCode: 404, message: nil).errorDescription)
        #expect(text.contains("isn't available"))
    }

    @Test("Each common status gets a plain explanation", arguments: [400, 401, 403, 408, 413, 429, 500, 502, 503])
    func plainExplanations(status: Int) throws {
        let text = try #require(NetworkError.httpError(statusCode: status, message: nil).errorDescription)
        #expect(!text.hasPrefix("HTTP error"))
        #expect(text.contains("\(status)"))
    }
}

@Suite("OpenRouter Chat Models")
struct OpenRouterChatModelTests {

    private func model(_ outputs: [String]?) throws -> OpenRouterModelsResponse.OpenRouterModel {
        let list = outputs.map { $0.map { "\"\($0)\"" }.joined(separator: ",") }
        let modalities = list.map { ",\"architecture\":{\"output_modalities\":[\($0)]}" } ?? ""
        let json = #"{"id":"x","name":"X"\#(modalities)}"#
        return try JSONDecoder().decode(OpenRouterModelsResponse.OpenRouterModel.self, from: Data(json.utf8))
    }

    @Test("Text models can chat; image, audio and video generators cannot")
    func chatModels() throws {
        #expect(try model(["text"]).isChatModel)
        #expect(try model(nil).isChatModel)
        #expect(!(try model(["image"]).isChatModel))
        #expect(!(try model(["image", "text"]).isChatModel))
        #expect(!(try model(["audio"]).isChatModel))
    }
}
