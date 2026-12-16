import Foundation
import Testing
@testable import OllamaRemoteFeature

@Suite("Local Network Scanner")
struct LocalNetworkScannerTests {

    @Test("The whole /24 around the device, including itself, without .0 or .255")
    func hostsAround() {
        // The device's own address is included: on the Simulator it is the Mac,
        // where LM Studio or Ollama usually run.
        let hosts = LocalNetworkScanner.hosts(around: "10.10.0.51")
        #expect(hosts.count == 254)
        #expect(hosts.first == "10.10.0.51")
        #expect(hosts.contains("10.10.0.1"))
        #expect(hosts.contains("10.10.0.254"))
        #expect(!hosts.contains("10.10.0.0"))
        #expect(!hosts.contains("10.10.0.255"))
    }

    @Test("Nonsense addresses give no hosts", arguments: ["nonsense", "", "10.0.0", "300.1.1.1"])
    func hostsAroundInvalid(address: String) {
        #expect(LocalNetworkScanner.hosts(around: address).isEmpty)
    }

    @Test("Ollama's /api/tags is counted")
    func classifyOllama() {
        let body = Data(#"{"models":[{"name":"a"},{"name":"b"}]}"#.utf8)
        #expect(LocalNetworkScanner.classify(kind: .ollama, data: body) == 2)
    }

    @Test("An OpenAI-style /v1/models is counted")
    func classifyOpenAI() {
        let body = Data(#"{"data":[{"id":"x"}]}"#.utf8)
        #expect(LocalNetworkScanner.classify(kind: .lmStudio, data: body) == 1)
    }

    @Test("Web pages and the wrong shape are not servers")
    func classifyOther() {
        #expect(LocalNetworkScanner.classify(kind: .lmStudio, data: Data("<html></html>".utf8)) == nil)
        #expect(LocalNetworkScanner.classify(kind: .ollama, data: Data(#"{"data":[]}"#.utf8)) == nil)
    }

    @Test("Discovered servers point at the OpenAI-compatible base")
    func discoveredBaseURL() {
        let ollama = DiscoveredServer(host: "10.0.0.2", kind: .ollama, modelCount: 3)
        #expect(ollama.baseURL.absoluteString == "http://10.0.0.2:11434/v1")
        let lmStudio = DiscoveredServer(host: "10.0.0.2", kind: .lmStudio, modelCount: 1)
        #expect(lmStudio.baseURL.absoluteString == "http://10.0.0.2:1234/v1")
    }

    @Test("Known ports and probe paths")
    func ports() {
        #expect(DiscoveryKind.ollama.port == 11434)
        #expect(DiscoveryKind.ollama.probePath == "/api/tags")
        #expect(DiscoveryKind.lmStudio.port == 1234)
        #expect(DiscoveryKind.llamaCpp.port == 8080)
        #expect(DiscoveryKind.vllm.port == 8000)
        #expect(DiscoveryKind.jan.port == 1337)
        #expect(DiscoveryKind.jan.probePath == "/v1/models")
    }

    @Test("A discovered server fills in the add form")
    func draftFromDiscovery() {
        let found = DiscoveredServer(host: "10.0.0.2", kind: .lmStudio, modelCount: 4)
        let draft = ServerDraft.from(discovered: found)
        #expect(draft.name == "LM Studio on 10.0.0.2")
        #expect(draft.urlText == "http://10.0.0.2:1234/v1")
        #expect(draft.discoveredKind == "LM Studio")
        #expect(!draft.requiresAPIKey)
    }
}
