import SwiftUI
import SwiftData

extension EnvironmentValues {
    /// True when the chat column sits beside the list and shows `NewChatView`
    /// while no chat is open. The list column's own size class is compact even
    /// then, so it can't tell by itself.
    @Entry var chatColumnHasStartScreen = false
}

/// What the chat column shows when no chat is open (unfolded Duo, iPad): a
/// full-size message box and the model it will use, so starting a chat
/// doesn't depend on the small field at the bottom of the list.
struct NewChatView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            Text("Start a New Chat")
                .font(.title.bold())

            ModelChip()

            MessageInputView(
                text: $draft,
                isStreaming: false,
                isFocused: $isFocused,
                onSend: send,
                onCancel: {}
            )
            .clipShape(RoundedRectangle(cornerRadius: 28))
            .frame(maxWidth: 640)

            Text("Or pick a chat from the list.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Spacer()
            Spacer()
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func send() {
        if appState.startConversation(with: draft, in: modelContext) {
            draft = ""
        }
    }
}
