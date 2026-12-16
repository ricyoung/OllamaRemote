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
    /// Bumped by "Search Again". A scan runs once per token, so coming back
    /// from a server's form keeps the list instead of starting over.
    @State private var scanToken = 0
    @State private var completedToken: Int?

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
                    Text("No servers found. If iOS just asked to find devices on your local network, allow it and tap Search Again. Servers on other ports or networks can be added by address.")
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
                    found = []
                    scanToken += 1
                }
            }
        }
        // Tied to the view: leaving the screen stops the scan.
        .task(id: scanToken) { await scan(token: scanToken) }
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

    private func scan(token: Int) async {
        guard completedToken != token else { return }
        guard let address = LocalNetworkScanner.wifiIPv4Address() else {
            state = .noWiFi
            completedToken = token
            return
        }
        state = .scanning
        for await server in LocalNetworkScanner.scan(around: address) where !found.contains(server) {
            found.append(server)
        }
        // Interrupted (the user opened a server): finish the scan on return,
        // keeping what was already found.
        guard !Task.isCancelled else { return }
        state = .finished
        completedToken = token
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
