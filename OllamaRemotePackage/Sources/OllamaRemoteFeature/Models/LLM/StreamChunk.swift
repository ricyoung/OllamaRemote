import Foundation

public struct StreamChunk: Sendable {
    public let delta: String
    /// Reasoning ("thinking") text from models that think before answering.
    /// Shown apart from the answer and never sent back to the model.
    public let reasoningDelta: String
    public let isFinished: Bool
    public let usage: TokenUsage?

    public struct TokenUsage: Sendable {
        public let promptTokens: Int
        public let completionTokens: Int
        public let totalTokens: Int
        /// What the request cost in USD, when the provider reports it (OpenRouter).
        public let cost: Double?

        public init(promptTokens: Int, completionTokens: Int, totalTokens: Int, cost: Double? = nil) {
            self.promptTokens = promptTokens
            self.completionTokens = completionTokens
            self.totalTokens = totalTokens
            self.cost = cost
        }
    }

    public init(
        delta: String,
        reasoningDelta: String = "",
        isFinished: Bool,
        usage: TokenUsage? = nil
    ) {
        self.delta = delta
        self.reasoningDelta = reasoningDelta
        self.isFinished = isFinished
        self.usage = usage
    }
}
