import Foundation

public protocol ProviderConfiguration: Codable, Identifiable, Sendable {
    var id: UUID { get }
    var type: ProviderType { get }
    var displayName: String { get set }
    var isEnabled: Bool { get set }
    var baseURL: URL { get }
}

public enum AnyProviderConfiguration: Codable, Identifiable, Sendable {
    case local(LocalOllamaConfig)
    case cloud(OllamaCloudConfig)
    case openRouter(OpenRouterConfig)
    case openClaw(OpenClawConfig)
    case onDevice(OnDeviceConfig)
    case appleIntelligence(AppleIntelligenceConfig)
    case custom(CustomServerConfig)

    public var id: UUID {
        switch self {
        case .local(let config): config.id
        case .cloud(let config): config.id
        case .openRouter(let config): config.id
        case .openClaw(let config): config.id
        case .onDevice(let config): config.id
        case .appleIntelligence(let config): config.id
        case .custom(let config): config.id
        }
    }

    public var type: ProviderType {
        switch self {
        case .local: .localOllama
        case .cloud: .ollamaCloud
        case .openRouter: .openRouter
        case .openClaw: .openClaw
        case .onDevice: .onDevice
        case .appleIntelligence: .appleIntelligence
        case .custom: .customServer
        }
    }

    public var displayName: String {
        switch self {
        case .local(let config): config.displayName
        case .cloud(let config): config.displayName
        case .openRouter(let config): config.displayName
        case .openClaw(let config): config.displayName
        case .onDevice(let config): config.displayName
        case .appleIntelligence(let config): config.displayName
        case .custom(let config): config.displayName
        }
    }

    public var isEnabled: Bool {
        switch self {
        case .local(let config): config.isEnabled
        case .cloud(let config): config.isEnabled
        case .openRouter(let config): config.isEnabled
        case .openClaw(let config): config.isEnabled
        case .onDevice(let config): config.isEnabled
        case .appleIntelligence(let config): config.isEnabled
        case .custom(let config): config.isEnabled
        }
    }

    public var baseURL: URL {
        switch self {
        case .local(let config): config.baseURL
        case .cloud(let config): config.baseURL
        case .openRouter(let config): config.baseURL
        case .openClaw(let config): config.baseURL
        case .onDevice(let config): config.baseURL
        case .appleIntelligence(let config): config.baseURL
        case .custom(let config): config.baseURL
        }
    }

    /// The icon to show: a custom server's preset symbol, otherwise the type's.
    public var iconName: String {
        if case .custom(let server) = self {
            return server.iconName
        }
        return type.iconName
    }

    /// A copy with `isEnabled` set.
    public func settingEnabled(_ enabled: Bool) -> AnyProviderConfiguration {
        switch self {
        case .local(var config): config.isEnabled = enabled; return .local(config)
        case .cloud(var config): config.isEnabled = enabled; return .cloud(config)
        case .openRouter(var config): config.isEnabled = enabled; return .openRouter(config)
        case .openClaw(var config): config.isEnabled = enabled; return .openClaw(config)
        case .onDevice(var config): config.isEnabled = enabled; return .onDevice(config)
        case .appleIntelligence(var config): config.isEnabled = enabled; return .appleIntelligence(config)
        case .custom(var config): config.isEnabled = enabled; return .custom(config)
        }
    }

    public var apiKeyReference: String? {
        switch self {
        case .local, .onDevice, .appleIntelligence: nil
        case .cloud(let config): config.apiKeyReference
        case .openRouter(let config): config.apiKeyReference
        case .openClaw(let config): config.apiKeyReference
        case .custom(let config): config.requiresAPIKey ? config.apiKeyReference : nil
        }
    }
}
