import SwiftUI
import SwiftData

public struct ContentView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var appState = AppState()
    @State private var showSplash = true
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var preferredCompactColumn: NavigationSplitViewColumn = .sidebar

    public init() {}

    public var body: some View {
        ZStack {
            // One split view for every width. It collapses to a single column
            // on narrow screens (iPhone, the Duo's cover screen, iPad Slide Over)
            // and expands when the window widens. Keeping one view tree means a
            // fold or unfold doesn't rebuild the app's navigation.
            splitView
                .environment(appState)
                .opacity(showSplash ? 0 : 1)

            if showSplash {
                SplashView()
                    .transition(.opacity)
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                withAnimation(.easeOut(duration: 0.4)) {
                    showSplash = false
                }
            }
        }
    }

    private var splitView: some View {
        NavigationSplitView(
            columnVisibility: $columnVisibility,
            preferredCompactColumn: $preferredCompactColumn
        ) {
            ConversationListView()
        } detail: {
            detailColumn
        }
        .onChange(of: appState.selectedConversation?.id, initial: true) { _, newID in
            // When collapsed, show the chat for a selection and the list otherwise.
            preferredCompactColumn = newID == nil ? .sidebar : .detail
        }
        .onChange(of: horizontalSizeClass) { _, newSizeClass in
            // The inspector is a side panel when wide but a sheet when narrow;
            // close it on fold rather than pop a sheet over the chat.
            if newSizeClass == .compact {
                appState.showInspector = false
            }
        }
    }

    @ViewBuilder
    private var detailColumn: some View {
        @Bindable var state = appState
        if let conversation = appState.selectedConversation {
            ChatView(conversation: conversation)
                .id(conversation.id)
                .inspector(isPresented: $state.showInspector) {
                    // Its own stack keeps the inspector's "Details" title in the
                    // inspector. Without it, the title took over the chat's
                    // navigation bar in place of the conversation title.
                    NavigationStack {
                        InspectorView(conversation: conversation)
                    }
                    .inspectorColumnWidth(min: 280, ideal: 320, max: 400)
                }
        } else {
            ContentUnavailableView(
                "No Conversation Selected",
                systemImage: "bubble.left.and.bubble.right",
                description: Text("Select a conversation or create a new one")
            )
        }
    }
}
