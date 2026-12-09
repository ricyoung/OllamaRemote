import Foundation
import Testing
@testable import OllamaRemoteFeature

@Suite("Model picker recommendations")
struct ModelRecommendationTests {

    @Test("Recommends the biggest Bonsai that fits the device", arguments: [
        (UInt64(12_000_000_000), "bonsai-8b-1bit-mlx"),
        (UInt64(8_000_000_000), "bonsai-8b-1bit-mlx"),
        (UInt64(6_000_000_000), "bonsai-8b-1bit-mlx"),
        (UInt64(4_000_000_000), "bonsai-4b-1bit-mlx"),
        (UInt64(2_000_000_000), "bonsai-1.7b-1bit-mlx"),
    ])
    func recommendsByMemory(memory: UInt64, expectedId: String) {
        let model = ModelRecommendations.recommendedOnDeviceModel(physicalMemoryBytes: memory)
        #expect(model?.id == expectedId)
    }

    @Test("The auto-router leads the free list and paid models are left out")
    func freeOrdering() {
        let catalog = [
            CloudModelPick(id: "z/zeta:free", name: "Zeta", isFree: true),
            CloudModelPick(id: "paid/model", name: "Paid", isFree: false,
                           inputPricePerMillion: 1, outputPricePerMillion: 2),
            CloudModelPick(id: "a/alpha:free", name: "Alpha", isFree: true),
            CloudModelPick(id: "openrouter/free", name: "Free Router", isFree: true),
        ]
        let free = ModelRecommendations.freeChatModels(from: catalog)
        #expect(free.map(\.id) == ["openrouter/free", "a/alpha:free", "z/zeta:free"])
    }

    @Test("Best-value picks take live prices but keep their own names and notes")
    func bestValueMerge() {
        let live = CloudModelPick(
            id: "thinkingmachines/inkling-2-mini", name: "Thinking Machines: Inkling 2 Mini",
            isFree: false, acceptsImages: true,
            inputPricePerMillion: 0.05, outputPricePerMillion: 0.20
        )
        let picks = ModelRecommendations.bestValueModels(from: [live])
        let inkling = picks.first { $0.id == live.id }
        #expect(inkling?.name == "Inkling 2 Mini")
        #expect(inkling?.note != nil)
        #expect(inkling?.inputPricePerMillion == 0.05)
        #expect(inkling?.outputPricePerMillion == 0.20)

        // Missing from the live catalog: the built-in fallback is kept.
        let qwen = picks.first { $0.id == "qwen/qwen4-35b-a3b" }
        #expect(qwen?.inputPricePerMillion == 0.06)
    }

    @Test("Price label reads per million tokens")
    func priceLabel() {
        let paid = CloudModelPick(id: "x/y", name: "Y", isFree: false,
                                  inputPricePerMillion: 0.06, outputPricePerMillion: 0.24)
        #expect(paid.priceLabel == "$0.06 in / $0.24 out per 1M tokens")
        #expect(CloudModelPick(id: "x/z:free", name: "Z", isFree: true).priceLabel == "Free")
    }
}

@Suite("OpenRouter routing and catalog")
struct OpenRouterCatalogTests {

    @Test("Free-only mode routes to the free variant once")
    func routing() {
        #expect(OpenRouterProvider.routedModelId("google/gemma-4-31b-it", freeOnly: true)
                == "google/gemma-4-31b-it:free")
        #expect(OpenRouterProvider.routedModelId("google/gemma-4-31b-it:free", freeOnly: true)
                == "google/gemma-4-31b-it:free")
        #expect(OpenRouterProvider.routedModelId("thinkingmachines/inkling-2-mini", freeOnly: false)
                == "thinkingmachines/inkling-2-mini")
    }

    @Test("The free auto-router is never given a :free suffix")
    func autoRouter() {
        #expect(OpenRouterProvider.routedModelId("openrouter/free", freeOnly: true) == "openrouter/free")
    }

    @Test("Catalog entries become picks; non-text models are dropped")
    func decodeCatalog() throws {
        let json = """
        {"data": [
          {"id": "thinkingmachines/inkling-2-mini", "name": "Inkling 2 Mini",
           "pricing": {"prompt": "0.00000006", "completion": "0.00000024"},
           "architecture": {"input_modalities": ["text", "image"], "output_modalities": ["text"]}},
          {"id": "google/gemma-4-31b-it:free", "name": "Gemma 4 31B (free)",
           "pricing": {"prompt": "0", "completion": "0"},
           "architecture": {"input_modalities": ["text"], "output_modalities": ["text"]}},
          {"id": "google/lyria-3-pro-preview", "name": "Lyria 3",
           "pricing": {"prompt": "0", "completion": "0"},
           "architecture": {"input_modalities": ["text"], "output_modalities": ["audio"]}},
          {"id": "legacy/no-architecture", "name": "Legacy",
           "pricing": {"prompt": "0.000001", "completion": "0.000002"}}
        ]}
        """
        let response = try JSONDecoder().decode(OpenRouterModelsResponse.self, from: Data(json.utf8))
        let picks = response.data.compactMap(\.cloudPick)

        #expect(picks.map(\.id) == [
            "thinkingmachines/inkling-2-mini", "google/gemma-4-31b-it:free", "legacy/no-architecture",
        ])

        let inkling = try #require(picks.first)
        #expect(!inkling.isFree)
        #expect(inkling.acceptsImages)
        #expect(abs((inkling.inputPricePerMillion ?? 0) - 0.06) < 1e-9)
        #expect(abs((inkling.outputPricePerMillion ?? 0) - 0.24) < 1e-9)

        let gemma = picks[1]
        #expect(gemma.isFree)
        #expect(gemma.inputPricePerMillion == nil)
    }
}
