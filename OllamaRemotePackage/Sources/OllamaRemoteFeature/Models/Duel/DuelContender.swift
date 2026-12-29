import Foundation

/// A model that can take part in a duel.
public struct DuelContender: Codable, Hashable, Sendable, Identifiable {
    public let provider: ProviderType
    public let modelID: String
    public let name: String
    public let isFree: Bool

    public var id: String { "\(provider.rawValue)/\(modelID)" }

    public init(provider: ProviderType, modelID: String, name: String, isFree: Bool) {
        self.provider = provider
        self.modelID = modelID
        self.name = name
        self.isFree = isFree
    }

    public static let appleIntelligence = DuelContender(
        provider: .appleIntelligence,
        modelID: "apple-intelligence",
        name: "Apple Intelligence",
        isFree: true
    )

    init(_ model: LLMModel) {
        self.init(provider: model.provider, modelID: model.id, name: model.name, isFree: model.isFree)
    }
}

/// Which half of the screen an answer is on.
public enum DuelPosition: String, CaseIterable, Identifiable, Sendable {
    case a, b

    public var id: String { rawValue }
    public var letter: String { rawValue.uppercased() }
}

/// The user's verdict.
public enum DuelVote: String, Sendable {
    case a, b, tie, bothBad
}
