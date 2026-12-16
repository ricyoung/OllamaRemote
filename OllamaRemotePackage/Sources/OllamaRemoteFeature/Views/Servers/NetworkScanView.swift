import SwiftUI

/// "Find on My Network": lists AI servers on the same Wi-Fi as they answer.
struct NetworkScanView: View {
    private enum ScanState: Equatable {
        case scanning
        case finished
        case noWiFi
    }

    var onFinished: () -> Void

    @Environment(AppState.self) private var appState
    @State private var state: ScanState = .scanning
    @State private var found: [DiscoveredServer] = []

    var body: some View {
        List {
            Section {
                switch state {
                case .scanning:
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Looking for Ollama, LM Studio, llama.cpp, vLLM and Jan…")
                            .foregroundStyle(.secondary)
                    }
                case .noWiFi:
                    Label("Connect to Wi-Fi to search your network.", systemImage: "wifi.slash")
                        .foregroundStyle(.secondary)
                case .finished where found.isEmpty:
                    Text("No servers found. Servers on other ports or networks can be added by address.")
                        .foregroundStyle(.secondary)
                case .finished:
                    EmptyView()
                }
            }

            if !found.isEmpty {
                Section("Found") {
                    ForEach(found) { server in
                        row(for: server)
                    }
                }
            }
        }
        .navigationTitle("Find on My Network")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if state != .scanning {
                Button("Search Again") {
                    Task { await scan() }
                }
            }
        }
        .task { await scan() }
    }

    @ViewBuilder
    private func row(for server: DiscoveredServer) -> some View {
        let title = "\(server.kind.displayName) on \(server.host)"
        let subtitle = server.modelCount == 1 ? "1 model" : "\(server.modelCount) models"
        if server.kind == .ollama {
            // Ollama already has its own provider; point that at this server
            // rather than adding a duplicate.
            Button {
                useForLocalOllama(server)
            } label: {
                LabeledContent(title, value: subtitle)
            }
            .accessibilityHint("Uses this server for Local Ollama")
        } else {
            NavigationLink {
                ServerFormView(mode: .add, draft: .from(discovered: server), onFinished: onFinished)
            } label: {
                LabeledContent(title, value: subtitle)
            }
        }
    }

    private func scan() async {
        found = []
        guard let address = LocalNetworkScanner.wifiIPv4Address() else {
            state = .noWiFi
            return
        }
        state = .scanning
        for await server in LocalNetworkScanner.scan(around: address) where !found.contains(server) {
            found.append(server)
        }
        state = .finished
    }

    private func useForLocalOllama(_ server: DiscoveredServer) {
        guard let local = appState.providerConfigurations.first(where: { $0.type == .localOllama }),
              case .local(var config) = local else { return }
        config.host = server.host
        config.port = server.kind.port
        config.isEnabled = true
        appState.updateProviderConfiguration(.local(config))
        appState.selectProvider(config.id)
        onFinished()
    }
}
