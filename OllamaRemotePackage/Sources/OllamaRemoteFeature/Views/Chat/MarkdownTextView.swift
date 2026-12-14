import SwiftUI
import MarkdownView

public struct MarkdownTextView: View {
    let content: String
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    /// 17 pt at the default size, scaled with the system text size (Dynamic
    /// Type) so Larger Text in Accessibility reaches the chat.
    @ScaledMetric(relativeTo: .body) private var baseFontSize: CGFloat = 17

    public init(content: String) {
        self.content = content
    }

    public var body: some View {
        MarkdownView(content)
            // The in-app Text Size setting nudges the system size up or down.
            .font(.system(size: baseFontSize + CGFloat(appState.fontSizeOffset * 2)))
            .tint(.accentColor)
            .textSelection(.enabled)
    }
}
