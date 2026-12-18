import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// AI servers "Find on my network" knows how to recognise, on their default ports.
public enum DiscoveryKind: String, CaseIterable, Sendable {
    case ollama, lmStudio, llamaCpp, vllm, jan

    public var port: Int {
        switch self {
        case .ollama: 11434
        case .lmStudio: 1234
        case .llamaCpp: 8080
        case .vllm: 8000
        case .jan: 1337
        }
    }

    public var probePath: String {
        self == .ollama ? "/api/tags" : "/v1/models"
    }

    public var displayName: String {
        switch self {
        case .ollama: "Ollama"
        case .lmStudio: "LM Studio"
        case .llamaCpp: "llama.cpp"
        case .vllm: "vLLM"
        case .jan: "Jan"
        }
    }
}

public struct DiscoveredServer: Identifiable, Hashable, Sendable {
    public let host: String
    public let kind: DiscoveryKind
    public let modelCount: Int

    public var id: String { "\(host):\(kind.port)" }

    /// Every kind, Ollama included, serves the OpenAI-compatible API under /v1.
    public var baseURL: URL {
        URL(string: "http://\(host):\(kind.port)/v1")!
    }
}

/// Looks for AI servers on the device's own /24 subnet. Runs only when the user
/// asks, probes each known port with a short timeout, and never leaves the subnet.
public enum LocalNetworkScanner {

    /// Every address in the /24 around `ipv4`, without .0 and .255, starting
    /// with `ipv4` itself: on the Simulator that is the Mac, where LM Studio or
    /// Ollama usually run.
    public static func hosts(around ipv4: String) -> [String] {
        let parts = ipv4.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4,
              let octets = Optional(parts.compactMap { UInt8($0) }), octets.count == 4 else {
            return []
        }
        let prefix = "\(octets[0]).\(octets[1]).\(octets[2])"
        let own = Int(octets[3])
        let others = (1...254).filter { $0 != own }
        let ordered = (1...254).contains(own) ? [own] + others : others
        return ordered.map { "\(prefix).\($0)" }
    }

    /// Model count when `data` is a valid model list for `kind`, otherwise nil.
    public static func classify(kind: DiscoveryKind, data: Data) -> Int? {
        let decoder = JSONDecoder()
        switch kind {
        case .ollama:
            return (try? decoder.decode(OllamaTags.self, from: data))?.models.count
        case .lmStudio, .llamaCpp, .vllm, .jan:
            return (try? decoder.decode(OpenAIModels.self, from: data))?.data.count
        }
    }

    /// The device's Wi-Fi IPv4 address, or nil when not on Wi-Fi. Prefers en0
    /// (an iPhone's Wi-Fi) and falls back to another en* interface, which is
    /// what the Simulator sees on a Mac whose Wi-Fi is en1.
    public static func wifiIPv4Address() -> String? {
        let addresses = ipv4AddressesByInterface()
        if let en0 = addresses["en0"] {
            return en0
        }
        return addresses
            .filter { $0.key.hasPrefix("en") && !$0.value.hasPrefix("169.254.") }
            .sorted { $0.key < $1.key }
            .first?
            .value
    }

    private static func ipv4AddressesByInterface() -> [String: String] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [:] }
        defer { freeifaddrs(head) }

        var result: [String: String] = [:]
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let address = interface.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: interface.ifa_name)
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let length = socklen_t(MemoryLayout<sockaddr_in>.size)
            if result[name] == nil,
               getnameinfo(address, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                result[name] = String(cString: host)
            }
        }
        return result
    }

    /// Probes every host and port around `ipv4`, at most `maxConcurrent` at a
    /// time, and yields each server as it answers.
    public static func scan(
        around ipv4: String,
        httpTimeout: TimeInterval = 0.4,
        maxConcurrent: Int = 32
    ) -> AsyncStream<DiscoveredServer> {
        AsyncStream { continuation in
            let task = Task {
                let configuration = URLSessionConfiguration.ephemeral
                configuration.timeoutIntervalForRequest = httpTimeout
                configuration.timeoutIntervalForResource = httpTimeout * 3
                let session = URLSession(configuration: configuration)
                defer { session.invalidateAndCancel() }

                let probes = hosts(around: ipv4).flatMap { host in
                    DiscoveryKind.allCases.map { (host, $0) }
                }
                await withTaskGroup(of: DiscoveredServer?.self) { group in
                    var next = probes.makeIterator()
                    func addProbe() -> Bool {
                        guard let (host, kind) = next.next() else { return false }
                        group.addTask { await probe(host: host, kind: kind, session: session) }
                        return true
                    }
                    for _ in 0..<maxConcurrent where !addProbe() { break }
                    for await result in group {
                        if let result {
                            continuation.yield(result)
                        }
                        if Task.isCancelled { group.cancelAll(); break }
                        _ = addProbe()
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }

    private static func probe(host: String, kind: DiscoveryKind, session: URLSession) async -> DiscoveredServer? {
        guard let url = URL(string: "http://\(host):\(kind.port)\(kind.probePath)"),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let count = classify(kind: kind, data: data) else {
            return nil
        }
        return DiscoveredServer(host: host, kind: kind, modelCount: count)
    }

    private struct OllamaTags: Decodable {
        let models: [Model]
        struct Model: Decodable { let name: String }
    }

    private struct OpenAIModels: Decodable {
        let data: [Model]
        struct Model: Decodable { let id: String }
    }
}
