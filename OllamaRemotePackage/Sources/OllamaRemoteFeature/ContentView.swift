import SwiftUI
import SwiftData

public struct ContentView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var appState = AppState()
    @State private var showSplash = true
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var preferredCompactColumn: NavigationSplitViewColumn = .sidebar
    @State private var windowWidth: CGFloat = 0
    /// Set when opening Details hid the conversation list, so closing it can
    /// bring the list back without overriding a list the user hid themselves.
    @State private var listHiddenForInspector = false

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
                .environment(\.chatColumnHasStartScreen, horizontalSizeClass == .regular)
                // Narrower than the system default so the unfolded Duo keeps
                // more of its width for the chat.
                .navigationSplitViewColumnWidth(min: 240, ideal: 260, max: 320)
        } detail: {
            detailColumn
        }
        // Keep the list beside the chat in portrait too (unfolded Duo, iPad)
        // instead of sliding over it.
        .navigationSplitViewStyle(.balanced)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            windowWidth = width
        }
        .fullScreenCover(isPresented: Bindable(appState).isDuelPresented) {
            DuelView(session: appState.duelSession)
                .environment(appState)
        }
        .onChange(of: appState.showInspector) { _, isShowing in
            updateListForInspector(isShowing: isShowing)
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

    /// The list, the chat and Details don't all fit below this width (the
    /// unfolded Duo, iPad portrait), so Details takes the list's place there.
    static let threeColumnMinimumWidth: CGFloat = 1100

    private func updateListForInspector(isShowing: Bool) {
        if isShowing {
            guard horizontalSizeClass == .regular,
                  windowWidth < Self.threeColumnMinimumWidth,
                  columnVisibility != .detailOnly else { return }
            listHiddenForInspector = true
            withAnimation {
                columnVisibility = .detailOnly
            }
        } else if listHiddenForInspector {
            // Also runs when a fold closes Details, so the list is back on unfold.
            listHiddenForInspector = false
            withAnimation {
                columnVisibility = .all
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
                    InspectorView(conversation: conversation)
                        .inspectorColumnWidth(min: 280, ideal: 320, max: 400)
                }
        } else {
            NewChatView()
        }
    }
}
