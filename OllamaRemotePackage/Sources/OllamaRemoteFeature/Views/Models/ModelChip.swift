import SwiftUI

/// A button that names the provider and model chats will use, and changes
/// them. It replaces a bare chip icon that was easy to mistake for Settings.
struct ModelChip: View {
    @Environment(AppState.self) private var appState
    @State private var showModelBrowser = false
    @State private var showModelSetup = false

    var body: some View {
        Menu {
            Section("Provider") {
                ForEach(appState.readyProviders) { config in
                    Button {
                        appState.selectProvider(config.id)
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
            } else if !appState.availableModels.isEmpty {
                Button("Choose Model…", systemImage: "cube") {
                    showModelBrowser = true
                }
            }

            Button("Add Models and Servers…", systemImage: "plus.circle") {
                showModelSetup = true
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "cpu")
                Text(appState.providerAndModelSummary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .fontWeight(.semibold)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.thinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Model: \(appState.providerAndModelSummary)")
        .accessibilityHint("Changes the provider or model for new chats")
        .accessibilityIdentifier("modelChip")
        .sheet(isPresented: $showModelBrowser) {
            ModelBrowserView(
                models: appState.availableModels,
                selectedID: appState.selectedModelId,
                showsFreeFilter: appState.activeProvider?.type == .openRouter
            ) { model in
                guard let model else { return }
                appState.selectedModelId = model.id
                if let providerId = appState.activeProvider?.id {
                    appState.setDefaultModel(model.id, for: providerId)
                }
            }
        }
        .sheet(isPresented: $showModelSetup) {
            ModelPickerView()
        }
        // Names the model before the first chat, and again after a provider change.
        .task(id: appState.activeProvider?.id) {
            if appState.availableModels.isEmpty && !appState.isLoadingModels {
                await appState.loadModels()
            }
        }
    }
}
