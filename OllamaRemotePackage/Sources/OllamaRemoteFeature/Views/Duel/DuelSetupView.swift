import SwiftUI

/// Where a duel starts: the question, the two models and the blind switch.
struct DuelSetupView: View {
    @Bindable var session: DuelSession
    @Environment(AppState.self) private var appState
    @State private var catalog: CatalogState = .loading
    @State private var contenders: [DuelContender?] = [nil, nil]
    @State private var pickingSlot: Slot?
    @State private var showConnect = false

    private enum CatalogState {
        case loading
        case loaded([LLMModel])
        case failed(String)
    }

    private struct Slot: Identifiable {
        let id: Int
    }

    var body: some View {
        Form {
            Section("Question") {
                TextField("Ask both models something", text: $session.question, axis: .vertical)
                    .lineLimit(2...6)
                    .accessibilityIdentifier("duelQuestion")
            }

            Section {
                contenderRow(0)
                contenderRow(1)
                if case .failed(let message) = catalog {
                    Text("Could not load OpenRouter models: \(message)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Try Again") {
                        Task { await loadCatalog() }
                    }
                }
                if needsOpenRouter && !appState.isOpenRouterConnected {
                    Button("Connect OpenRouter", systemImage: "link") { showConnect = true }
                }
            } header: {
                Text("Models")
            } footer: {
                Text(modelsFooter)
            }

            Section {
                Toggle("Blind", isOn: $session.isBlind)
            } footer: {
                Text(session.isBlind
                     ? "Names and speed stay hidden until you vote."
                     : "Names show from the start and both answers appear live.")
            }

            Section {
                Button(action: start) {
                    Text("Start Duel")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canStart)
                .accessibilityIdentifier("startDuel")
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .sheet(item: $pickingSlot) { slot in
            ModelBrowserView(
                models: choices(excluding: contenders[1 - slot.id]),
                selectedID: contenders[slot.id]?.modelID,
                showsFreeFilter: true
            ) { model in
                guard let model else { return }
                contenders[slot.id] = DuelContender(model)
                SettingsStore.shared.saveDuelContenders(contenders.compactMap { $0 })
            }
        }
        .sheet(isPresented: $showConnect) {
            AddServerView()
        }
        .task { await loadCatalog() }
    }

    private func contenderRow(_ slot: Int) -> some View {
        Button {
            pickingSlot = Slot(id: slot)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(contenders[slot]?.name ?? "Choose a model")
                        .foregroundStyle(.primary)
                    if let contender = contenders[slot] {
                        Text(contender.provider == .appleIntelligence
                             ? "On this device"
                             : contender.isFree ? "OpenRouter · Free" : "OpenRouter · Paid")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .tint(Color.primary)
        .accessibilityHint("Changes this model")
    }

    // MARK: - State

    private var chosen: [DuelContender] { contenders.compactMap { $0 } }

    private var needsOpenRouter: Bool {
        chosen.contains { $0.provider == .openRouter }
    }

    private var canStart: Bool {
        !session.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && chosen.count == 2
            && chosen[0] != chosen[1]
            && (!needsOpenRouter || appState.isOpenRouterConnected)
    }

    private var modelsFooter: String {
        var lines: [String] = []
        if needsOpenRouter {
            lines.append("Your question is sent to OpenRouter and the company hosting the model.")
        }
        if chosen.contains(where: { !$0.isFree }) {
            lines.append("Paid models are billed to your OpenRouter account.")
        }
        if let reason = AppleIntelligenceProvider.unavailabilityReason {
            lines.append(reason)
        }
        return lines.joined(separator: " ")
    }

    private func choices(excluding other: DuelContender?) -> [LLMModel] {
        var models: [LLMModel] = []
        if AppleIntelligenceProvider.isAvailable {
            let apple = DuelContender.appleIntelligence
            models.append(LLMModel(id: apple.modelID, name: apple.name, provider: apple.provider, isFree: true))
        }
        if case .loaded(let cloud) = catalog {
            models += cloud
        }
        return models.filter { DuelContender($0) != other }
    }

    // MARK: - Actions

    private func loadCatalog() async {
        restoreContenders()
        catalog = .loading
        do {
            let picks = try await OpenRouterProvider.publicCatalog()
            catalog = .loaded(picks.map { pick in
                LLMModel(id: pick.id, name: pick.name, provider: .openRouter, isFree: pick.isFree)
            })
            let free = ModelRecommendations.freeChatModels(from: picks).map {
                DuelContender(provider: .openRouter, modelID: $0.id, name: $0.name, isFree: true)
            }
            for slot in contenders.indices where contenders[slot] == nil {
                contenders[slot] = free.first { !chosen.contains($0) }
            }
        } catch is CancellationError {
            // The screen closed.
        } catch let error as URLError where error.code == .cancelled {
            // Same, surfaced by URLSession.
        } catch {
            catalog = .failed(error.localizedDescription)
        }
    }

    /// The last pair used, or Apple's model against whatever loads first.
    private func restoreContenders() {
        guard chosen.isEmpty else { return }
        let saved = SettingsStore.shared.loadDuelContenders().filter {
            $0.provider != .appleIntelligence || AppleIntelligenceProvider.isAvailable
        }
        if saved.count == 2 {
            contenders = [saved[0], saved[1]]
        } else if AppleIntelligenceProvider.isAvailable {
            contenders[0] = .appleIntelligence
        }
    }

    private func start() {
        guard canStart else { return }
        session.start(chosen[0], against: chosen[1]) { contender in
            try appState.duelProvider(for: contender)
        }
    }
}
