import Foundation

public enum ProviderType: String, Codable, CaseIterable, Identifiable, Sendable {
    case localOllama = "local"
    case ollamaCloud = "cloud"
    case openRouter = "openrouter"
    case openClaw = "openclaw"
    case onDevice = "ondevice"
    case appleIntelligence = "apple_intelligence"
    case customServer = "custom"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .localOllama: "Local Ollama"
        case .ollamaCloud: "Ollama Cloud"
        case .openRouter: "OpenRouter"
        case .openClaw: "OpenClaw"
        case .onDevice: "On-Device (MLX)"
        case .appleIntelligence: "Apple Intelligence"
        case .customServer: "Custom Server"
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        // A custom server says per server whether it needs a key.
        case .localOllama, .onDevice, .appleIntelligence, .customServer: false
        case .ollamaCloud, .openRouter, .openClaw: true
        }
    }

    public var iconName: String {
        switch self {
        case .localOllama: "server.rack"
        case .ollamaCloud: "cloud"
        case .openRouter: "network"
        case .openClaw: "pawprint"
        case .onDevice: "cpu"
        case .appleIntelligence: "apple.intelligence"
        case .customServer: "server.rack"
        }
    }
}
