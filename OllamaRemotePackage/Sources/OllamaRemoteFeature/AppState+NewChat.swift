import Foundation
import SwiftData

extension AppState {
    /// "Provider · model", as shown under a chat's title and on the model button.
    public var providerAndModelSummary: String {
        let provider = activeProvider?.displayName ?? "Choose a provider"
        guard let modelId = selectedModelId else { return provider }
        let name = availableModels.first { $0.id == modelId }?.name ?? modelId
        let model = LLMModel.shortName(name)
        // Apple Intelligence's one model shares the provider's name; don't say it twice.
        return model == provider ? provider : "\(provider) · \(model)"
    }

    /// Creates a chat titled from `text`, opens it, and queues `text` for the
    /// chat to send once its models have loaded. Returns false for blank text.
    @discardableResult
    public func startConversation(with text: String, in context: ModelContext) -> Bool {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return false }

        let conversation = Conversation(
            title: String(content.prefix(30)),
            providerType: activeProvider?.type ?? .localOllama
        )
        context.insert(conversation)
        selectedConversation = conversation
        pendingMessage = content
        return true
    }
}
