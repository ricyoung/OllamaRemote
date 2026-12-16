import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The outcome of "Test & Save", in terms the form can show.
public enum ServerTestResult: Equatable, Sendable {
    case ok(modelCount: Int)
    case unauthorized
    case noModelsEndpoint
    case unreachable(String)
    case serverError(Int)
    case notOpenAICompatible

    public var message: String {
        switch self {
        case .ok(let count):
            count == 1 ? "Connected. 1 model available." : "Connected. \(count) models available."
        case .unauthorized:
            "The server rejected the API key."
        case .noModelsEndpoint:
            "The server answered but doesn't list its models. You can save it anyway and type a model ID."
        case .unreachable(let detail):
            "Can't reach the server. Check the address and that it's running. If iOS just asked to find devices on your local network, allow it and try again. (\(detail))"
        case .serverError(let status):
            "The server answered with an error (HTTP \(status)). Check that it's running and has a model loaded."
        case .notOpenAICompatible:
            "This doesn't look like an OpenAI-compatible server."
        }
    }
}

/// Calls `GET {base}/models` once and explains the result.
public struct ServerConnectionTester: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func test(baseURL: URL, headers: [String: String]) async -> ServerTestResult {
        var request = URLRequest(url: baseURL.appendingPathComponent("models"))
        request.timeoutInterval = 10
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode
            return Self.classify(status: status, body: data, error: nil)
        } catch {
            return Self.classify(status: nil, body: nil, error: error)
        }
    }

    /// Pure decision from what came back, kept apart from the network call so
    /// it can be tested.
    public static func classify(status: Int?, body: Data?, error: Error?) -> ServerTestResult {
        if let error {
            return .unreachable(error.localizedDescription)
        }
        guard let status else {
            return .unreachable("No response")
        }
        switch status {
        case 401, 403:
            return .unauthorized
        case 404:
            return .noModelsEndpoint
        case 200..<300:
            guard let body, let list = try? JSONDecoder().decode(ModelList.self, from: body) else {
                return .notOpenAICompatible
            }
            return .ok(modelCount: list.data.count)
        default:
            return .serverError(status)
        }
    }

    private struct ModelList: Decodable {
        let data: [Model]
        struct Model: Decodable { let id: String }
    }
}
