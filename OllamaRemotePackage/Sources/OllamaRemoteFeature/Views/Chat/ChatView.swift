import SwiftUI
import SwiftData

public struct ChatView: View {
    @Bindable var conversation: Conversation
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext

    @State private var showShareSheet = false
    @State private var showModelEntryAlert = false
    @State private var showModelBrowser = false
    @State private var manualModelEntry = ""
    @FocusState private var isInputFocused: Bool
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Narrow layouts (iPhone, the Duo's cover screen) show conversation
    /// details as a sheet, so they get no details button in the bar.
    private var isNarrow: Bool {
        horizontalSizeClass == .compact
    }

    public init(conversation: Conversation) {
        self.conversation = conversation
    }

    /// Stream, draft and follow-ups live in AppState so they survive this view
    /// being rebuilt when the window changes size (fold, unfold, iPad resize).
    private var session: ConversationSession {
        appState.conversationSessions.session(for: conversation.id)
    }

    public var body: some View {
        @Bindable var session = session
        // Every width puts the provider and model under the chat title rather
        // than in a second header bar: the extra bar cost about 50 pt of height,
        // which hurt most on the unfolded Duo in landscape with the keyboard up.
        VStack(spacing: 0) {
            messagesList

            Divider()

            MessageInputView(
                text: $session.draft,
                isStreaming: session.isStreaming,
                isFocused: $isInputFocused,
                onSend: sendMessage,
                onCancel: cancelStream
            )
        }
        .navigationTitle(conversation.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                titleMenu
            }
            if !isNarrow {
                ToolbarItem(placement: .primaryAction) {
                    inspectorToggle
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showShareSheet = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share conversation")
                .disabled(conversation.messages.isEmpty)
            }
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(items: [exportConversation()])
        }
        .sheet(isPresented: $showModelBrowser) {
            ModelBrowserView(
                models: appState.availableModels,
                selectedID: appState.selectedModelId,
                showsFreeFilter: appState.activeProvider?.type == .openRouter
            ) { model in
                if let model {
                    selectModel(model.id)
                }
            }
        }
        .onKeyPress(.escape) {
            if session.isStreaming {
                cancelStream()
                return .handled
            }
            return .ignored
        }
        .task {
            await appState.loadModels()
            manualModelEntry = appState.selectedModelId ?? ""
            await handlePendingMessage()
        }
        .onChange(of: session.isStreaming) { _, isStreaming in
            // The model that just answered is now in memory (issue #4).
            if !isStreaming {
                Task { await appState.refreshLoadedModels() }
            }
        }
        .onChange(of: appState.activeProvider?.id) { _, _ in
            Task { await appState.loadModels() }
            manualModelEntry = appState.selectedModelId ?? ""
            // A chat with no messages yet belongs to the provider just picked;
            // otherwise Details kept showing the one it was created with.
            if conversation.messages.isEmpty, let provider = appState.activeProvider {
                conversation.record(provider: provider, model: appState.selectedModelId)
            }
        }
        .alert("Set Model ID", isPresented: $showModelEntryAlert) {
            TextField("Model or agent ID", text: $manualModelEntry)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Button("Save") {
                let trimmed = manualModelEntry.trimmingCharacters(in: .whitespacesAndNewlines)
                appState.selectedModelId = trimmed.isEmpty ? nil : trimmed
                if let providerId = appState.activeProvider?.id {
                    appState.setDefaultModel(appState.selectedModelId, for: providerId)
                }
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Use this when model discovery is unavailable.")
        }
    }

    private func exportConversation() -> String {
        var export = "# \(conversation.title)\n"
        export += "Date: \(conversation.createdAt.formatted(date: .long, time: .shortened))\n"
        export += "Provider: \(conversation.providerType.displayName)\n\n"
        export += "---\n\n"

        for message in conversation.sortedMessages {
            let role = message.role == .user ? "**You**" : "**Assistant**"
            export += "\(role):\n\(message.content)\n\n"
        }

        return export
    }

    private func handlePendingMessage() async {
        guard let pending = appState.pendingMessage else { return }
        appState.pendingMessage = nil

        // Wait for models to load
        while appState.isLoadingModels && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        // The view went away (for example a fold) before models loaded:
        // put the message back so the rebuilt view sends it.
        if Task.isCancelled {
            appState.pendingMessage = pending
            return
        }

        guard let config = appState.activeProvider,
              let modelId = appState.selectedModelId else { return }

        let session = self.session
        let systemPrompt = appState.systemPrompt
        // Unstructured so the reply keeps streaming if this view is rebuilt.
        Task {
            await session.send(
                pending,
                in: conversation,
                using: config,
                model: modelId,
                systemPrompt: systemPrompt,
                wantsFollowUps: false
            )
        }
    }

    // MARK: - Provider and model menus

    private func selectModel(_ modelId: String) {
        appState.selectedModelId = modelId
        if let providerId = appState.activeProvider?.id {
            appState.setDefaultModel(modelId, for: providerId)
        }
    }

    /// "Provider · model" shown under the chat title.
    private var titleSubtitle: String {
        let provider = appState.activeProvider?.displayName ?? "Choose a provider"
        guard let modelId = appState.selectedModelId else { return provider }
        let name = appState.availableModels.first { $0.id == modelId }?.name ?? modelId
        let model = LLMModel.shortName(name)
        // Apple Intelligence's one model shares the provider's name; don't say it twice.
        return model == provider ? provider : "\(provider) · \(model)"
    }

    /// The chat title with the provider and model underneath; tapping it opens
    /// the provider and model choices.
    private var titleMenu: some View {
        Menu {
            Section("Provider") {
                ForEach(appState.readyProviders) { config in
                    Button {
                        appState.selectProvider(config.id)
                        if appState.hapticsEnabled {
                            HapticService.shared.lightTap()
                        }
                    } label: {
                        if config.id == appState.activeProvider?.id {
                            Label(config.displayName, systemImage: "checkmark")
                        } else {
                            Label(config.displayName, systemImage: config.iconName)
                        }
                    }
                }
            }

            if appState.isLoadingModels {
                Text("Loading models…")
            } else if appState.availableModels.isEmpty {
                Button("Set Model ID…", systemImage: "pencil") {
                    manualModelEntry = appState.selectedModelId ?? ""
                    showModelEntryAlert = true
                }
            } else {
                Button("Choose Model…", systemImage: "cube") {
                    showModelBrowser = true
                }
            }
        } label: {
            VStack(spacing: 1) {
                Text(conversation.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                HStack(spacing: 3) {
                    Text(titleSubtitle)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.down")
                        .fontWeight(.semibold)
                        .imageScale(.small)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: isNarrow ? 260 : 420)
        }
        .accessibilityLabel("\(conversation.title), \(titleSubtitle)")
        .accessibilityHint("Changes the provider or model")
    }

    private var inspectorToggle: some View {
        Button {
            withAnimation {
                appState.showInspector.toggle()
            }
        } label: {
            // "sidebar.trailing.badge.arrow.right" is not an SF Symbol and drew a blank button.
            Image(systemName: "sidebar.trailing")
                .symbolVariant(appState.showInspector ? .fill : .none)
        }
        .accessibilityLabel(appState.showInspector ? "Hide conversation details" : "Show conversation details")
    }

    @ViewBuilder
    private var messagesList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(conversation.sortedMessages) { message in
                        MessageView(message: message)
                            .id(message.id)
                    }

                    // Follow-up questions
                    if appState.showFollowUpQuestions && !session.followUpQuestions.isEmpty && !session.isStreaming {
                        followUpQuestionsView
                            .id("followups")
                    }
                }
                .padding()
                // Keep lines readable when the chat is wide (unfolded Duo, iPad).
                .frame(maxWidth: Self.readableContentWidth)
                .frame(maxWidth: .infinity)
            }
            // Open at the latest message, including after a fold rebuilds this view.
            .defaultScrollAnchor(.bottom)
            .onChange(of: conversation.messages.count) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: session.followUpQuestions) { _, _ in
                scrollToBottom(proxy: proxy)
            }
        }
    }

    @ViewBuilder
    private var followUpQuestionsView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Follow-up questions")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            FlowLayout(spacing: 8) {
                ForEach(session.followUpQuestions, id: \.self) { question in
                    Button {
                        session.draft = question
                        session.followUpQuestions = []
                        isInputFocused = true
                    } label: {
                        Text(question)
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16)
                                    .strokeBorder(Color.accentColor.opacity(0.3), lineWidth: 1)
                            }
                            .hoverEffect(.lift)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 8)
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        if let lastMessage = conversation.sortedMessages.last {
            withAnimation {
                proxy.scrollTo(lastMessage.id, anchor: .bottom)
            }
        }
    }

    static let readableContentWidth: CGFloat = 760

    private func sendMessage() {
        let session = self.session
        let content = session.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty,
              let config = appState.activeProvider else { return }

        guard let modelId = appState.selectedModelId else {
            manualModelEntry = appState.getDefaultModel(for: config.id) ?? ""
            showModelEntryAlert = true
            return
        }

        // Clear input and dismiss keyboard to ensure TextField updates
        session.draft = ""
        isInputFocused = false

        // Haptic feedback
        if appState.hapticsEnabled {
            HapticService.shared.mediumTap()
        }

        // Auto-generate title from first message if still default
        if conversation.messages.isEmpty &&
           (conversation.title == "New Chat" || conversation.title == "New Conversation") {
            conversation.title = String(content.prefix(40))
        }

        let systemPrompt = appState.systemPrompt
        let wantsFollowUps = appState.showFollowUpQuestions
        // Unstructured so the reply keeps streaming if this view is rebuilt.
        Task {
            await session.send(
                content,
                in: conversation,
                using: config,
                model: modelId,
                systemPrompt: systemPrompt,
                wantsFollowUps: wantsFollowUps
            )
        }
    }

    private func cancelStream() {
        session.cancelStream()
    }
}
