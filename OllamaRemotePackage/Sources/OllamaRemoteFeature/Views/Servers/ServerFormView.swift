import SwiftUI

/// Add or edit a custom server. Every quick-connect path ends here: the form
/// tests `GET /models` and only saves a server that answers (or that the user
/// chooses to save anyway when it has no model list).
struct ServerFormView: View {
    enum Mode: Equatable {
        case add
        case edit(CustomServerConfig)
    }

    private enum Phase: Equatable {
        case idle
        case testing
        case result(ServerTestResult)
        case error(String)
    }

    let mode: Mode
    /// Called after a save or delete; nil pops this view instead (Settings).
    var onFinished: (() -> Void)?

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var draft: ServerDraft
    @State private var phase: Phase = .idle
    @State private var pendingConfig: CustomServerConfig?
    @State private var showDeleteConfirmation = false
    @State private var isEnabled: Bool

    init(mode: Mode, draft: ServerDraft, onFinished: (() -> Void)? = nil) {
        self.mode = mode
        self.onFinished = onFinished
        _draft = State(initialValue: draft)
        if case .edit(let server) = mode {
            _isEnabled = State(initialValue: server.isEnabled)
        } else {
            _isEnabled = State(initialValue: true)
        }
    }

    /// True while editing a server whose key is stored and still wanted.
    private var keepsStoredKey: Bool {
        editing?.requiresAPIKey == true && draft.requiresAPIKey
    }

    private var editing: CustomServerConfig? {
        if case .edit(let server) = mode { return server }
        return nil
    }

    private var preset: ServerPreset? {
        ServerPreset.preset(withID: draft.presetID)
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $draft.name, prompt: Text("e.g. Mac Studio LM Studio"))
                if editing != nil {
                    Toggle("Enabled", isOn: $isEnabled)
                }
                TextField("Address", text: $draft.urlText, prompt: Text("192.168.1.20:1234 or https://…"))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("serverAddressField")
            } header: {
                Text("Server")
            } footer: {
                Text("Plain http works for IP addresses, .local names and single-word names like localhost. Other addresses need https.")
            }

            apiKeySection

            Section {
                DisclosureGroup("Advanced") {
                    TextField("Header", text: $draft.authHeaderName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("Send as \u{201C}Bearer <key>\u{201D}", isOn: $draft.useBearerPrefix)
                }
            } footer: {
                Text("Most servers want the key as \u{201C}Authorization: Bearer <key>\u{201D}. Change this only if yours uses a different header, such as X-API-Key.")
            }

            Section {
                Button {
                    Task { await testAndSave() }
                } label: {
                    HStack {
                        Text(editing == nil ? "Test & Add Server" : "Test & Save")
                        Spacer()
                        if phase == .testing {
                            ProgressView()
                        }
                    }
                }
                .disabled(phase == .testing || draft.urlText.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("testAndSaveButton")

                switch phase {
                case .result(let result):
                    Label(result.message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    if result == .noModelsEndpoint, let pendingConfig {
                        Button("Save Anyway") {
                            Task { await save(pendingConfig) }
                        }
                    }
                case .error(let message):
                    Label(message, systemImage: "xmark.octagon")
                        .foregroundStyle(.red)
                case .idle, .testing:
                    EmptyView()
                }
            }

            if editing != nil {
                Section {
                    Button("Delete Server", role: .destructive) {
                        showDeleteConfirmation = true
                    }
                }
            }
        }
        .navigationTitle(editing?.displayName ?? (preset?.name ?? "Add a Server"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Delete this server?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                Task { await deleteServer() }
            }
        } message: {
            Text("Its saved API key is removed too.")
        }
    }

    @ViewBuilder
    private var apiKeySection: some View {
        Section {
            SecureField(
                keepsStoredKey ? "Saved — leave blank to keep" : "API key",
                text: $draft.apiKey
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier("serverAPIKeyField")

            // PasteButton reads the clipboard without the paste-permission alert.
            PasteButton(payloadType: String.self) { strings in
                guard let first = strings.first else { return }
                Task { @MainActor in
                    draft.apiKey = first.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }

            if let preset {
                Button("Get a \(preset.name) Key", systemImage: "key") {
                    openURL(preset.keyPageURL)
                }
            }

            if keepsStoredKey {
                Button("Remove Saved Key", role: .destructive) {
                    draft.apiKey = ""
                    draft.requiresAPIKey = false
                }
            }
        } header: {
            Text("API Key")
        } footer: {
            Text(keyFooter)
        }
    }

    private var keyFooter: String {
        if editing?.requiresAPIKey == true, !draft.requiresAPIKey, draft.trimmedAPIKey.isEmpty {
            return "The saved key will be removed when you save."
        }
        if let preset, !draft.trimmedAPIKey.isEmpty, !preset.keyLooksValid(draft.trimmedAPIKey) {
            return "This doesn't look like a \(preset.name) key. It will still be saved."
        }
        if preset != nil {
            return "Tap Get a Key, copy the key, then come back and tap Paste."
        }
        return "Leave empty for servers on your own network that don't need a key."
    }

    // MARK: - Actions

    private func testAndSave() async {
        let config: CustomServerConfig
        do {
            config = try draft.makeConfig(id: editing?.id ?? UUID(), isEnabled: isEnabled)
        } catch {
            phase = .error(error.errorDescription ?? "Check the address.")
            return
        }

        let key = await keyForTest(config)
        if draft.needsKeyBeforeTesting(hasStoredKey: key != nil) {
            phase = .error(
                editing?.requiresAPIKey == true
                    ? "Enter the API key again for the new address."
                    : "Paste your API key first."
            )
            return
        }

        phase = .testing
        var headers: [String: String] = [:]
        if config.requiresAPIKey, let key {
            headers[config.authHeaderName] = config.authPrefix + key
        }
        let result = await ServerConnectionTester().test(baseURL: config.baseURL, headers: headers)

        if case .ok = result {
            await save(config)
        } else {
            pendingConfig = config
            phase = .result(result)
        }
    }

    /// The typed key, or the stored one when editing with the field blank. A
    /// stored key is only sent back to the address it was saved for.
    private func keyForTest(_ config: CustomServerConfig) async -> String? {
        if !draft.trimmedAPIKey.isEmpty {
            return draft.trimmedAPIKey
        }
        guard keepsStoredKey, let editing,
              ServerDraft.mayReuseStoredKey(from: editing.baseURL, to: config.baseURL) else {
            return nil
        }
        let stored = try? await KeychainService.shared.retrieve(key: config.apiKeyReference)
        return stored ?? nil
    }

    private func save(_ config: CustomServerConfig) async {
        do {
            if editing == nil {
                try await appState.addCustomServer(config, apiKey: draft.trimmedAPIKey)
            } else {
                try await appState.updateCustomServer(config, apiKey: draft.trimmedAPIKey)
            }
            finish()
        } catch {
            phase = .error("Couldn't save: \(error.localizedDescription)")
        }
    }

    private func deleteServer() async {
        guard let editing else { return }
        await appState.deleteCustomServer(id: editing.id)
        finish()
    }

    private func finish() {
        if let onFinished {
            onFinished()
        } else {
            dismiss()
        }
    }
}
