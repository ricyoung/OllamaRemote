import Foundation
import SwiftData

@Observable
@MainActor
public final class ChatService {
    public private(set) var isStreaming = false
    public private(set) var error: Error?

    private let providerFactory: ProviderFactory
    private let screenAwake: ScreenAwakeService
    private var currentStreamTask: Task<Bool, Never>?

    public init(
        providerFactory: ProviderFactory = .shared,
        screenAwake: ScreenAwakeService = .shared
    ) {
        self.providerFactory = providerFactory
        self.screenAwake = screenAwake
    }

    /// Builds the message list sent to the provider. A non-empty system prompt
    /// is sent as a leading "system" message, which HTTP providers (Ollama,
    /// OpenRouter, OpenClaw) understand. On-device providers read
    /// `ChatRequest.systemPrompt` instead and ignore the "system" role.
    nonisolated static func buildMessages(
        history: [ChatRequest.ChatMessage],
        systemPrompt: String?
    ) -> [ChatRequest.ChatMessage] {
        guard let prompt = normalizedSystemPrompt(systemPrompt) else {
            return history
        }
        return [ChatRequest.ChatMessage(role: "system", content: prompt)] + history
    }

    nonisolated static func normalizedSystemPrompt(_ systemPrompt: String?) -> String? {
        guard let trimmed = systemPrompt?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    /// Sends `content` and streams the reply into the conversation. Returns once
    /// the reply has finished, failed or been cancelled; `true` means it finished.
    @discardableResult
    public func sendMessage(
        content: String,
        in conversation: Conversation,
        using configuration: AnyProviderConfiguration,
        model: String,
        systemPrompt: String? = nil,
        onChunk: @escaping (String) -> Void
    ) async -> Bool {
        isStreaming = true
        error = nil

        let userMessage = Message(content: content, role: .user, conversation: conversation)
        conversation.messages.append(userMessage)
        conversation.updatedAt = Date()

        let assistantMessage = Message(content: "", role: .assistant, conversation: conversation)
        assistantMessage.isStreaming = true
        assistantMessage.modelUsed = model
        conversation.messages.append(assistantMessage)

        let provider = providerFactory.provider(for: configuration)

        let history = conversation.sortedMessages
            .filter { $0.id != assistantMessage.id }
            .map { ChatRequest.ChatMessage(role: $0.role.rawValue, content: $0.content) }

        let request = ChatRequest(
            model: model,
            messages: Self.buildMessages(history: history, systemPrompt: systemPrompt),
            stream: true,
            temperature: nil,
            maxTokens: nil,
            systemPrompt: Self.normalizedSystemPrompt(systemPrompt)
        )

        let screenAwake = self.screenAwake
        screenAwake.beginGeneration()

        let task = Task { () -> Bool in
            defer { screenAwake.endGeneration() }
            var completed = false
            do {
                var fullContent = ""
                var fullReasoning = ""
                for try await chunk in await provider.chatStream(request: request) {
                    if !chunk.reasoningDelta.isEmpty {
                        fullReasoning += chunk.reasoningDelta
                        assistantMessage.reasoning = fullReasoning
                    }
                    guard !chunk.delta.isEmpty || chunk.isFinished else { continue }
                    fullContent += chunk.delta
                    assistantMessage.content = fullContent
                    onChunk(chunk.delta)

                    if chunk.isFinished {
                        if let usage = chunk.usage {
                            assistantMessage.tokenCount = usage.completionTokens
                        }
                    }
                }
                assistantMessage.isStreaming = false
                completed = !Task.isCancelled
            } catch {
                assistantMessage.isStreaming = false
                if !Task.isCancelled {
                    assistantMessage.content = "Error: \(error.localizedDescription)"
                    self.error = error
                }
            }

            isStreaming = false
            return completed
        }
        currentStreamTask = task
        // Wait for the reply, so callers (such as follow-up questions) run after
        // it rather than against the still-empty assistant message. Awaiting an
        // unstructured task does not tie the reply to the caller: cancelling the
        // caller leaves the reply streaming, and only cancelStream() stops it.
        return await task.value
    }

    public func cancelStream() {
        currentStreamTask?.cancel()
        currentStreamTask = nil
        isStreaming = false
    }
}
