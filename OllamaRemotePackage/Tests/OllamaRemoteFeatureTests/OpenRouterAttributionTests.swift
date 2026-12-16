import Foundation
import Testing
@testable import OllamaRemoteFeature

/// OpenRouter's Activity page listed the app's requests as "Unknown": the
/// attribution headers were only sent when optional settings were filled in.
@Suite("OpenRouter App Attribution")
struct OpenRouterAttributionTests {

    @Test("Requests always name the app and link its page")
    func defaultAttribution() {
        let headers = OpenRouterConfig().attributionHeaders
        #expect(headers["X-Title"] == "Ollama Remote")
        #expect(headers["HTTP-Referer"] == "https://github.com/ricyoung/OllamaRemote")
    }

    @Test("Custom values still win, and blank ones fall back")
    func customAttribution() {
        let custom = OpenRouterConfig(siteURL: "https://example.com", siteName: "My Fork").attributionHeaders
        #expect(custom["X-Title"] == "My Fork")
        #expect(custom["HTTP-Referer"] == "https://example.com")

        let blank = OpenRouterConfig(siteURL: "  ", siteName: "").attributionHeaders
        #expect(blank["X-Title"] == "Ollama Remote")
        #expect(blank["HTTP-Referer"] == "https://github.com/ricyoung/OllamaRemote")
    }
}
