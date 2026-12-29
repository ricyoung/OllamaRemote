import SwiftUI
import SwiftData

public struct ConversationListView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Conversation.updatedAt, order: .reverse) private var conversations: [Conversation]
    @State private var editMode: EditMode = .inactive
    @State private var quickMessage = ""
    @State private var navigationPath = NavigationPath()
    @State private var searchText = ""
    @State private var conversationToRename: Conversation?
    @State private var renameText = ""
    @FocusState private var isQuickInputFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showModelPicker = false
    @State private var showSettings = false
    @Environment(\.chatColumnHasStartScreen) private var chatColumnHasStartScreen
    @AppStorage("hasSeenModelPicker") private var hasSeenModelPicker = false

    private var filteredConversations: [Conversation] {
        if searchText.isEmpty {
            return conversations
        }
        return conversations.filter { conversation in
            conversation.title.localizedCaseInsensitiveContains(searchText) ||
            conversation.messages.contains { message in
                message.content.localizedCaseInsensitiveContains(searchText)
            }
        }
    }

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        VStack(spacing: 0) {
            // Selection drives the split view's detail column, so the open chat
            // is the same whether the window is narrow or wide.
            List(selection: $state.selectedConversation) {
                if searchText.isEmpty {
                    Section {
                        Button {
                            appState.isDuelPresented = true
                        } label: {
                            Label("Model Duel", systemImage: "rectangle.split.2x1")
                        }
                        .accessibilityHint("Asks two models the same question")
                        .accessibilityIdentifier("modelDuel")
                    }
                }

                ForEach(filteredConversations) { conversation in
                    NavigationLink(value: conversation) {
                        ConversationRowView(conversation: conversation)
                    }
                    .contextMenu {
                        Button {
                            renameText = conversation.title
                            conversationToRename = conversation
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }

                        Button(role: .destructive) {
                            deleteConversation(conversation)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
                .onDelete(perform: deleteConversations)
            }
            .overlay {
                if conversations.isEmpty && quickMessage.isEmpty {
                    ContentUnavailableView {
                        Label("No Conversations", systemImage: "bubble.left.and.bubble.right")
                    } description: {
                        Text(chatColumnHasStartScreen
                             ? "Start a chat on the right"
                             : "Type below to start chatting")
                    }
                } else if filteredConversations.isEmpty && !searchText.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
            }

            // When wide, the chat column has a full-size start screen instead.
            if !chatColumnHasStartScreen {
                quickStartInput
            }
        }
        .navigationTitle("Conversations")
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search conversations")
        // On iPhone the search field sat at the bottom right under "Ask anything"
        // and looked like a second input; show it as a search button instead.
        .searchToolbarBehavior(.minimize)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    createNewConversation()
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .accessibilityLabel("New chat")
                .keyboardShortcut("n", modifiers: .command)
            }

            ToolbarItem(placement: .topBarLeading) {
                // A sheet, not a push: pushing from the sidebar would replace
                // the open chat when the split view is expanded.
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gear")
                }
                .accessibilityLabel("Settings")
                .keyboardShortcut(",", modifiers: .command)
            }

            ToolbarItem(placement: .topBarTrailing) {
                if !conversations.isEmpty {
                    EditButton()
                }
            }
        }
        .environment(\.editMode, $editMode)
        .sheet(isPresented: $showModelPicker) {
            ModelPickerView()
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showSettings = false }
                        }
                    }
            }
        }
        .onAppear {
            cleanupOldConversations()
            DuelRecord.removeOldText(olderThanDays: appState.autoDeleteDays, in: modelContext)
            StatsService.shared.recordActivity()
        }
        .task {
            // Show the picker once to people who have not set anything up yet.
            guard !hasSeenModelPicker else { return }
            hasSeenModelPicker = true
            if appState.configuredProviderIds.isEmpty,
               LocalModelManager.shared.downloadedModels.isEmpty {
                showModelPicker = true
            }
        }
        .alert("Rename Conversation", isPresented: .init(
            get: { conversationToRename != nil },
            set: { if !$0 { conversationToRename = nil } }
        )) {
            TextField("Title", text: $renameText)
            Button("Cancel", role: .cancel) {
                conversationToRename = nil
            }
            Button("Save") {
                if let conversation = conversationToRename {
                    conversation.title = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                conversationToRename = nil
            }
        }
    }

    @ViewBuilder
    private var quickStartInput: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()

            ModelChip()
                .padding(.horizontal, 16)
                .padding(.top, 10)

            HStack(spacing: 12) {
                ZStack(alignment: .leading) {
                    // Custom placeholder with animated rainbow gradient
                    if quickMessage.isEmpty {
                        // Hold the gradient still when Reduce Motion is on.
                        TimelineView(.animation(minimumInterval: 0.05, paused: reduceMotion)) { timeline in
                            let phase = timeline.date.timeIntervalSince1970.truncatingRemainder(dividingBy: 6) / 6

                            Text("Ask anything...")
                                .font(.body)
                                .fontWeight(.medium)
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [
                                            Color(hue: phase, saturation: 0.8, brightness: 0.85),
                                            Color(hue: (phase + 0.2).truncatingRemainder(dividingBy: 1), saturation: 0.8, brightness: 0.85),
                                            Color(hue: (phase + 0.4).truncatingRemainder(dividingBy: 1), saturation: 0.8, brightness: 0.85),
                                            Color(hue: (phase + 0.6).truncatingRemainder(dividingBy: 1), saturation: 0.8, brightness: 0.85)
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .opacity(isQuickInputFocused ? 0.3 : 1.0)
                        }
                        .padding(.horizontal, 16)
                    }

                    TextField("", text: $quickMessage, axis: .vertical)
                        .textFieldStyle(.plain)
                        // The visible placeholder is a custom view, so name the field for VoiceOver.
                        .accessibilityLabel("Ask anything")
                        .lineLimit(1...4)
                        .focused($isQuickInputFocused)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                }
                .background(
                    RoundedRectangle(cornerRadius: 24)
                        .fill(Color(.systemBackground))
                        .shadow(color: Color.black.opacity(0.1), radius: 6, y: 3)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 24)
                        .strokeBorder(
                            isQuickInputFocused ? Color.accentColor : Color(.systemGray3),
                            lineWidth: isQuickInputFocused ? 2 : 1.5
                        )
                }
                .animation(.easeInOut(duration: 0.2), value: isQuickInputFocused)
                .onSubmit {
                    startQuickConversation()
                }

                Button {
                    startQuickConversation()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(
                            quickMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? Color(.systemGray3)
                                : Color.accentColor
                        )
                }
                .disabled(quickMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Start chat")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(Color(.secondarySystemBackground))
    }

    private func startQuickConversation() {
        guard appState.startConversation(with: quickMessage, in: modelContext) else { return }
        quickMessage = ""
        isQuickInputFocused = false
    }

    private func createNewConversation() {
        // Reuse an untouched chat instead of stacking up empty "New Chat" rows.
        if let empty = conversations.first(where: { $0.messages.isEmpty }) {
            appState.selectedConversation = empty
            return
        }
        let providerType = appState.activeProvider?.type ?? .localOllama
        let conversation = Conversation(
            title: "New Chat",
            providerType: providerType
        )
        modelContext.insert(conversation)
        appState.selectedConversation = conversation
    }

    private func deleteConversations(at offsets: IndexSet) {
        for index in offsets {
            let conversation = filteredConversations[index]
            deleteConversation(conversation)
        }
    }

    private func deleteConversation(_ conversation: Conversation) {
        if appState.selectedConversation?.id == conversation.id {
            appState.selectedConversation = nil
        }
        appState.conversationSessions.removeSession(for: conversation.id)
        modelContext.delete(conversation)
    }

    private func cleanupOldConversations() {
        // Chats that were opened but never used only clutter the list.
        for conversation in conversations
        where conversation.messages.isEmpty && conversation.id != appState.selectedConversation?.id {
            deleteConversation(conversation)
        }

        let days = appState.autoDeleteDays
        guard days > 0 else { return } // 0 means never delete

        let cutoffDate = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()

        for conversation in conversations where !conversation.isDeleted {
            if conversation.updatedAt < cutoffDate {
                deleteConversation(conversation)
            }
        }
    }
}
