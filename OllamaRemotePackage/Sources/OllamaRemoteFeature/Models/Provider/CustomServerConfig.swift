import Foundation

/// A user-added OpenAI-compatible server (LM Studio, llama.cpp, vLLM, a hosted
/// service, an internal gateway). Stored under its own UserDefaults key, apart
/// from the built-in providers; its API key lives in the Keychain.
public struct CustomServerConfig: ProviderConfiguration, Codable, Hashable {
    public let id: UUID
    public var type: ProviderType { .customServer }
    public var displayName: String
    public var isEnabled: Bool
    public var baseURL: URL
    /// The `ServerPreset` it was created from, for its icon and key-page link.
    public var presetID: String?
    /// What "Find on my network" detected, e.g. "LM Studio".
    public var discoveredKind: String?
    public var requiresAPIKey: Bool
    /// Header that carries the key, normally "Authorization".
    public var authHeaderName: String
    /// Text before the key in that header: "Bearer " or "".
    public var authPrefix: String

    public var apiKeyReference: String { "custom.\(id.uuidString)" }

    /// The preset's symbol, or the generic server icon.
    public var iconName: String {
        ServerPreset.preset(withID: presetID)?.symbol ?? ProviderType.customServer.iconName
    }

    public static let defaultAuthHeaderName = "Authorization"
    public static let defaultAuthPrefix = "Bearer "

    public init(
        id: UUID = UUID(),
        displayName: String,
        isEnabled: Bool = true,
        baseURL: URL,
        presetID: String? = nil,
        discoveredKind: String? = nil,
        requiresAPIKey: Bool = false,
        authHeaderName: String = CustomServerConfig.defaultAuthHeaderName,
        authPrefix: String = CustomServerConfig.defaultAuthPrefix
    ) {
        self.id = id
        self.displayName = displayName
        self.isEnabled = isEnabled
        self.baseURL = baseURL
        self.presetID = presetID
        self.discoveredKind = discoveredKind
        self.requiresAPIKey = requiresAPIKey
        self.authHeaderName = authHeaderName
        self.authPrefix = authPrefix
    }

    private enum CodingKeys: String, CodingKey {
        case id, displayName, isEnabled, baseURL, presetID, discoveredKind
        case requiresAPIKey, authHeaderName, authPrefix
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        displayName = try container.decode(String.self, forKey: .displayName)
        isEnabled = try container.decode(Bool.self, forKey: .isEnabled)
        baseURL = try container.decode(URL.self, forKey: .baseURL)
        presetID = try container.decodeIfPresent(String.self, forKey: .presetID)
        discoveredKind = try container.decodeIfPresent(String.self, forKey: .discoveredKind)
        requiresAPIKey = try container.decodeIfPresent(Bool.self, forKey: .requiresAPIKey) ?? false
        authHeaderName = try container.decodeIfPresent(String.self, forKey: .authHeaderName)
            ?? Self.defaultAuthHeaderName
        authPrefix = try container.decodeIfPresent(String.self, forKey: .authPrefix)
            ?? Self.defaultAuthPrefix
    }

    // MARK: - Storage

    /// Decodes a stored list one entry at a time, skipping entries it can't
    /// read, so one bad or newer-format entry never loses the others.
    public static func decodeList(from data: Data) -> [CustomServerConfig] {
        decodeStored(data).servers
    }

    /// The readable servers, plus the raw JSON of entries this build can't
    /// read (for example from a newer version), so saving can keep them.
    public static func decodeStored(_ data: Data) -> (servers: [CustomServerConfig], unreadable: [Data]) {
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            return ([], [])
        }
        var servers: [CustomServerConfig] = []
        var unreadable: [Data] = []
        for entry in entries {
            guard let raw = try? JSONSerialization.data(withJSONObject: entry, options: [.fragmentsAllowed]) else {
                continue
            }
            if let server = try? JSONDecoder().decode(CustomServerConfig.self, from: raw) {
                servers.append(server)
            } else if entry is [String: Any] {
                // Keep objects from other versions; drop stray scalars.
                unreadable.append(raw)
            }
        }
        return (servers, unreadable)
    }

    /// Encodes `servers` followed by the untouched `unreadable` entries.
    public static func encodeStored(_ servers: [CustomServerConfig], unreadable: [Data]) -> Data? {
        var entries: [Any] = []
        for server in servers {
            guard let data = try? JSONEncoder().encode(server),
                  let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
            entries.append(object)
        }
        for raw in unreadable {
            if let object = try? JSONSerialization.jsonObject(with: raw) {
                entries.append(object)
            }
        }
        return try? JSONSerialization.data(withJSONObject: entries)
    }

    // MARK: - URL rules

    /// Turns what the user typed into the server's base URL.
    ///
    /// - Adds `http://` for IP addresses and `.local` names and `https://` for
    ///   everything else.
    /// - Refuses plain http to other names: iOS blocks it (App Transport Security).
    /// - Uses `/v1` when no path is given and drops a trailing slash.
    public static func normalizedBaseURL(from input: String) throws(ServerURLError) -> URL {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .empty }

        let hasScheme = trimmed.contains("://")
        guard var components = URLComponents(string: hasScheme ? trimmed : "placeholder://\(trimmed)"),
              let host = components.host, !host.isEmpty else {
            throw .invalid
        }

        let allowsHTTP = isLocalOrIPHost(host)
        if hasScheme {
            switch components.scheme?.lowercased() {
            case "https":
                break
            case "http":
                guard allowsHTTP else { throw .insecureHostname(host) }
            default:
                throw .invalid
            }
        } else {
            components.scheme = allowsHTTP ? "http" : "https"
        }

        if let port = components.port, !(1...65535).contains(port) {
            throw .invalid
        }

        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        components.path = path.isEmpty ? "/v1" : path

        guard let url = components.url else { throw .invalid }
        return url
    }

    /// True for IPv4 and IPv6 literals (including Tailscale 100.x), `.local`
    /// names, and single-word names such as `localhost` or a Tailscale MagicDNS
    /// short name: the hosts iOS lets the app reach over plain http
    /// (`NSAllowsLocalNetworking` covers unqualified names and `.local`).
    public static func isLocalOrIPHost(_ host: String) -> Bool {
        let bare = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
        guard !bare.isEmpty else { return false }
        if bare.hasSuffix(".local") || !bare.contains(".") {
            return true
        }
        var ipv4 = in_addr()
        var ipv6 = in6_addr()
        return inet_pton(AF_INET, bare, &ipv4) == 1 || inet_pton(AF_INET6, bare, &ipv6) == 1
    }
}

public enum ServerURLError: LocalizedError, Equatable, Sendable {
    case empty
    case invalid
    case insecureHostname(String)

    public var errorDescription: String? {
        switch self {
        case .empty:
            "Enter the server's address."
        case .invalid:
            "That doesn't look like a server address. Try something like 192.168.1.20:1234."
        case .insecureHostname(let host):
            "Use https:// for \(host). Plain http only works for IP addresses, .local names and single-word names like localhost."
        }
    }
}
