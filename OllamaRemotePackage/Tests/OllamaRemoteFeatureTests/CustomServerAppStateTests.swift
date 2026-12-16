import Foundation
import Testing
@testable import OllamaRemoteFeature

/// App-level wiring for custom servers. Runs on the Mac (needs the full app module).
@Suite("Custom Servers in AppState", .serialized)
@MainActor
struct CustomServerAppStateTests {

    private func makeState() -> (AppState, UserDefaults) {
        let suite = "custom-servers-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (AppState(settingsStore: SettingsStore(defaults: defaults)), defaults)
    }

    private func server(_ name: String) -> CustomServerConfig {
        CustomServerConfig(displayName: name, baseURL: URL(string: "http://10.0.0.9:1234/v1")!)
    }

    @Test("Added servers are saved apart from built-in providers and reload")
    func addAndReload() async throws {
        let (state, defaults) = makeState()
        try await state.addCustomServer(server("LM Studio"), apiKey: nil)

        #expect(state.customServers.map(\.displayName) == ["LM Studio"])
        #expect(state.activeProvider?.type == .customServer)

        let reloaded = AppState(settingsStore: SettingsStore(defaults: defaults))
        #expect(reloaded.customServers.map(\.displayName) == ["LM Studio"])
        // The built-in list never contains a custom entry.
        let builtIns = SettingsStore(defaults: defaults).loadProviderConfigurations()
        #expect(!builtIns.contains { $0.type == .customServer })
    }

    @Test("Deleting the selected server falls back to the first enabled provider")
    func deleteSelectedFallsBack() async throws {
        let (state, _) = makeState()
        let added = server("vLLM")
        try await state.addCustomServer(added, apiKey: nil)
        #expect(state.selectedProviderId == added.id)

        await state.deleteCustomServer(id: added.id)

        #expect(state.customServers.isEmpty)
        #expect(state.selectedProviderId != added.id)
        // Prefers a provider that is ready to chat over one that is merely enabled.
        #expect(state.selectedProviderId == (state.readyProviders.first ?? state.enabledProviders.first)?.id)
    }

    @Test("A server that needs no key is ready; one that needs a key is not until one is saved")
    func readiness() {
        let (state, _) = makeState()
        let open = server("Open")
        var locked = server("Locked")
        locked.requiresAPIKey = true
        #expect(state.isProviderConfigured(.custom(open)))
        #expect(!state.isProviderConfigured(.custom(locked)))
    }
}
