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

    /// The conversation as sent to a model. Replies that failed or were stopped
    /// before any text arrived are left out. That can put two user messages in a
    /// row, which some chat templates reject, so those are joined into one.
    static func history(from messages: [Message]) -> [ChatRequest.ChatMessage] {
        var history: [ChatRequest.ChatMessage] = []
        for message in messages where !message.content.isEmpty {
            var content = message.content
            if message.role == .user, let previous = history.last, previous.role == MessageRole.user.rawValue {
                history.removeLast()
                content = previous.content + "\n\n" + content
            }
            history.append(ChatRequest.ChatMessage(role: message.role.rawValue, content: content))
        }
        return history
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
        conversation.record(provider: configuration, model: model)

        let assistantMessage = Message(content: "", role: .assistant, conversation: conversation)
        assistantMessage.isStreaming = true
        assistantMessage.modelUsed = model
        conversation.messages.append(assistantMessage)

        let provider = providerFactory.provider(for: configuration)

        let history = Self.history(
            from: conversation.sortedMessages.filter { $0.id != assistantMessage.id }
        )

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
            var fullContent = ""
            var fullReasoning = ""
            // Writing every token into the message re-rendered the whole
            // reply as Markdown each time; long replies froze the screen
            // (issue #13). Publish at most every 100 ms instead.
            var throttle = UpdateThrottle(interval: .milliseconds(100))
            func publish() {
                if assistantMessage.content != fullContent {
                    assistantMessage.content = fullContent
                }
                if !fullReasoning.isEmpty, assistantMessage.reasoning != fullReasoning {
                    assistantMessage.reasoning = fullReasoning
                }
            }
            do {
                for try await chunk in await provider.chatStream(request: request) {
                    fullReasoning += chunk.reasoningDelta
                    fullContent += chunk.delta
                    if !chunk.delta.isEmpty {
                        onChunk(chunk.delta)
                    }
                    if chunk.isFinished, let usage = chunk.usage {
                        assistantMessage.tokenCount = usage.completionTokens
                    }
                    if throttle.shouldFire(at: .now) {
                        publish()
                    }
                }
                publish()
                assistantMessage.isStreaming = false
                completed = !Task.isCancelled
            } catch {
                // Keep what arrived before a stop or failure.
                publish()
                assistantMessage.isStreaming = false
                if !Task.isCancelled {
                    assistantMessage.errorText = error.localizedDescription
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

/// Lets an action run at most once per `interval`. The first call always fires.
struct UpdateThrottle {
    let interval: Duration
    private var lastFire: ContinuousClock.Instant?

    init(interval: Duration) {
        self.interval = interval
    }

    mutating func shouldFire(at now: ContinuousClock.Instant) -> Bool {
        if let lastFire, now - lastFire < interval {
            return false
        }
        lastFire = now
        return true
    }
}
