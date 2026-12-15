import Foundation

public struct LLMModel: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let provider: ProviderType
    public let contextLength: Int?
    public let isFree: Bool
    /// True when the server reports the model is already in memory (Ollama's
    /// `/api/ps`), so it will answer without a load delay. Nil when unknown.
    public var isLoaded: Bool?

    public var displayId: String {
        isFree ? "\(id):free" : id
    }

    /// A compact label for tight spaces such as the chat header chip. Drops the
    /// namespace before the last "/" (e.g. "richardyoung/qwen4-35b:Q2_K" becomes
    /// "qwen4-35b:Q2_K"); names without a namespace are returned unchanged.
    public static func shortName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let slash = trimmed.lastIndex(of: "/") else { return trimmed }
        let tail = trimmed[trimmed.index(after: slash)...]
        return tail.isEmpty ? trimmed : String(tail)
    }

    public init(
        id: String,
        name: String,
        provider: ProviderType,
        contextLength: Int? = nil,
        isFree: Bool = false,
        isLoaded: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.contextLength = contextLength
        self.isFree = isFree
        self.isLoaded = isLoaded
    }
}
