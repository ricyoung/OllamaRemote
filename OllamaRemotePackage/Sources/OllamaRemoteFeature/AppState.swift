import Foundation
import SwiftData
import SwiftUI

@Observable
@MainActor
public final class AppState {
    public var selectedProviderId: UUID?
    public var providerConfigurations: [AnyProviderConfiguration] = []
    public var selectedConversation: Conversation?
    public var availableModels: [LLMModel] = []
    public var selectedModelId: String?
    public var isLoadingModels = false
    public var modelError: Error?
    public var autoSaveChats: Bool = true
    public var pendingMessage: String?
    public var fontSizeOffset: Int = 0 // -2 to +2
    public var hapticsEnabled: Bool = true
    public var showFollowUpQuestions: Bool = true
    public var autoDeleteDays: Int = 30 // 0 = never delete
    public var defaultModelIds: [String: String] = [:] // providerId -> modelId
    public var configuredProviderIds: Set<String> = [] // providers with API keys set
    public var showInspector: Bool = false // iPad inspector panel
    public var systemPrompt: String = "" // Sent with every chat; empty = none
    public var keepScreenOn: Bool = false // Keep display awake while app is open

    /// Per-conversation chat state (stream, draft, follow-ups) that outlives
    /// `ChatView`, so a fold or window resize doesn't interrupt a reply.
    public let conversationSessions: ConversationSessionStore

    /// The current Model Duel. Lives here so folding the phone or closing the
    /// duel screen doesn't restart it.
    public let duelSession = DuelSession()
    public var isDuelPresented = false

    private let settingsStore: SettingsStore
    private let providerFactory: ProviderFactory

    public var enabledProviders: [AnyProviderConfiguration] {
        providerConfigurations.filter { $0.isEnabled }
    }

    /// Providers that are enabled AND properly configured (have API keys or don't need them)
    public var readyProviders: [AnyProviderConfiguration] {
        enabledProviders.filter { isProviderConfigured($0) }
    }

    /// Check if a provider is properly configured to be used
    public func isProviderConfigured(_ config: AnyProviderConfiguration) -> Bool {
        switch config.type {
        case .localOllama:
            // Local Ollama is always ready (uses default host/port)
            return true
        case .ollamaCloud, .openRouter, .openClaw:
            // Cloud providers need API key
            return configuredProviderIds.contains(config.id.uuidString)
        case .onDevice:
            // On-device needs at least one downloaded model
            return !LocalModelManager.shared.downloadedModels.isEmpty
        case .appleIntelligence:
            // Apple Intelligence is ready if available on this device
            return AppleIntelligenceProvider.isAvailable
        case .customServer:
            guard case .custom(let server) = config else { return false }
            return !server.requiresAPIKey || configuredProviderIds.contains(config.id.uuidString)
        }
    }

    public var activeProvider: AnyProviderConfiguration? {
        guard let id = selectedProviderId,
              let provider = providerConfigurations.first(where: { $0.id == id }),
              provider.isEnabled else {
            return enabledProviders.first
        }
        return provider
    }

    public init(
        settingsStore: SettingsStore = .shared,
        providerFactory: ProviderFactory = .shared
    ) {
        self.settingsStore = settingsStore
        self.providerFactory = providerFactory
        self.conversationSessions = ConversationSessionStore(providerFactory: providerFactory)
        loadConfigurations()
        autoSaveChats = settingsStore.loadAutoSaveChats()
        fontSizeOffset = settingsStore.loadFontSizeOffset()
        hapticsEnabled = settingsStore.loadHapticsEnabled()
        showFollowUpQuestions = settingsStore.loadShowFollowUpQuestions()
        autoDeleteDays = settingsStore.loadAutoDeleteDays()
        defaultModelIds = settingsStore.loadDefaultModelIds()
        configuredProviderIds = settingsStore.loadConfiguredProviderIds()
        systemPrompt = settingsStore.loadSystemPrompt()
        keepScreenOn = settingsStore.loadKeepScreenOn()
        ScreenAwakeService.shared.keepAwakeWhileOpen = keepScreenOn
    }

    public func loadConfigurations() {
        providerConfigurations = settingsStore.loadProviderConfigurations()
            + settingsStore.loadCustomServers().map { .custom($0) }
        let savedId = settingsStore.loadSelectedProviderId()

        // Use saved ID if that provider is enabled, otherwise use first enabled provider
        if let savedId, providerConfigurations.first(where: { $0.id == savedId })?.isEnabled == true {
            selectedProviderId = savedId
        } else {
            selectedProviderId = enabledProviders.first?.id
        }
    }

    public func saveConfigurations() {
        settingsStore.saveProviderConfigurations(providerConfigurations.filter { $0.type != .customServer })
        settingsStore.saveCustomServers(customServers)
        settingsStore.saveSelectedProviderId(selectedProviderId)
    }

    public func selectProvider(_ id: UUID) {
        selectedProviderId = id
        // Use default model for this provider if set
        selectedModelId = defaultModelIds[id.uuidString]
        availableModels = []
        saveConfigurations()
    }

    /// Updates which Local Ollama models are in memory without touching the
    /// selection. Sending a message loads its model, so call this after a reply.
    public func refreshLoadedModels() async {
        guard let config = activeProvider, config.type == .localOllama,
              !availableModels.isEmpty else { return }
        let provider = providerFactory.provider(for: config)
        guard let fresh = try? await provider.fetchModels(),
              activeProvider?.id == config.id else { return }
        let loadedByID = Dictionary(fresh.map { ($0.id, $0.isLoaded) }, uniquingKeysWith: { first, _ in first })
        availableModels = availableModels.map { model in
            var model = model
            model.isLoaded = loadedByID[model.id] ?? model.isLoaded
            return model
        }
    }

    public func loadModels() async {
        guard let config = activeProvider else { return }

        isLoadingModels = true
        modelError = nil
        let providerId = config.id.uuidString
        let savedDefaultModelId = defaultModelIds[providerId]

        let provider = providerFactory.provider(for: config)
        do {
            availableModels = try await provider.fetchModels()
            // Keep saved model IDs even when discovery is unavailable.
            if let savedDefaultModelId {
                if availableModels.isEmpty || availableModels.contains(where: { $0.id == savedDefaultModelId }) {
                    selectedModelId = savedDefaultModelId
                } else if let first = availableModels.first {
                    selectedModelId = first.id
                }
            } else if selectedModelId == nil, let first = availableModels.first {
                selectedModelId = first.id
            }
        } catch {
            modelError = error
            availableModels = []
            if let savedDefaultModelId {
                selectedModelId = savedDefaultModelId
            }
        }

        isLoadingModels = false
    }

    public func updateProviderConfiguration(_ config: AnyProviderConfiguration) {
        if let index = providerConfigurations.firstIndex(where: { $0.id == config.id }) {
            providerConfigurations[index] = config

            // If the disabled provider was selected, switch to first enabled
            if config.id == selectedProviderId && !config.isEnabled {
                selectedProviderId = enabledProviders.first?.id
                selectedModelId = nil
                availableModels = []
            }

            saveConfigurations()
            providerFactory.clearCache()
        }
    }

    public func setAutoSaveChats(_ enabled: Bool) {
        autoSaveChats = enabled
        settingsStore.saveAutoSaveChats(enabled)
    }

    /// Deletes every saved conversation and duel, and stops anything in progress
    /// so a late answer can't bring one back.
    func clearHistory(in context: ModelContext) {
        selectedConversation = nil
        conversationSessions.removeAllSessions()
        duelSession.reset(clearingQuestion: true)
        do {
            for conversation in try context.fetch(FetchDescriptor<Conversation>()) {
                context.delete(conversation)
            }
            for duel in try context.fetch(FetchDescriptor<DuelRecord>()) {
                context.delete(duel)
            }
            try context.save()
        } catch {
            let message = "Clearing history failed: \(error.localizedDescription)"
            Task {
                await DiagnosticsStore.shared.record(category: "storage", level: .error, message: message)
            }
        }
    }

    public func setFontSizeOffset(_ offset: Int) {
        fontSizeOffset = max(-2, min(2, offset))
        settingsStore.saveFontSizeOffset(fontSizeOffset)
    }

    public func setHapticsEnabled(_ enabled: Bool) {
        hapticsEnabled = enabled
        settingsStore.saveHapticsEnabled(enabled)
    }

    public func setShowFollowUpQuestions(_ enabled: Bool) {
        showFollowUpQuestions = enabled
        settingsStore.saveShowFollowUpQuestions(enabled)
    }

    public func setAutoDeleteDays(_ days: Int) {
        autoDeleteDays = max(0, days)
        settingsStore.saveAutoDeleteDays(autoDeleteDays)
    }

    public func setSystemPrompt(_ prompt: String) {
        systemPrompt = prompt
        settingsStore.saveSystemPrompt(prompt)
    }

    public func setKeepScreenOn(_ enabled: Bool) {
        keepScreenOn = enabled
        settingsStore.saveKeepScreenOn(enabled)
        ScreenAwakeService.shared.keepAwakeWhileOpen = enabled
    }

    // MARK: - Default Model per Provider

    public func setDefaultModel(_ modelId: String?, for providerId: UUID) {
        let key = providerId.uuidString
        if let modelId {
            defaultModelIds[key] = modelId
        } else {
            defaultModelIds.removeValue(forKey: key)
        }
        settingsStore.saveDefaultModelIds(defaultModelIds)
    }

    public func getDefaultModel(for providerId: UUID) -> String? {
        defaultModelIds[providerId.uuidString]
    }

    // MARK: - Provider Configuration Status

    public func markProviderConfigured(_ providerId: UUID) {
        configuredProviderIds.insert(providerId.uuidString)
        settingsStore.saveConfiguredProviderIds(configuredProviderIds)
    }

    public func markProviderUnconfigured(_ providerId: UUID) {
        configuredProviderIds.remove(providerId.uuidString)
        settingsStore.saveConfiguredProviderIds(configuredProviderIds)
    }

    // MARK: - Model Picker

    /// Chats with `modelId` on the first provider of `providerType` from now on:
    /// enables that provider if needed, selects it, and saves the model as its default.
    public func useModel(_ modelId: String, providerType: ProviderType) async throws {
        guard let existing = providerConfigurations.first(where: { $0.type == providerType }) else {
            throw ModelPickerError.providerMissing(providerType.displayName)
        }
        if !existing.isEnabled {
            updateProviderConfiguration(existing.settingEnabled(true))
        }
        selectProvider(existing.id)
        selectedModelId = modelId
        setDefaultModel(modelId, for: existing.id)
        await loadModels()
    }

    /// The OpenRouter provider's settings, if the app has one.
    public var openRouterConfiguration: OpenRouterConfig? {
        for config in providerConfigurations {
            if case .openRouter(let openRouter) = config { return openRouter }
        }
        return nil
    }

    // MARK: - Custom Servers

    /// User-added OpenAI-compatible servers, in the order they were added.
    public var customServers: [CustomServerConfig] {
        providerConfigurations.compactMap { config in
            if case .custom(let server) = config { return server }
            return nil
        }
    }

    /// Saves a new server, stores its key in the Keychain, and selects it.
    public func addCustomServer(_ server: CustomServerConfig, apiKey: String?) async throws {
        try await storeCustomServerKey(apiKey, for: server)
        providerConfigurations.append(.custom(server))
        saveConfigurations()
        providerFactory.clearCache()
        selectProvider(server.id)
    }

    /// Saves changes to an existing server. A nil or empty `apiKey` keeps the
    /// stored key; turning off "requires key" removes it.
    public func updateCustomServer(_ server: CustomServerConfig, apiKey: String?) async throws {
        try await storeCustomServerKey(apiKey, for: server)
        updateProviderConfiguration(.custom(server))
    }

    /// Removes a server and its Keychain entry. If it was selected, the first
    /// ready provider (or else the first enabled one) is selected instead.
    public func deleteCustomServer(id: UUID) async {
        guard let server = customServers.first(where: { $0.id == id }) else { return }
        providerConfigurations.removeAll { $0.id == id }
        try? await KeychainService.shared.delete(key: server.apiKeyReference)
        markProviderUnconfigured(id)
        setDefaultModel(nil, for: id)
        providerFactory.clearCache()
        if selectedProviderId == id {
            if let fallback = readyProviders.first ?? enabledProviders.first {
                // selectProvider applies the fallback's saved model and saves.
                selectProvider(fallback.id)
                return
            }
            selectedProviderId = nil
            selectedModelId = nil
            availableModels = []
        }
        saveConfigurations()
    }

    private func storeCustomServerKey(_ apiKey: String?, for server: CustomServerConfig) async throws {
        guard server.requiresAPIKey else {
            try? await KeychainService.shared.delete(key: server.apiKeyReference)
            markProviderUnconfigured(server.id)
            return
        }
        let trimmed = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty {
            try await KeychainService.shared.store(key: server.apiKeyReference, value: trimmed)
            markProviderConfigured(server.id)
        }
    }

    /// Stores an OpenRouter API key and marks the provider ready.
    public func saveOpenRouterAPIKey(_ key: String) async throws {
        guard let config = openRouterConfiguration else {
            throw ModelPickerError.providerMissing(ProviderType.openRouter.displayName)
        }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ModelPickerError.emptyAPIKey }
        try await KeychainService.shared.store(key: config.apiKeyReference, value: trimmed)
        markProviderConfigured(config.id)
        providerFactory.clearCache()
    }

    /// Free-only mode routes every OpenRouter request to the model's free variant,
    /// so it must be off to use a paid model.
    public func setOpenRouterFreeOnly(_ freeOnly: Bool) {
        guard var config = openRouterConfiguration, config.preferFreeModels != freeOnly else { return }
        config.preferFreeModels = freeOnly
        updateProviderConfiguration(.openRouter(config))
    }
}

public enum ModelPickerError: LocalizedError {
    case providerMissing(String)
    case emptyAPIKey

    public var errorDescription: String? {
        switch self {
        case .providerMissing(let name):
            return "\(name) is not set up in this app."
        case .emptyAPIKey:
            return "Paste your OpenRouter API key first."
        }
    }
}
