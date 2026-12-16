import Foundation

/// A hosted OpenAI-compatible service with its address filled in. These
/// services don't offer sign-in to third-party apps, so the key is pasted.
public struct ServerPreset: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let baseURL: URL
    /// Where the user creates an API key.
    public let keyPageURL: URL
    /// How the service's keys start, used for a gentle "doesn't look right" hint.
    public let keyPrefix: String?
    /// SF Symbol (no brand logos).
    public let symbol: String

    /// True when the key matches the service's usual prefix, or it has none.
    public func keyLooksValid(_ key: String) -> Bool {
        guard let keyPrefix else { return true }
        return key.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(keyPrefix)
    }

    public static let all: [ServerPreset] = [
        preset("openai", "OpenAI", "https://api.openai.com/v1", "https://platform.openai.com/api-keys", "sk-", "sparkles"),
        preset("groq", "Groq", "https://api.groq.com/openai/v1", "https://console.groq.com/keys", "gsk_", "bolt"),
        preset("together", "Together", "https://api.together.xyz/v1", "https://api.together.ai/settings/api-keys", nil, "person.3"),
        preset("deepseek", "DeepSeek", "https://api.deepseek.com/v1", "https://platform.deepseek.com/api_keys", "sk-", "water.waves"),
        preset("mistral", "Mistral", "https://api.mistral.ai/v1", "https://console.mistral.ai/api-keys", nil, "wind"),
        preset("fireworks", "Fireworks", "https://api.fireworks.ai/inference/v1", "https://fireworks.ai/account/api-keys", "fw_", "flame"),
    ]

    public static func preset(withID id: String?) -> ServerPreset? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }

    private static func preset(
        _ id: String, _ name: String, _ base: String, _ keyPage: String, _ prefix: String?, _ symbol: String
    ) -> ServerPreset {
        ServerPreset(
            id: id,
            name: name,
            baseURL: URL(string: base)!,
            keyPageURL: URL(string: keyPage)!,
            keyPrefix: prefix,
            symbol: symbol
        )
    }
}
