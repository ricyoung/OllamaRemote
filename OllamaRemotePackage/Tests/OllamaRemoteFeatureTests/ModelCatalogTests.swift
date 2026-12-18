import Foundation
import Testing
@testable import OllamaRemoteFeature

@Suite("Model Catalog Grouping")
struct ModelCatalogTests {

    private func openRouter(_ id: String, _ name: String, free: Bool = false) -> LLMModel {
        LLMModel(id: id, name: name, provider: .openRouter, isFree: free)
    }

    private func ollama(_ id: String, loaded: Bool? = nil) -> LLMModel {
        LLMModel(id: id, name: id, provider: .localOllama, isFree: true, isLoaded: loaded)
    }

    @Test("OpenRouter models group by the vendor in their name, which is dropped from the row")
    func openRouterFamilies() {
        let groups = ModelCatalog.groups(for: [
            openRouter("google/gemma-4-26b-a4b-it:free", "Google: Gemma 4 26B A4B (free)", free: true),
            openRouter("deepseek/deepseek-v4.1-flash", "DeepSeek: DeepSeek V4.1 Flash"),
            openRouter("google/gemini-3-pro", "Google: Gemini 3 Pro"),
        ])
        #expect(groups.map(\.title) == ["DeepSeek", "Google"])
        #expect(groups[1].entries.map(\.displayName) == ["Gemini 3 Pro", "Gemma 4 26B A4B (free)"])
    }

    @Test("Without a vendor in the name, the id's namespace names the family")
    func vendorFromID() {
        let groups = ModelCatalog.groups(for: [openRouter("mistralai/mistral-large", "mistral-large")])
        #expect(groups.first?.title == "Mistral")
    }

    @Test("Ollama models group by model family, not by who uploaded them")
    func ollamaFamilies() {
        let groups = ModelCatalog.groups(for: [
            ollama("richardyoung/qwen4-35b-a3b-rebel-think-uncensored:Q2_K"),
            ollama("qwen3:8b"),
            ollama("llama3.2:3b"),
            ollama("deepseek-r1:14b"),
            ollama("mimo-v2.6:latest"),
        ])
        #expect(groups.map(\.title) == ["DeepSeek", "Llama", "Mimo", "Qwen"])
        #expect(groups.last?.entries.count == 2)
    }

    @Test("Names sort naturally: 4 before 12")
    func naturalSort() {
        let groups = ModelCatalog.groups(for: [ollama("gemma3:12b"), ollama("gemma3:4b"), ollama("gemma3:1b")])
        #expect(groups.first?.entries.map(\.model.id) == ["gemma3:1b", "gemma3:4b", "gemma3:12b"])
    }

    @Test("Models already in memory come first in their own group")
    func loadedFirst() {
        let groups = ModelCatalog.groups(for: [ollama("qwen3:8b", loaded: false), ollama("llama3.2:3b", loaded: true)])
        #expect(groups.first?.title == "Loaded in Memory")
        #expect(groups.first?.entries.map(\.model.id) == ["llama3.2:3b"])
        #expect(groups.map(\.title) == ["Loaded in Memory", "Qwen"])
    }

    @Test("Free-only and search narrow the list")
    func filters() {
        let models = [
            openRouter("google/gemma-4:free", "Google: Gemma 4 (free)", free: true),
            openRouter("openai/gpt-6.3", "OpenAI: GPT-6.3 Astra"),
            openRouter("qwen/qwen3.8-flash", "Qwen: Qwen3.8 Flash Next"),
        ]
        #expect(ModelCatalog.groups(for: models, freeOnly: true).flatMap(\.entries).map(\.model.id) == ["google/gemma-4:free"])
        #expect(ModelCatalog.groups(for: models, query: "astra").flatMap(\.entries).map(\.model.id) == ["openai/gpt-6.3"])
        #expect(ModelCatalog.groups(for: models, query: "qwen").first?.title == "Qwen")
        #expect(ModelCatalog.groups(for: models, query: "nothing-matches").isEmpty)
    }
}
