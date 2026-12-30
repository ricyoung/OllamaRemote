import Foundation
import SwiftData

@Model
public final class Message {
    @Attribute(.unique) public var id: UUID
    public var content: String
    public var role: MessageRole
    public var timestamp: Date
    public var isStreaming: Bool
    public var tokenCount: Int?
    public var modelUsed: String?
    /// The model's reasoning, if it thought before answering. Optional so
    /// existing stores migrate without a schema version bump.
    public var reasoning: String?
    /// Why the reply failed, if it did. Kept apart from `content`, so the text
    /// that arrived before the failure stays and the error is never sent back
    /// to the model. Optional so existing stores migrate without a version bump.
    public var errorText: String?

    @Relationship(inverse: \Conversation.messages)
    public var conversation: Conversation?

    public init(
        content: String,
        role: MessageRole,
        conversation: Conversation? = nil
    ) {
        self.id = UUID()
        self.content = content
        self.role = role
        self.timestamp = Date()
        self.isStreaming = false
        self.conversation = conversation
    }
}
