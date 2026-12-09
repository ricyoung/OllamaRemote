import Foundation
import Testing
@testable import OllamaRemoteFeature

// MARK: - Conversation history

@Suite("On-device transcript")
struct OnDeviceTranscriptTests {

    private func message(_ role: String, _ content: String) -> ChatRequest.ChatMessage {
        ChatRequest.ChatMessage(role: role, content: content)
    }

    @Test("Earlier turns become history and the last user message is the prompt")
    func keepsEarlierTurns() throws {
        let transcript = try OnDeviceProvider.transcript(from: [
            message("system", "Be brief."),
            message("user", "My name is Ric."),
            message("assistant", "Hi Ric."),
            message("user", "What is my name?"),
        ])

        #expect(transcript.prompt == "What is my name?")
        #expect(transcript.history.map(\.role) == ["user", "assistant"])
        #expect(transcript.history.map(\.content) == ["My name is Ric.", "Hi Ric."])
    }

    @Test("A single message has no history")
    func singleMessage() throws {
        let transcript = try OnDeviceProvider.transcript(from: [message("user", "Hello")])
        #expect(transcript.prompt == "Hello")
        #expect(transcript.history.isEmpty)
    }

    @Test("A conversation that does not end with the user is rejected")
    func requiresTrailingUserMessage() {
        #expect(throws: OnDeviceError.self) {
            try OnDeviceProvider.transcript(from: [message("assistant", "Hi")])
        }
        #expect(throws: OnDeviceError.self) {
            try OnDeviceProvider.transcript(from: [message("system", "Be brief.")])
        }
    }
}

// MARK: - Reasoning filter

@Suite("Think tag filter")
struct ThinkTagFilterTests {

    private func run(_ chunks: [String]) -> String {
        var filter = ThinkTagFilter()
        return chunks.map { filter.consume($0) }.joined() + filter.finish()
    }

    @Test("Text without reasoning passes through unchanged")
    func passthrough() {
        #expect(run(["Hello", ", ", "world"]) == "Hello, world")
    }

    @Test("A reasoning block in one chunk is removed")
    func wholeBlock() {
        #expect(run(["<think>\nlet me see\n</think>\n\n391"]) == "391")
    }

    @Test("Tags split across chunks are still removed")
    func splitTags() {
        #expect(run(["<th", "ink>hidden</th", "ink>", "\nAnswer"]) == "Answer")
    }

    @Test("Text that only looks like the start of a tag is kept")
    func lookalike() {
        #expect(run(["a <", "b"]) == "a <b")
        #expect(run(["ends with <th"]) == "ends with <th")
    }

    @Test("An unfinished reasoning block shows nothing")
    func unterminated() {
        #expect(run(["Before <think>never closed"]) == "Before ")
    }
}

// MARK: - Model catalog

@Suite("On-device model catalog")
struct LocalModelCatalogTests {

    private static let gigabyte: UInt64 = 1_000_000_000

    @Test("Model ids are unique")
    func uniqueIds() {
        let ids = LocalModel.availableModels.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test("Every model has a Hugging Face id and positive size")
    func catalogIsComplete() {
        for model in LocalModel.availableModels {
            #expect(model.huggingFaceId?.contains("/") == true, "\(model.id)")
            #expect(model.downloadBytes > 0, "\(model.id)")
            #expect(model.contextLength > 0, "\(model.id)")
        }
    }

    @Test("Bonsai models are offered first")
    func bonsaiFirst() {
        let firstIds = LocalModel.availableModels.prefix(LocalModel.bonsaiModels.count).map(\.id)
        #expect(firstIds == LocalModel.bonsaiModels.map(\.id))
        #expect(LocalModel.bonsaiModels.allSatisfy { $0.huggingFaceId?.hasPrefix("prism-ml/") == true })
    }

    @Test("Previously shipped model ids still exist so downloads are kept")
    func legacyIdsKept() {
        let ids = Set(LocalModel.availableModels.map(\.id))
        for id in ["qwen3-0.6b-mlx", "smollm2-360m-mlx", "qwen3-1.7b-mlx", "gemma3-1b-mlx",
                   "qwen3-4b-mlx", "gemma3-4b-mlx", "ministral-3b-mlx", "gemma3-12b-mlx"] {
            #expect(ids.contains(id), "\(id)")
        }
    }

    @Test("Memory gating allows devices that report slightly under their marketed RAM")
    func memoryGating() throws {
        let bonsai27B = try #require(LocalModel.availableModels.first { $0.id == "bonsai-27b-1bit-mlx" })
        // A "12 GB" iPhone reports about 11.2 GiB.
        #expect(bonsai27B.fits(physicalMemoryBytes: 12_000_000_000 - 800_000_000))
        #expect(!bonsai27B.fits(physicalMemoryBytes: 8 * Self.gigabyte))

        let bonsai8B = try #require(LocalModel.availableModels.first { $0.id == "bonsai-8b-1bit-mlx" })
        #expect(bonsai8B.fits(physicalMemoryBytes: 6 * Self.gigabyte))
        #expect(!bonsai8B.fits(physicalMemoryBytes: 4 * Self.gigabyte))
    }

    @Test("Download size is shown approximately")
    func sizeLabel() throws {
        let bonsai8B = try #require(LocalModel.availableModels.first { $0.id == "bonsai-8b-1bit-mlx" })
        #expect(bonsai8B.size.hasPrefix("~"))
        #expect(bonsai8B.size.contains("GB"))
    }
}
