import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Proof Key for Code Exchange (RFC 7636), so the sign-in needs no client secret.
enum PKCE {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// A fresh 64-character verifier from the system's secure random source.
    static func makeVerifier() -> String {
        var generator = SystemRandomNumberGenerator()
        return String((0..<64).map { _ in alphabet.randomElement(using: &generator)! })
    }

    /// base64url (no padding) of SHA-256 of the verifier.
    static func challenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// One-tap OpenRouter sign-in: the user approves in a web sheet and the app
/// receives an API key, with nothing to copy.
enum OpenRouterAuth {
    static let callbackScheme = "ollamaremote"
    static let callbackURL = URL(string: "ollamaremote://openrouter-auth")!

    enum AuthError: LocalizedError {
        case noCode
        case noKey

        var errorDescription: String? {
            switch self {
            case .noCode: "OpenRouter didn't return a sign-in code."
            case .noKey: "OpenRouter didn't return an API key."
            }
        }
    }

    static func authorizationURL(challenge: String) -> URL {
        var components = URLComponents(string: "https://openrouter.ai/auth")!
        components.queryItems = [
            URLQueryItem(name: "callback_url", value: callbackURL.absoluteString),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        return components.url!
    }

    static func code(from callback: URL) -> String? {
        URLComponents(url: callback, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first { $0.name == "code" }?
            .value
    }

    static func exchangeRequest(code: String, verifier: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/auth/keys")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode([
            "code": code,
            "code_verifier": verifier,
            "code_challenge_method": "S256",
        ])
        return request
    }

    static func key(from data: Data) -> String? {
        struct Response: Decodable { let key: String }
        return (try? JSONDecoder().decode(Response.self, from: data))?.key
    }

    /// Trades the sign-in code for an API key.
    static func exchange(code: String, verifier: String, session: URLSession = .shared) async throws -> String {
        let (data, response) = try await session.data(for: exchangeRequest(code: code, verifier: verifier))
        if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
            throw NetworkError.httpError(statusCode: status, message: NetworkError.serverMessage(from: data))
        }
        guard let key = key(from: data) else { throw AuthError.noKey }
        return key
    }
}
