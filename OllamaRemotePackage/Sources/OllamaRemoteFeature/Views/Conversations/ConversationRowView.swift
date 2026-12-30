import SwiftUI

public struct ConversationRowView: View {
    let conversation: Conversation
    @State private var appeared = false

    public init(conversation: Conversation) {
        self.conversation = conversation
    }

    public var body: some View {
        HStack(spacing: 14) {
            // Provider icon with glass background
            providerIcon

            VStack(alignment: .leading, spacing: 6) {
                // Title and time row
                HStack {
                    Text(conversation.title)
                        .font(.headline)
                        .lineLimit(1)

                    Spacer()

                    Text(relativeTime)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Preview and message count row
                HStack {
                    if let preview = lastMessagePreview {
                        Text(preview)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("No messages yet")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                            .italic()
                    }

                    Spacer()

                    // Message count badge with glass effect
                    if conversation.messages.count > 0 {
                        Text("\(conversation.messages.count)")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary.opacity(0.8))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 10)
        .onAppear {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8).delay(Double.random(in: 0...0.1))) {
                appeared = true
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .hoverEffect(.highlight)
    }

    @ViewBuilder
    private var providerIcon: some View {
        ZStack {
            // Glass background
            Circle()
                .fill(.ultraThinMaterial)
                .frame(width: 44, height: 44)

            // Gradient overlay
            Circle()
                .fill(providerGradient)
                .frame(width: 44, height: 44)
                .opacity(0.9)

            // Icon
            Image(systemName: conversation.providerType.iconName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
        }
        .shadow(color: providerColor.opacity(0.3), radius: 8, y: 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(conversation.providerType.displayName)
    }

    private var providerGradient: LinearGradient {
        LinearGradient(
            colors: [providerColor, providerColor.opacity(0.7)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var providerColor: Color {
        switch conversation.providerType {
        case .appleIntelligence:
            return .indigo
        case .onDevice:
            return .purple
        case .localOllama:
            return .blue
        case .ollamaCloud:
            return .cyan
        case .openRouter:
            return .orange
        case .openClaw:
            return .mint
        case .customServer:
            return .teal
        }
    }

    private var relativeTime: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.dateTimeStyle = .named
        // A chat saved a moment ago can be stamped a few milliseconds ahead of
        // now, which read "in 0s"; clamp so it reads "now".
        let now = Date()
        return formatter.localizedString(for: min(conversation.updatedAt, now), relativeTo: now)
    }

    private var lastMessagePreview: String? {
        guard let lastMessage = conversation.sortedMessages.last else { return nil }
        if lastMessage.content.isEmpty, let errorText = lastMessage.errorText {
            return "Reply failed: " + Self.plainPreview(errorText)
        }
        let prefix = lastMessage.role == .user ? "You: " : ""
        return prefix + Self.plainPreview(lastMessage.content)
    }

    /// One line of plain text from a Markdown reply, for the conversation list.
    /// Previews used to show raw syntax such as "The **Apple Newton** was a **…".
    /// Pure text work, so it is nonisolated: callers off the main actor (tests) would
    /// otherwise trap on the View's inherited main-actor isolation check.
    nonisolated static func plainPreview(_ markdown: String, limit: Int = 60) -> String {
        // Only the start is shown, so don't parse a long reply in full: the row
        // re-renders while that reply streams in.
        let lines = String(markdown.prefix(limit * 10))
            .components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
            .map { line in
                // Block markers the inline parser leaves in place: headings,
                // bullets, numbered items and quotes.
                line.replacingOccurrences(
                    of: #"^\s*(#{1,6}|[-*+]|\d+[.)]|>)\s+"#,
                    with: "",
                    options: .regularExpression
                )
            }
        let joined = lines.joined(separator: " ")
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        let plain = (try? AttributedString(markdown: joined, options: options))
            .map { String($0.characters) } ?? joined
        let collapsed = plain
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return String(collapsed.prefix(limit))
    }
}
