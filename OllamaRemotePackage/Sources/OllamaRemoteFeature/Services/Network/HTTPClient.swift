import Foundation

public actor HTTPClient {
    public static let shared = HTTPClient()

    private let session: URLSession
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    /// Idle timeout for ordinary requests (time allowed between received bytes).
    public static let defaultRequestTimeout: TimeInterval = 60

    /// Idle timeout for streamed chat responses. Local models can take several
    /// minutes to load into memory before the first token arrives (issue #11).
    public static let streamingIdleTimeout: TimeInterval = 600

    /// Upper bound on the total duration of any single request. This used to be
    /// 5 minutes, which cut off long generations from slower local servers.
    public static let maximumResourceDuration: TimeInterval = 60 * 60

    public init(configuration: URLSessionConfiguration = .default) {
        let config = configuration
        config.timeoutIntervalForRequest = Self.defaultRequestTimeout
        config.timeoutIntervalForResource = Self.maximumResourceDuration
        self.session = URLSession(configuration: config)
    }

    public func get<T: Decodable>(
        url: URL,
        headers: [String: String] = [:]
    ) async throws -> T {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }

        let (data, response) = try await session.data(for: request)
        try validateResponse(response, body: data)
        return try decoder.decode(T.self, from: data)
    }

    public func post<T: Decodable, B: Encodable>(
        url: URL,
        body: B,
        headers: [String: String] = [:]
    ) async throws -> T {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = try encoder.encode(body)

        let (data, response) = try await session.data(for: request)
        try validateResponse(response, body: data)
        return try decoder.decode(T.self, from: data)
    }

    /// Like `post`, but returns the raw body for callers that decode it themselves.
    public func postData<B: Encodable>(
        url: URL,
        body: B,
        headers: [String: String] = [:]
    ) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = try encoder.encode(body)

        let (data, response) = try await session.data(for: request)
        try validateResponse(response, body: data)
        return data
    }

        public func streamNDJSON<B: Encodable>(
        url: URL,
        body: B,
        headers: [String: String] = [:],
        requestTimeout: TimeInterval = HTTPClient.streamingIdleTimeout
    ) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: url)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
                    request.timeoutInterval = requestTimeout
                    request.httpBody = try encoder.encode(body)

                    let (bytes, response) = try await session.bytes(for: request)
                    try await validateStreamResponse(response, bytes: bytes)

                    for try await line in bytes.lines {
                        guard !line.isEmpty else { continue }
                        if let data = line.data(using: .utf8) {
                            continuation.yield(data)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            // Stop the network request (and server-side generation) when the
            // consumer cancels, instead of letting it run to completion.
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    public func streamSSE<B: Encodable>(
        url: URL,
        body: B,
        headers: [String: String] = [:],
        requestTimeout: TimeInterval? = nil
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: url)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
                    if let requestTimeout {
                        request.timeoutInterval = requestTimeout
                    }
                    request.httpBody = try encoder.encode(body)

                    let (bytes, response) = try await session.bytes(for: request)
                    try await validateStreamResponse(response, bytes: bytes)

                    for try await line in bytes.lines {
                        continuation.yield(line)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            // Stopping a reply cancels the request, so the server stops generating.
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    /// Throws for non-2xx responses, keeping the server's own explanation
    /// (e.g. OpenRouter's "No endpoints found matching your data policy").
    private func validateResponse(_ response: URLResponse, body: Data?) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.invalidResponse
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            let message = body.flatMap(NetworkError.serverMessage(from:))
            throw NetworkError.httpError(statusCode: httpResponse.statusCode, message: message)
        }
    }

    /// Like `validateResponse`, reading the start of a failed stream's body for
    /// the server's explanation.
    private func validateStreamResponse(_ response: URLResponse, bytes: URLSession.AsyncBytes) async throws {
        guard let httpResponse = response as? HTTPURLResponse,
              !(200...299).contains(httpResponse.statusCode) else {
            try validateResponse(response, body: nil)
            return
        }
        var body = Data()
        for try await byte in bytes {
            body.append(byte)
            if body.count >= 16_384 { break }
        }
        try validateResponse(response, body: body)
    }
}
