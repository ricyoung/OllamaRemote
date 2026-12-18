import Foundation

public enum NetworkError: LocalizedError {
    case invalidResponse
    case httpError(statusCode: Int, message: String?)
    case decodingError(Error)
    case connectionFailed(Error)
    case invalidURL

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "Invalid server response"
        case .httpError(let code, let message):
            Self.explanation(for: code, serverMessage: message)
        case .decodingError(let error):
            "Failed to decode: \(error.localizedDescription)"
        case .connectionFailed(let error):
            "Connection failed: \(error.localizedDescription)"
        case .invalidURL:
            "Invalid URL"
        }
    }
}

extension NetworkError {
    /// A plain-language reason for an HTTP status, followed by the server's own
    /// message when it sent one (OpenRouter explains most failures this way).
    static func explanation(for status: Int, serverMessage: String?) -> String {
        let reason: String = switch status {
        case 400: "The server couldn't use this request (HTTP 400)."
        case 401: "The API key was rejected (HTTP 401). Check it in Settings."
        case 402: "This needs credits on your account (HTTP 402). Even free models can need a positive balance. Add credits or pick another model."
        case 403: "The server refused this request (HTTP 403)."
        case 404: "This model isn't available right now (HTTP 404). Pick another model or check your provider's privacy settings."
        case 408: "The server took too long to answer (HTTP 408). Try again."
        case 413: "The conversation is too long for this model (HTTP 413). Start a new chat."
        case 429: "Too many requests (HTTP 429). Wait a moment, or pick another model; free models are often busy."
        case 500..<600: "The server had a problem (HTTP \(status)). Try again in a moment."
        default: "HTTP error \(status)."
        }
        guard let serverMessage, !serverMessage.isEmpty else { return reason }
        return "\(reason)\n\n\(serverMessage)"
    }

    /// The message inside an error body: `{"error":{"message":…}}`,
    /// `{"error":"…"}`, `{"message":"…"}` or `{"detail":"…"}`.
    static func serverMessage(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let error = object["error"] as? [String: Any], let message = error["message"] as? String {
            return message
        }
        for key in ["error", "message", "detail"] {
            if let message = object[key] as? String {
                return message
            }
        }
        return nil
    }
}

public enum ProviderError: LocalizedError {
    case missingAPIKey
    case invalidConfiguration
    case connectionFailed(underlying: Error)
    case modelNotFound(String)
    case rateLimited(retryAfter: TimeInterval?)
    case serverError(message: String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            "API key is required for this provider"
        case .invalidConfiguration:
            "Provider configuration is invalid"
        case .connectionFailed(let error):
            "Connection failed: \(error.localizedDescription)"
        case .modelNotFound(let model):
            "Model '\(model)' not found"
        case .rateLimited(let retryAfter):
            if let seconds = retryAfter {
                "Rate limited. Retry in \(Int(seconds)) seconds"
            } else {
                "Rate limited. Please try again later"
            }
        case .serverError(let message):
            "Server error: \(message)"
        case .cancelled:
            "Request was cancelled"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .missingAPIKey:
            "Add your API key in Settings"
        case .connectionFailed:
            "Check your network connection and provider address"
        case .rateLimited:
            "Wait a moment before sending another message"
        default:
            nil
        }
    }
}
