import Foundation
import HuggingFace
import MLXLMCommon
import Tokenizers

/// The one place that knows how on-device models are fetched from Hugging Face,
/// where they live on disk, and how they are loaded into MLX.
///
/// mlx-swift-lm 3.x ships `#hubDownloader()` / `#huggingFaceTokenizerLoader()`
/// macros for this. The bridges are written out here instead so the app does not
/// depend on a compiler-plugin macro that Xcode asks every developer to trust.
enum MLXHub {
    /// The files mlx-swift-lm reads when it loads a model (weights, configs,
    /// tokenizer and chat template).
    static let modelFilePatterns = ["*.safetensors", "*.json", "*.jinja"]

    static let downloader: any MLXLMCommon.Downloader = HubDownloader(client: HubClient())
    static let tokenizerLoader: any MLXLMCommon.TokenizerLoader = TransformersTokenizerLoader()

    /// Downloads (or reuses from cache) every file the model needs, without loading
    /// it into memory.
    static func download(
        huggingFaceId: String,
        progress: @Sendable @escaping (Progress) -> Void
    ) async throws {
        _ = try await downloader.download(
            id: huggingFaceId,
            revision: "main",
            matching: modelFilePatterns,
            useLatest: false,
            progressHandler: progress
        )
    }

    /// Loads a model for inference, downloading anything that is missing.
    static func loadContainer(huggingFaceId: String) async throws -> ModelContainer {
        try await loadModelContainer(
            from: downloader,
            using: tokenizerLoader,
            id: huggingFaceId
        )
    }

    /// `Library/Caches/huggingface/hub/models--<org>--<name>` for a repository.
    static func cacheDirectory(for huggingFaceId: String) -> URL? {
        guard let repo = Repo.ID(rawValue: huggingFaceId) else { return nil }
        return HubCache.default.repoDirectory(repo: repo, kind: .model)
    }

    /// Where mlx-swift-lm 2.x (swift-transformers `HubApi`) stored models:
    /// `Library/Caches/models/<org>/<name>`. That layout is not readable by the
    /// 3.x loader, so these copies only take up space.
    static func legacyCacheDirectory(for huggingFaceId: String) -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appending(path: "models").appending(path: huggingFaceId)
    }
}

/// Bridges `HubClient` to mlx-swift-lm's `Downloader`.
private struct HubDownloader: MLXLMCommon.Downloader {
    let client: HubClient

    func download(
        id: String,
        revision: String?,
        matching patterns: [String],
        useLatest: Bool,
        progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> URL {
        guard let repo = Repo.ID(rawValue: id) else {
            throw LocalModelError.downloadFailed("Invalid Hugging Face repository id: \(id)")
        }
        return try await client.downloadSnapshot(
            of: repo,
            revision: revision ?? "main",
            matching: patterns,
            progressHandler: { @MainActor progress in
                progressHandler(progress)
            }
        )
    }
}

/// Loads tokenizers with swift-transformers' `AutoTokenizer`.
private struct TransformersTokenizerLoader: MLXLMCommon.TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        let upstream = try await AutoTokenizer.from(modelFolder: directory)
        return TokenizerBridge(upstream: upstream)
    }
}

/// Adapts a swift-transformers tokenizer to mlx-swift-lm's `Tokenizer`.
private struct TokenizerBridge: MLXLMCommon.Tokenizer {
    let upstream: any Tokenizers.Tokenizer

    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        upstream.encode(text: text, addSpecialTokens: addSpecialTokens)
    }

    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        upstream.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
    }

    func convertTokenToId(_ token: String) -> Int? {
        upstream.convertTokenToId(token)
    }

    func convertIdToToken(_ id: Int) -> String? {
        upstream.convertIdToToken(id)
    }

    var bosToken: String? { upstream.bosToken }
    var eosToken: String? { upstream.eosToken }
    var unknownToken: String? { upstream.unknownToken }

    func applyChatTemplate(
        messages: [[String: any Sendable]],
        tools: [[String: any Sendable]]?,
        additionalContext: [String: any Sendable]?
    ) throws -> [Int] {
        do {
            return try upstream.applyChatTemplate(
                messages: messages, tools: tools, additionalContext: additionalContext)
        } catch Tokenizers.TokenizerError.missingChatTemplate {
            throw MLXLMCommon.TokenizerError.missingChatTemplate
        }
    }
}
