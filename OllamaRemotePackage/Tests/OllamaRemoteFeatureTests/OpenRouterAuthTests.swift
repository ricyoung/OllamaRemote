import Foundation
import Testing
@testable import OllamaRemoteFeature

@Suite("PKCE")
struct PKCETests {

    @Test("Challenge matches the RFC 7636 test vector")
    func challengeKnownVector() {
        #expect(PKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
                == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test("Verifiers are 64 URL-safe characters and differ each time")
    func verifierShape() {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let verifier = PKCE.makeVerifier()
        #expect(verifier.count == 64)
        #expect(verifier.allSatisfy { allowed.contains($0) })
        #expect(PKCE.makeVerifier() != verifier)
    }
}

@Suite("OpenRouter Sign-In")
struct OpenRouterAuthTests {

    @Test("The sign-in URL carries the callback and S256 challenge")
    func authURLHasParams() throws {
        let url = OpenRouterAuth.authorizationURL(challenge: "abc")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.host() == "openrouter.ai")
        #expect(url.path() == "/auth")
        #expect(items.contains(URLQueryItem(name: "callback_url", value: "ollamaremote://openrouter-auth")))
        #expect(items.contains(URLQueryItem(name: "code_challenge", value: "abc")))
        #expect(items.contains(URLQueryItem(name: "code_challenge_method", value: "S256")))
    }

    @Test("The code is read from the callback; an error callback has none")
    func codeFromCallback() {
        #expect(OpenRouterAuth.code(from: URL(string: "ollamaremote://openrouter-auth?code=abc")!) == "abc")
        #expect(OpenRouterAuth.code(from: URL(string: "ollamaremote://openrouter-auth?error=denied")!) == nil)
    }

    @Test("The key exchange is a JSON POST with code, verifier and method")
    func exchangeRequestShape() throws {
        let request = OpenRouterAuth.exchangeRequest(code: "c1", verifier: "v1")
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://openrouter.ai/api/v1/auth/keys")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try #require(request.httpBody)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: String])
        #expect(json == ["code": "c1", "code_verifier": "v1", "code_challenge_method": "S256"])
    }

    @Test("The key is read from the exchange response")
    func parseKey() {
        #expect(OpenRouterAuth.key(from: Data(#"{"key":"sk-or-123","user_id":"u"}"#.utf8)) == "sk-or-123")
        #expect(OpenRouterAuth.key(from: Data(#"{"error":"bad code"}"#.utf8)) == nil)
    }
}
