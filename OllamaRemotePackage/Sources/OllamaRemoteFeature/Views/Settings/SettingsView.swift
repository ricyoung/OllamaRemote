import SwiftUI
import SwiftData

public struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Query private var conversations: [Conversation]
    @State private var showClearConfirmation = false
    @AppStorage("diagnosticsUnlocked") private var diagnosticsUnlocked = false
    @State private var versionTapCount = 0
    @State private var showModelPicker = false
    @State private var showAddServer = false

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        List {
            Section {
                Button {
                    showModelPicker = true
                } label: {
                    Label("Choose a Model", systemImage: "cpu")
                }
            } footer: {
                Text("Apple Intelligence, models on this \(UIDevice.current.model), or free cloud models.")
            }
            .sheet(isPresented: $showModelPicker) {
                ModelPickerView()
            }

            Section {
                ForEach(appState.providerConfigurations) { config in
                    NavigationLink {
                        providerDestination(for: config)
                    } label: {
                        HStack {
                            Image(systemName: config.iconName)
                                .foregroundStyle(config.isEnabled ? .primary : .secondary)
                            Text(config.displayName)
                            Spacer()
                            if !config.isEnabled {
                                Text("Disabled")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Button {
                    showAddServer = true
                } label: {
                    Label("Add Server…", systemImage: "plus.circle")
                }
                .accessibilityIdentifier("addServerButton")
            } header: {
                Text("Providers")
            } footer: {
                Text("Add LM Studio, llama.cpp, vLLM, a hosted service like Groq, or your own OpenAI-compatible server.")
            }
            .sheet(isPresented: $showAddServer) {
                AddServerView()
            }

            Section {
                Toggle("Auto-Save Conversations", isOn: Binding(
                    get: { appState.autoSaveChats },
                    set: { appState.setAutoSaveChats($0) }
                ))

                HStack {
                    Text("Auto-Delete After")
                    Spacer()
                    Menu {
                        Button("Never") { appState.setAutoDeleteDays(0) }
                        Button("7 Days") { appState.setAutoDeleteDays(7) }
                        Button("14 Days") { appState.setAutoDeleteDays(14) }
                        Button("30 Days") { appState.setAutoDeleteDays(30) }
                        Button("60 Days") { appState.setAutoDeleteDays(60) }
                        Button("90 Days") { appState.setAutoDeleteDays(90) }
                    } label: {
                        HStack(spacing: 4) {
                            Text(autoDeleteLabel)
                                .foregroundStyle(.primary)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Chat History")
            } footer: {
                Text(autoDeleteFooter)
            }

            Section {
                HStack {
                    Text("Text Size")
                    Spacer()
                    HStack(spacing: 0) {
                        ForEach(-2...2, id: \.self) { offset in
                            Button {
                                appState.setFontSizeOffset(offset)
                            } label: {
                                Text(offsetLabel(offset))
                                    .font(.system(size: 14, weight: offset == appState.fontSizeOffset ? .bold : .regular))
                                    .frame(width: 44, height: 36)
                                    .background(offset == appState.fontSizeOffset ? Color.accentColor : Color.clear)
                                    .foregroundStyle(offset == appState.fontSizeOffset ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .background(Color(.systemGray5))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Toggle("Keep Screen On", isOn: Binding(
                    get: { appState.keepScreenOn },
                    set: { appState.setKeepScreenOn($0) }
                ))
                .accessibilityHint("Prevents the screen from dimming or locking while the app is open")
            } header: {
                Text("Display")
            } footer: {
                Text("Text size adjusts chat message text. The screen always stays on while a response is generating; turn on Keep Screen On to keep it awake whenever the app is open.")
            }

            Section {
                TextField(
                    "e.g. You are a concise assistant. Answer in English.",
                    text: Binding(
                        get: { appState.systemPrompt },
                        set: { appState.setSystemPrompt($0) }
                    ),
                    axis: .vertical
                )
                .lineLimit(3...8)
                .accessibilityLabel("System Prompt")
                .accessibilityIdentifier("systemPromptField")
            } header: {
                Text("System Prompt")
            } footer: {
                Text("Sent with every message to all providers. Leave empty to use each model's default behavior.")
            }

            Section {
                Toggle("Haptic Feedback", isOn: Binding(
                    get: { appState.hapticsEnabled },
                    set: { appState.setHapticsEnabled($0) }
                ))

                Toggle("Show Follow-Up Questions", isOn: Binding(
                    get: { appState.showFollowUpQuestions },
                    set: { appState.setShowFollowUpQuestions($0) }
                ))
            } header: {
                Text("Feedback")
            } footer: {
                Text("Haptics provide tactile feedback. Follow-up questions suggest related queries after each response.")
            }

            Section {
                Button(role: .destructive) {
                    showClearConfirmation = true
                } label: {
                    HStack {
                        Text("Clear All Conversations")
                        Spacer()
                        Text("\(conversations.count)")
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(conversations.isEmpty)
            }

            // Stats sit below setup and preferences: getting a model working
            // matters more than the streak (design review).
            Section {
                NavigationLink {
                    StatsView()
                } label: {
                    HStack {
                        Image(systemName: "chart.bar.fill")
                            .font(.title2)
                            .foregroundStyle(.orange.gradient)
                            .frame(width: 32)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your Stats")
                                .font(.headline)
                            Text("\(StatsService.shared.currentStreak) day streak")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Image(systemName: "flame.fill")
                            .foregroundStyle(.orange)
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("Support") {
                Link(destination: URL(string: "https://github.com/ricyoung/OllamaRemote/blob/main/HELP.md")!) {
                    Label {
                        Text("Help & Setup Guide")
                    } icon: {
                        Image(systemName: "questionmark.circle")
                            .foregroundStyle(.blue)
                    }
                }

                Link(destination: URL(string: "https://github.com/ricyoung/OllamaRemote/issues/new?template=bug_report.md")!) {
                    Label {
                        Text("Report a Bug")
                    } icon: {
                        Image(systemName: "ladybug")
                            .foregroundStyle(.red)
                    }
                }

                Link(destination: URL(string: "https://github.com/ricyoung/OllamaRemote/issues/new?template=feature_request.md")!) {
                    Label {
                        Text("Request a Feature")
                    } icon: {
                        Image(systemName: "lightbulb")
                            .foregroundStyle(.yellow)
                    }
                }

                Link(destination: URL(string: "https://github.com/ricyoung/OllamaRemote/discussions")!) {
                    Label {
                        Text("Community Discussions")
                    } icon: {
                        Image(systemName: "bubble.left.and.bubble.right")
                            .foregroundStyle(.blue)
                    }
                }

                Link(destination: URL(string: "https://github.com/ricyoung/OllamaRemote/blob/main/PRIVACY_POLICY.md")!) {
                    Label {
                        Text("Privacy Policy")
                    } icon: {
                        Image(systemName: "hand.raised")
                            .foregroundStyle(.purple)
                    }
                }
            }

            Section("About") {
                HStack {
                    Text("Version")
                    Spacer()
                    Text(appVersion)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    versionTapCount += 1
                    if versionTapCount >= 5 {
                        diagnosticsUnlocked = true
                    }
                }

                Link(destination: URL(string: "https://github.com/ricyoung/OllamaRemote")!) {
                    HStack {
                        Text("Source Code")
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                            .foregroundStyle(.secondary)
                    }
                }

                Link(destination: URL(string: "https://deepneuro.ai/richard")!) {
                    HStack {
                        Text("Developed by Richard Young")
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if diagnosticsUnlocked {
                Section {
                    NavigationLink {
                        DiagnosticsView()
                    } label: {
                        HStack {
                            Text("Export Debug Diagnostics")
                            Spacer()
                            Image(systemName: "wrench.and.screwdriver")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Diagnostics")
                } footer: {
                    Text("Diagnostics are kept locally on device. Exported reports redact tokens and API keys.")
                }
            }

            Section("LLM Providers") {
                acknowledgementLink(
                    name: "Ollama",
                    description: "Local LLM inference engine",
                    url: "https://ollama.com"
                )

                acknowledgementLink(
                    name: "OpenRouter",
                    description: "Unified API for LLMs",
                    url: "https://openrouter.ai"
                )

                acknowledgementLink(
                    name: "OpenClaw",
                    description: "Agent gateway with OpenAI-compatible API",
                    url: "https://docs.openclaw.ai"
                )
            }

            Section("On-Device Inference") {
                acknowledgementLink(
                    name: "Foundation Models",
                    description: "Apple Intelligence language model",
                    url: "https://developer.apple.com/documentation/foundationmodels"
                )

                acknowledgementLink(
                    name: "MLX Swift",
                    description: "Apple's ML framework for Swift",
                    url: "https://github.com/ml-explore/mlx-swift"
                )

                acknowledgementLink(
                    name: "Core ML",
                    description: "Apple's on-device machine learning",
                    url: "https://developer.apple.com/documentation/coreml"
                )

                acknowledgementLink(
                    name: "Metal",
                    description: "Apple's GPU acceleration framework",
                    url: "https://developer.apple.com/metal/"
                )
            }

            Section("Open Source Models") {
                acknowledgementLink(
                    name: "OpenELM",
                    description: "Apple's efficient language models",
                    url: "https://github.com/apple/corenet"
                )

                acknowledgementLink(
                    name: "Qwen",
                    description: "Alibaba's multilingual models",
                    url: "https://github.com/QwenLM/Qwen"
                )

                acknowledgementLink(
                    name: "SmolLM",
                    description: "Hugging Face's compact models",
                    url: "https://huggingface.co/HuggingFaceTB/SmolLM-135M"
                )

                acknowledgementLink(
                    name: "TinyLlama",
                    description: "Compact 1.1B parameter model",
                    url: "https://github.com/jzhang38/TinyLlama"
                )
            }

            Section {
                acknowledgementLink(
                    name: "MarkdownView",
                    description: "Markdown rendering for SwiftUI",
                    url: "https://github.com/LiYanan2004/MarkdownView"
                )

                acknowledgementLink(
                    name: "Highlightr",
                    description: "Code syntax highlighting",
                    url: "https://github.com/raspu/Highlightr"
                )

                acknowledgementLink(
                    name: "swift-markdown",
                    description: "Apple's Markdown parser",
                    url: "https://github.com/apple/swift-markdown"
                )
            } header: {
                Text("Libraries")
            } footer: {
                Text("OllamaRemote is built with amazing open source software. Thank you to all contributors!")
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog(
            "Clear All Conversations",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete All", role: .destructive) {
                clearAllConversations()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently delete all \(conversations.count) conversations. This action cannot be undone.")
        }
    }

    private func clearAllConversations() {
        appState.selectedConversation = nil
        appState.conversationSessions.removeAllSessions()
        for conversation in conversations {
            modelContext.delete(conversation)
        }
    }

    private func offsetLabel(_ offset: Int) -> String {
        switch offset {
        case -2: return "A⁻²"
        case -1: return "A⁻¹"
        case 0: return "A"
        case 1: return "A⁺¹"
        case 2: return "A⁺²"
        default: return "A"
        }
    }

    /// Custom servers open their own form; built-in providers their settings.
    @ViewBuilder
    private func providerDestination(for config: AnyProviderConfiguration) -> some View {
        if case .custom(let server) = config {
            ServerFormView(mode: .edit(server), draft: .from(server: server))
        } else {
            ProviderSettingsView(configuration: config)
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        guard let build = info?["CFBundleVersion"] as? String else { return version }
        return "\(version) (\(build))"
    }

    private var autoDeleteLabel: String {
        switch appState.autoDeleteDays {
        case 0: return "Never"
        case 1: return "1 Day"
        default: return "\(appState.autoDeleteDays) Days"
        }
    }

    private var autoDeleteFooter: String {
        if appState.autoDeleteDays == 0 {
            return "Conversations will be kept indefinitely."
        } else {
            return "Conversations older than \(appState.autoDeleteDays) days will be automatically deleted. Model Duel questions and answers are removed too, but your scores stay."
        }
    }

    @ViewBuilder
    private func acknowledgementLink(name: String, description: String, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.body)
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.up.right.square")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
