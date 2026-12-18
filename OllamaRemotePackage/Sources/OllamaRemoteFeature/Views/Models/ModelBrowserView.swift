import SwiftUI

/// A full-width, searchable model list grouped by family (Google, DeepSeek,
/// Qwen, …). Replaces pop-up menus, which can't be widened and grew to
/// hundreds of OpenRouter models.
struct ModelBrowserView: View {
    let models: [LLMModel]
    let selectedID: String?
    /// Shows the Free filter and badges (OpenRouter).
    var showsFreeFilter = false
    /// Offered when the list may be incomplete or empty.
    var allowsNone = false
    var onSelect: (LLMModel?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var freeOnly = false

    var body: some View {
        NavigationStack {
            let groups = ModelCatalog.groups(for: models, freeOnly: freeOnly, query: query)
            List {
                if showsFreeFilter {
                    Section {
                        Toggle("Free Models Only", isOn: $freeOnly)
                    }
                }

                if allowsNone && query.isEmpty {
                    Section {
                        Button {
                            choose(nil)
                        } label: {
                            HStack {
                                Text("None")
                                Spacer()
                                if selectedID == nil {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                        .accessibilityLabel("Selected")
                                }
                            }
                        }
                    }
                }

                ForEach(groups) { group in
                    Section {
                        ForEach(group.entries) { entry in
                            row(entry)
                        }
                    } header: {
                        Text(group.title)
                    }
                }
            }
            .overlay {
                if groups.isEmpty && !query.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search \(models.count) models"
            )
            .navigationTitle("Choose a Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func row(_ entry: ModelCatalog.Entry) -> some View {
        Button {
            choose(entry.model)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.displayName)
                        .foregroundStyle(.primary)
                    Text(entry.model.id)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if entry.model.isLoaded == true {
                    Image(systemName: "bolt.fill")
                        .foregroundStyle(.yellow)
                        .accessibilityLabel("Loaded in memory")
                }
                if showsFreeFilter && entry.model.isFree {
                    Text("Free")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.green.opacity(0.15), in: Capsule())
                        .foregroundStyle(.green)
                }
                if entry.model.id == selectedID {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .accessibilityLabel("Selected")
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
    }

    private func choose(_ model: LLMModel?) {
        onSelect(model)
        dismiss()
    }
}
