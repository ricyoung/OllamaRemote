import Foundation

/// What the user is typing into the server form, before it becomes a
/// `CustomServerConfig`. Every quick-connect path fills one in.
public struct ServerDraft: Equatable, Sendable {
    public var name = ""
    public var urlText = ""
    /// A new key to store. Empty keeps the stored key when editing.
    public var apiKey = ""
    public var requiresAPIKey = false
    public var presetID: String?
    public var discoveredKind: String?
    public var authHeaderName = CustomServerConfig.defaultAuthHeaderName
    public var useBearerPrefix = true

    public init() {}

    public static func from(preset: ServerPreset) -> ServerDraft {
        var draft = ServerDraft()
        draft.name = preset.name
        draft.urlText = preset.baseURL.absoluteString
        draft.presetID = preset.id
        draft.requiresAPIKey = true
        return draft
    }

    public static func from(discovered server: DiscoveredServer) -> ServerDraft {
        var draft = ServerDraft()
        draft.name = "\(server.kind.displayName) on \(server.host)"
        draft.urlText = server.baseURL.absoluteString
        draft.discoveredKind = server.kind.displayName
        return draft
    }

    public static func from(server: CustomServerConfig) -> ServerDraft {
        var draft = ServerDraft()
        draft.name = server.displayName
        draft.urlText = server.baseURL.absoluteString
        draft.requiresAPIKey = server.requiresAPIKey
        draft.presetID = server.presetID
        draft.discoveredKind = server.discoveredKind
        draft.authHeaderName = server.authHeaderName
        draft.useBearerPrefix = server.authPrefix == CustomServerConfig.defaultAuthPrefix
        return draft
    }

    /// True when the server needs a key and there is neither a typed one nor
    /// a stored one to use, so testing would only end in "rejected".
    public func needsKeyBeforeTesting(hasStoredKey: Bool) -> Bool {
        requiresAPIKey && trimmedAPIKey.isEmpty && !hasStoredKey
    }

    /// A stored key may be sent only to the server it was saved for: the same
    /// scheme, host and port. Editing the address means typing the key again.
    public static func mayReuseStoredKey(from original: URL, to new: URL) -> Bool {
        original.scheme?.lowercased() == new.scheme?.lowercased()
            && original.host()?.lowercased() == new.host()?.lowercased()
            && original.port == new.port
    }

    public var trimmedAPIKey: String {
        apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Builds the config. Typing a key marks the server as needing one; an
    /// empty name falls back to the server's host.
    public func makeConfig(id: UUID = UUID(), isEnabled: Bool = true) throws(ServerURLError) -> CustomServerConfig {
        let url = try CustomServerConfig.normalizedBaseURL(from: urlText)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let header = authHeaderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return CustomServerConfig(
            id: id,
            displayName: trimmedName.isEmpty ? (url.host() ?? "Custom Server") : trimmedName,
            isEnabled: isEnabled,
            baseURL: url,
            presetID: presetID,
            discoveredKind: discoveredKind,
            requiresAPIKey: requiresAPIKey || !trimmedAPIKey.isEmpty,
            authHeaderName: header.isEmpty ? CustomServerConfig.defaultAuthHeaderName : header,
            authPrefix: useBearerPrefix ? CustomServerConfig.defaultAuthPrefix : ""
        )
    }
}
