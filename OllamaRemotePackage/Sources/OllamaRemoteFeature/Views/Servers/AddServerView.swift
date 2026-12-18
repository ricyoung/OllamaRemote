import AuthenticationServices
import SwiftUI

/// "Add a Server": the ways to connect, from fewest taps to most.
struct AddServerView: View {
    private enum ConnectState: Equatable {
        case idle
        case connecting
        case failed(String)
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(AppState.self) private var appState
    @State private var openRouterState: ConnectState = .idle

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Connect any OpenAI-compatible server: LM Studio, llama.cpp, vLLM, Jan, a hosted service, or your own.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                openRouterSection

                Section {
                    NavigationLink {
                        NetworkScanView(onFinished: { dismiss() })
                    } label: {
                        Label("Find on My Network", systemImage: "wifi")
                    }
                    .accessibilityIdentifier("findOnNetwork")
                } footer: {
                    Text("Finds Ollama, LM Studio, llama.cpp, vLLM and Jan on this Wi-Fi network.")
                }

                Section("Services") {
                    ForEach(ServerPreset.all) { preset in
                        NavigationLink {
                            ServerFormView(mode: .add, draft: .from(preset: preset), onFinished: { dismiss() })
                        } label: {
                            Label(preset.name, systemImage: preset.symbol)
                        }
                    }
                }

                Section {
                    NavigationLink {
                        ServerFormView(mode: .add, draft: ServerDraft(), onFinished: { dismiss() })
                    } label: {
                        Label("Enter an Address", systemImage: "keyboard")
                    }
                    .accessibilityIdentifier("addServerManually")
                } footer: {
                    Text("For anything else, including servers on Tailscale or behind your company's VPN.")
                }
            }
            .navigationTitle("Add a Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    // MARK: - OpenRouter one-tap sign-in

    @ViewBuilder
    private var openRouterSection: some View {
        Section {
            Button {
                Task { await connectOpenRouter() }
            } label: {
                HStack {
                    Label("Connect OpenRouter", systemImage: "network")
                    Spacer()
                    if openRouterState == .connecting {
                        ProgressView()
                    }
                }
            }
            .disabled(openRouterState == .connecting)
            .accessibilityHint("Signs in to OpenRouter in a web sheet. No key to copy.")

            if case .failed(let message) = openRouterState {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                if let openRouter = appState.providerConfigurations.first(where: { $0.type == .openRouter }) {
                    NavigationLink("Or paste a key instead") {
                        ProviderSettingsView(configuration: openRouter)
                    }
                }
            }
        } header: {
            Text("One Tap")
        } footer: {
            Text("Sign in and approve. OpenRouter sends the app a key, with nothing to copy and paste.")
        }
    }

    private func connectOpenRouter() async {
        openRouterState = .connecting
        let verifier = PKCE.makeVerifier()
        do {
            let callback = try await webAuthenticationSession.authenticate(
                using: OpenRouterAuth.authorizationURL(challenge: PKCE.challenge(for: verifier)),
                callbackURLScheme: OpenRouterAuth.callbackScheme,
                preferredBrowserSession: .shared
            )
            guard let code = OpenRouterAuth.code(from: callback) else {
                throw OpenRouterAuth.AuthError.noCode
            }
            let key = try await OpenRouterAuth.exchange(code: code, verifier: verifier)
            try await appState.saveOpenRouterAPIKey(key)
            if let openRouter = appState.providerConfigurations.first(where: { $0.type == .openRouter }) {
                if !openRouter.isEnabled {
                    appState.updateProviderConfiguration(openRouter.settingEnabled(true))
                }
                appState.selectProvider(openRouter.id)
            }
            openRouterState = .idle
            dismiss()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            openRouterState = .idle
        } catch {
            openRouterState = .failed("Couldn't connect: \(error.localizedDescription)")
        }
    }
}
