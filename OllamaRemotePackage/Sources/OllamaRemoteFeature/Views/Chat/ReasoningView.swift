import SwiftUI

/// The reasoning a thinking model produced before its answer. Collapsed by
/// default; shows "Thinking…" with a spinner until the answer starts.
struct ReasoningView: View {
    let reasoning: String
    let isThinking: Bool
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            Text(reasoning)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
        } label: {
            HStack(spacing: 6) {
                if isThinking {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "brain")
                        .accessibilityHidden(true)
                }
                Text(isThinking ? "Thinking…" : "Reasoning")
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)
        }
        .accessibilityHint(isExpanded ? "Hides the model's reasoning" : "Shows the model's reasoning")
    }
}
