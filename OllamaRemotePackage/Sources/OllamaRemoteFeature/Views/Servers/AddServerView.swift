import SwiftUI

/// "Add a Server": the ways to connect, from fewest taps to most.
struct AddServerView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Connect any OpenAI-compatible server: LM Studio, llama.cpp, vLLM, Jan, a hosted service, or your own.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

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
}
