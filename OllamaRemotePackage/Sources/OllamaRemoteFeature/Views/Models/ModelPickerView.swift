import SwiftUI

/// One place to choose where chats run: Apple Intelligence, a model on this
/// iPhone, or a cloud model through OpenRouter. Each tier leads with the model
/// that suits this device best.
public struct ModelPickerView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var modelManager = LocalModelManager.shared
    @State private var catalog: CatalogState = .loading
    @State private var apiKey = ""
    @State private var isSavingKey = false
    @State private var showAllFree = false
    @State private var paidModelToConfirm: CloudModelPick?
    @State private var errorMessage: String?
    @State private var showAddServer = false

    enum CatalogState {
        case loading
        case loaded([CloudModelPick])
        case failed(String)
    }

    /// How many free cloud models to show before "Show all".
    private static let freePreviewCount = 5

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Pick where your AI runs. You can change this any time from the model button above the message box.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                appleIntelligenceSection
                onDeviceSection
                cloudSection

                Section {
                    Button {
                        showAddServer = true
                    } label: {
                        Label("Add Your Own Server", systemImage: "server.rack")
                    }
                } footer: {
                    Text("LM Studio, llama.cpp, vLLM, Groq, or any OpenAI-compatible server.")
                }
            }
            .sheet(isPresented: $showAddServer) {
                AddServerView()
            }
            .navigationTitle("Choose a Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await loadCatalog() }
            .alert(
                "Use a paid model?",
                isPresented: .init(
                    get: { paidModelToConfirm != nil },
                    set: { if !$0 { paidModelToConfirm = nil } }
                ),
                presenting: paidModelToConfirm
            ) { model in
                Button("Cancel", role: .cancel) {}
                Button("Use \(model.name)") {
                    appState.setOpenRouterFreeOnly(false)
                    use(model.id, on: .openRouter)
                }
            } message: { model in
                Text("\(model.name) costs \(model.priceLabel), billed to your OpenRouter account. This turns off \"Prefer Free Models\".")
            }
            .alert("Choose a Model", isPresented: .init(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: {
                if let errorMessage {
                    Text(errorMessage)
                }
            }
        }
    }

    // MARK: - Apple Intelligence

    @ViewBuilder
    private var appleIntelligenceSection: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                tierIcon("apple.intelligence", color: .purple)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Apple Intelligence")
                        .font(.headline)
                    Text(AppleIntelligenceProvider.unavailabilityReason
                         ?? "Built into iOS. Free, private, nothing to download.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if AppleIntelligenceProvider.isAvailable {
                    useButton(modelId: "apple-intelligence", provider: .appleIntelligence)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Built In")
        }
    }

    // MARK: - On this device

    @ViewBuilder
    private var onDeviceSection: some View {
        Section {
            if let recommended = ModelRecommendations.recommendedOnDeviceModel {
                onDeviceRow(recommended, isRecommended: true)
            }

            ForEach(otherDownloadedModels) { model in
                onDeviceRow(model, isRecommended: false)
            }

            NavigationLink {
                LocalModelsView()
            } label: {
                Label("All on-device models", systemImage: "square.stack.3d.up")
            }
        } header: {
            Text("On This \(UIDevice.current.model)")
        } footer: {
            Text("Runs offline. Nothing you type leaves the device.")
        }
    }

    private var otherDownloadedModels: [LocalModel] {
        let recommendedId = ModelRecommendations.recommendedOnDeviceModel?.id
        return LocalModel.availableModels.filter {
            $0.id != recommendedId && modelManager.isModelDownloaded($0)
        }
    }

    private func onDeviceRow(_ model: LocalModel, isRecommended: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                tierIcon("iphone", color: .green)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(model.displayName)
                            .font(.headline)
                        if isRecommended {
                            Text("Best for this \(UIDevice.current.model)")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.green.opacity(0.15), in: Capsule())
                                .foregroundStyle(.green)
                        }
                    }
                    Text("\(model.parameters) · \(model.quantization) · \(model.size)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let summary = model.summary {
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                onDeviceAction(model)
            }

            if modelManager.downloadingModels.contains(model.id) {
                ProgressView(value: modelManager.downloadProgress[model.id] ?? 0)
                    .accessibilityLabel("Downloading \(model.displayName)")
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func onDeviceAction(_ model: LocalModel) -> some View {
        if modelManager.downloadingModels.contains(model.id) {
            Button {
                modelManager.cancelDownload(for: model)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel download of \(model.displayName)")
        } else if modelManager.isModelDownloaded(model) {
            useButton(modelId: model.id, provider: .onDevice)
        } else {
            Button("Get") {
                download(model)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .disabled(!model.fitsThisDevice)
            .accessibilityLabel("Download \(model.displayName), \(model.size)")
        }
    }

    // MARK: - Cloud

    @ViewBuilder
    private var cloudSection: some View {
        let hasKey = isOpenRouterReady

        if !hasKey {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Free models in the cloud")
                        .font(.headline)
                    Text("Create a free OpenRouter account, copy an API key and paste it here. Free models cost nothing.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let keysURL = URL(string: "https://openrouter.ai/keys") {
                        Link(destination: keysURL) {
                            Label("Get a free key", systemImage: "key.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                }
                .padding(.vertical, 4)

                HStack {
                    SecureField("Paste OpenRouter key", text: $apiKey)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button("Save") { saveKey() }
                        .disabled(apiKey.isEmpty || isSavingKey)
                }
            } header: {
                Text("Cloud · OpenRouter")
            }
        }

        Section {
            switch catalog {
            case .loading:
                HStack {
                    ProgressView()
                    Text("Loading free models…")
                        .foregroundStyle(.secondary)
                }
            case .failed(let message):
                VStack(alignment: .leading, spacing: 6) {
                    Text("Could not load OpenRouter models: \(message)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Try Again") {
                        Task { await loadCatalog() }
                    }
                }
            case .loaded(let models):
                let free = ModelRecommendations.freeChatModels(from: models)
                let shown = showAllFree ? free : Array(free.prefix(Self.freePreviewCount))
                ForEach(shown) { model in
                    cloudRow(model, enabled: hasKey)
                }
                if free.count > Self.freePreviewCount {
                    Button(showAllFree ? "Show fewer" : "Show all \(free.count) free models") {
                        showAllFree.toggle()
                    }
                }
            }
        } header: {
            Text(hasKey ? "Cloud · Free" : "Free Models")
        }

        Section {
            ForEach(bestValueModels) { model in
                cloudRow(model, enabled: hasKey)
            }
        } header: {
            Text("Cloud · Best Value")
        } footer: {
            Text("The newest models, too big for a phone. Paid per use on OpenRouter; a typical chat costs well under a cent.")
        }
    }

    private var bestValueModels: [CloudModelPick] {
        if case .loaded(let models) = catalog {
            return ModelRecommendations.bestValueModels(from: models)
        }
        return ModelRecommendations.bestValueCloudModels
    }

    private func cloudRow(_ model: CloudModelPick, enabled: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            tierIcon("cloud", color: .blue)

            VStack(alignment: .leading, spacing: 4) {
                Text(model.name)
                    .font(.headline)
                HStack(spacing: 6) {
                    Text(model.priceLabel)
                    if model.acceptsImages {
                        Label("Images", systemImage: "photo")
                            .labelStyle(.titleAndIcon)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let note = model.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if isActive(model.id, on: .openRouter) {
                activeMark
            } else {
                Button("Use") {
                    if !model.isFree, appState.openRouterConfiguration?.preferFreeModels == true {
                        paidModelToConfirm = model
                    } else {
                        use(model.id, on: .openRouter)
                    }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .disabled(!enabled)
                .accessibilityHint(enabled ? "Chats will use \(model.name)" : "Add an OpenRouter key first")
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Shared pieces

    private func tierIcon(_ systemName: String, color: Color) -> some View {
        Image(systemName: systemName)
            .font(.title3)
            .foregroundStyle(color.gradient)
            .frame(width: 32)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func useButton(modelId: String, provider: ProviderType) -> some View {
        if isActive(modelId, on: provider) {
            activeMark
        } else {
            Button("Use") {
                use(modelId, on: provider)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
        }
    }

    private var activeMark: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.title3)
            .foregroundStyle(.green)
            .accessibilityLabel("In use")
    }

    private var isOpenRouterReady: Bool {
        guard let config = appState.openRouterConfiguration else { return false }
        return appState.configuredProviderIds.contains(config.id.uuidString)
    }

    private func isActive(_ modelId: String, on provider: ProviderType) -> Bool {
        appState.activeProvider?.type == provider && appState.selectedModelId == modelId
    }

    // MARK: - Actions

    private func use(_ modelId: String, on provider: ProviderType) {
        Task {
            do {
                try await appState.useModel(modelId, providerType: provider)
                HapticService.shared.success()
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func download(_ model: LocalModel) {
        Task {
            do {
                try await modelManager.downloadModel(model)
                // Downloaded on purpose from here, so start using it right away.
                use(model.id, on: .onDevice)
            } catch is CancellationError {
                // The user stopped the download.
            } catch let error as URLError where error.code == .cancelled {
                // Same, surfaced by URLSession.
            } catch {
                errorMessage = "Download failed: \(error.localizedDescription)"
            }
        }
    }

    private func saveKey() {
        isSavingKey = true
        Task {
            defer { isSavingKey = false }
            do {
                try await appState.saveOpenRouterAPIKey(apiKey)
                apiKey = ""
            } catch {
                errorMessage = "Could not save the key: \(error.localizedDescription)"
            }
        }
    }

    private func loadCatalog() async {
        catalog = .loading
        do {
            catalog = .loaded(try await OpenRouterProvider.publicCatalog())
        } catch {
            catalog = .failed(error.localizedDescription)
        }
    }
}
