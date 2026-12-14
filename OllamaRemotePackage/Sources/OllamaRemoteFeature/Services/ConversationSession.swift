import Foundation

/// Live chat state for one conversation: the stream in progress, the unsent
/// draft, and follow-up suggestions. It lives outside `ChatView`, so folding or
/// unfolding a foldable iPhone (or resizing an iPad window) can rebuild the view
/// without cancelling a reply or clearing what the user was typing.
@Observable
@MainActor
public final class ConversationSession {
    public let conversationID: UUID
    public let chatService: ChatService
    public var draft: String = ""
    public var followUpQuestions: [String] = []
    public private(set) var isGeneratingFollowUps = false

    private let providerFactory: ProviderFactory

    public init(conversationID: UUID, providerFactory: ProviderFactory = .shared) {
        self.conversationID = conversationID
        self.providerFactory = providerFactory
        self.chatService = ChatService(providerFactory: providerFactory)
    }

    public var isStreaming: Bool { chatService.isStreaming }

    /// Sends `content`, then asks for follow-up questions when `wantsFollowUps` is set.
    /// Callers start this in an unstructured `Task` so it outlives the view.
    public func send(
        _ content: String,
        in conversation: Conversation,
        using configuration: AnyProviderConfiguration,
        model: String,
        systemPrompt: String?,
        wantsFollowUps: Bool
    ) async {
        followUpQuestions = []
        let completed = await chatService.sendMessage(
            content: content,
            in: conversation,
            using: configuration,
            model: model,
            systemPrompt: systemPrompt
        ) { _ in }

        // Only suggest follow-ups for a reply that finished: not after an error
        // or when the user stopped it.
        guard wantsFollowUps, completed else { return }
        await generateFollowUpQuestions(in: conversation, using: configuration, model: model)
    }

    public func cancelStream() {
        chatService.cancelStream()
    }

    private func generateFollowUpQuestions(
        in conversation: Conversation,
        using configuration: AnyProviderConfiguration,
        model: String
    ) async {
        guard let lastAssistantMessage = conversation.sortedMessages.last,
              lastAssistantMessage.role == .assistant,
              !lastAssistantMessage.content.isEmpty else { return }

        isGeneratingFollowUps = true
        defer { isGeneratingFollowUps = false }

        let followUpPrompt = """
        Based on this conversation, suggest exactly 3 brief follow-up questions the user might ask next.
        Return ONLY the 3 questions, one per line, without numbering or bullets.
        Keep each question under 50 characters.
        """

        var contextMessages = conversation.sortedMessages.suffix(4).map { message in
            ChatRequest.ChatMessage(role: message.role.rawValue, content: message.content)
        }
        contextMessages.append(ChatRequest.ChatMessage(role: "user", content: followUpPrompt))

        let request = ChatRequest(model: model, messages: contextMessages, stream: false)
        let provider = providerFactory.provider(for: configuration)

        do {
            let response = try await provider.chat(request: request)
            followUpQuestions = Array(
                response.content
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty && $0.count < 100 }
                    .prefix(3)
            )
        } catch {
            // Follow-ups are optional, so the chat carries on; keep a record for Diagnostics.
            await DiagnosticsStore.shared.record(
                category: "chat",
                level: .warning,
                message: "Follow-up questions failed: \(error.localizedDescription)"
            )
        }
    }
}

/// Keeps one `ConversationSession` per conversation for the life of the app.
@Observable
@MainActor
public final class ConversationSessionStore {
    // Sessions are created lazily from view bodies; creating one must not
    // invalidate the views that read the store.
    @ObservationIgnored private var sessions: [UUID: ConversationSession] = [:]
    @ObservationIgnored private let providerFactory: ProviderFactory

    public init(providerFactory: ProviderFactory = .shared) {
        self.providerFactory = providerFactory
    }

    public func session(for conversationID: UUID) -> ConversationSession {
        if let existing = sessions[conversationID] {
            return existing
        }
        let session = ConversationSession(conversationID: conversationID, providerFactory: providerFactory)
        sessions[conversationID] = session
        return session
    }

    public func existingSession(for conversationID: UUID) -> ConversationSession? {
        sessions[conversationID]
    }

    /// Stops any reply in progress and forgets the session, for a deleted conversation.
    public func removeSession(for conversationID: UUID) {
        sessions.removeValue(forKey: conversationID)?.cancelStream()
    }

    public func removeAllSessions() {
        for session in sessions.values {
            session.cancelStream()
        }
        sessions.removeAll()
    }
}
