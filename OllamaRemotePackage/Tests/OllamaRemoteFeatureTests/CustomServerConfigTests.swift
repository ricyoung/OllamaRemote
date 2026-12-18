import Foundation
import Testing
@testable import OllamaRemoteFeature

@Suite("Custom Server URL Rules")
struct CustomServerURLTests {

    @Test("Bare host:port on an IP gets http and /v1")
    func normalizesBareHostPort() throws {
        let url = try CustomServerConfig.normalizedBaseURL(from: "10.10.0.51:1234")
        #expect(url.absoluteString == "http://10.10.0.51:1234/v1")
    }

    @Test("A given path is kept")
    func keepsGivenPath() throws {
        let url = try CustomServerConfig.normalizedBaseURL(from: "http://10.0.0.5:8000/api/v1")
        #expect(url.absoluteString == "http://10.0.0.5:8000/api/v1")
    }

    @Test("A trailing slash is removed")
    func trailingSlashStripped() throws {
        let url = try CustomServerConfig.normalizedBaseURL(from: "https://api.groq.com/openai/v1/")
        #expect(url.absoluteString == "https://api.groq.com/openai/v1")
    }

    @Test("A named host defaults to https")
    func namedHostDefaultsToHTTPS() throws {
        let url = try CustomServerConfig.normalizedBaseURL(from: "ai.example.com")
        #expect(url.absoluteString == "https://ai.example.com/v1")
    }

    @Test(".local names may use http")
    func localNameAllowsHTTP() throws {
        let url = try CustomServerConfig.normalizedBaseURL(from: "lmstudio.local:1234")
        #expect(url.absoluteString == "http://lmstudio.local:1234/v1")
    }

    @Test("Tailscale 100.x addresses may use http")
    func tailscaleIPAllowsHTTP() throws {
        let url = try CustomServerConfig.normalizedBaseURL(from: "100.101.102.103:11434")
        #expect(url.absoluteString == "http://100.101.102.103:11434/v1")
    }

    @Test("localhost and single-word names (Tailscale MagicDNS short names) use http")
    func shortNamesAllowHTTP() throws {
        #expect(try CustomServerConfig.normalizedBaseURL(from: "localhost:1234").absoluteString == "http://localhost:1234/v1")
        #expect(try CustomServerConfig.normalizedBaseURL(from: "http://macstudio:11434").absoluteString == "http://macstudio:11434/v1")
    }

        @Test("http to a named host is refused with a clear message")
    func rejectsHTTPNamedHost() {
        #expect(throws: ServerURLError.insecureHostname("ai.example.com")) {
            try CustomServerConfig.normalizedBaseURL(from: "http://ai.example.com")
        }
        #expect(ServerURLError.insecureHostname("ai.example.com").errorDescription?.contains("https://") == true)
    }

    @Test("Blank input is refused")
    func rejectsEmpty() {
        #expect(throws: ServerURLError.empty) {
            try CustomServerConfig.normalizedBaseURL(from: "   ")
        }
    }

    @Test("Hosts that may use plain http", arguments: [
        ("10.0.0.1", true), ("100.64.0.1", true), ("::1", true), ("studio.local", true),
        ("localhost", true), ("macstudio", true),
        ("ai.example.com", false), ("localhost.example", false), ("", false)
    ])
    func localOrIPHosts(host: String, expected: Bool) {
        #expect(CustomServerConfig.isLocalOrIPHost(host) == expected)
    }
}

@Suite("Custom Server Config Storage")
struct CustomServerConfigStorageTests {

    private func sample() -> CustomServerConfig {
        CustomServerConfig(
            displayName: "Mac Studio LM Studio",
            baseURL: URL(string: "http://10.10.0.51:1234/v1")!,
            requiresAPIKey: true,
            authHeaderName: "X-API-Key",
            authPrefix: ""
        )
    }

    @Test("Survives encode and decode")
    func codableRoundTrip() throws {
        let config = sample()
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(CustomServerConfig.self, from: data)
        #expect(decoded == config)
        #expect(decoded.type == .customServer)
    }

    @Test("Keychain reference is per server")
    func apiKeyReferenceFormat() {
        let config = sample()
        #expect(config.apiKeyReference == "custom.\(config.id.uuidString)")
    }

    @Test("Older entries without auth fields get the Bearer defaults")
    func decodesWithoutAuthFields() throws {
        let json = #"{"id":"6B1E2B7A-1F2A-4C7B-9C1E-2B3D4E5F6A7B","displayName":"X","isEnabled":true,"baseURL":"http://10.0.0.2:8000/v1","requiresAPIKey":false}"#
        let config = try JSONDecoder().decode(CustomServerConfig.self, from: Data(json.utf8))
        #expect(config.authHeaderName == "Authorization")
        #expect(config.authPrefix == "Bearer ")
    }

    @Test("A corrupt entry is skipped and the rest still load")
    func storeSkipsCorruptEntries() throws {
        let good = try JSONEncoder().encode(sample())
        let list = "[\(String(decoding: good, as: UTF8.self)), {\"nonsense\": true}, 42]"
        let loaded = CustomServerConfig.decodeList(from: Data(list.utf8))
        #expect(loaded.count == 1)
        #expect(loaded.first?.displayName == "Mac Studio LM Studio")
    }

    @Test("Unreadable data loads as no servers")
    func garbageLoadsEmpty() {
        #expect(CustomServerConfig.decodeList(from: Data("not json".utf8)).isEmpty)
    }
}
