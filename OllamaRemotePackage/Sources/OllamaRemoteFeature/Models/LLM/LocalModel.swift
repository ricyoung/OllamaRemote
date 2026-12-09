import Foundation

public enum ModelFormat: String, Codable, Sendable {
    case gguf       // For llama.cpp (Metal GPU)
    case coreML     // For Neural Engine + GPU
    case mlx        // For MLX Swift (Apple Silicon)
}

public struct LocalModel: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let displayName: String
    public let parameters: String
    public let format: ModelFormat
    public let downloadURL: URL
    public let filename: String
    public let tokenizerURL: URL?
    public let huggingFaceId: String? // For MLX models
    /// Total size of the files that are downloaded, in bytes.
    public let downloadBytes: Int64
    /// Weight precision shown to the user, e.g. "4-bit", "1-bit", "Ternary".
    public let quantization: String
    /// Longest context the model was trained for, in tokens.
    public let contextLength: Int
    /// Smallest physical RAM (GB) a device should have to load and run the model.
    public let minimumDeviceMemoryGB: Int
    /// One short line describing what the model is good for.
    public let summary: String?

    public init(
        id: String,
        name: String,
        displayName: String,
        parameters: String,
        format: ModelFormat = .coreML,
        downloadURL: URL,
        filename: String,
        tokenizerURL: URL? = nil,
        huggingFaceId: String? = nil,
        downloadBytes: Int64,
        quantization: String,
        contextLength: Int,
        minimumDeviceMemoryGB: Int,
        summary: String? = nil
    ) {
        self.id = id
        self.name = name
        self.displayName = displayName
        self.parameters = parameters
        self.format = format
        self.downloadURL = downloadURL
        self.filename = filename
        self.tokenizerURL = tokenizerURL
        self.huggingFaceId = huggingFaceId
        self.downloadBytes = downloadBytes
        self.quantization = quantization
        self.contextLength = contextLength
        self.minimumDeviceMemoryGB = minimumDeviceMemoryGB
        self.summary = summary
    }

    /// URL to the model's HuggingFace page
    public var huggingFaceURL: URL? {
        guard let huggingFaceId else { return nil }
        return URL(string: "https://huggingface.co/\(huggingFaceId)")
    }

    /// Approximate download size for display, e.g. "~1.3 GB".
    public var size: String {
        "~" + ByteCountFormatter.string(fromByteCount: downloadBytes, countStyle: .file)
    }

    /// Whether a device with `physicalMemoryBytes` of RAM can run this model.
    public func fits(physicalMemoryBytes: UInt64) -> Bool {
        // Devices report a little under their marketed RAM (an "8 GB" iPhone reports
        // ~7.5 GiB), so compare against 90% of the advertised minimum.
        let required = Double(minimumDeviceMemoryGB) * 1_000_000_000 * 0.9
        return Double(physicalMemoryBytes) >= required
    }

    /// Whether this device can run the model.
    public var fitsThisDevice: Bool {
        fits(physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory)
    }
}

extension LocalModel {
    /// Builds an MLX catalog entry from its Hugging Face repository id.
    static func mlx(
        id: String,
        huggingFaceId: String,
        displayName: String,
        parameters: String,
        downloadBytes: Int64,
        quantization: String,
        contextLength: Int,
        minimumDeviceMemoryGB: Int,
        summary: String? = nil
    ) -> LocalModel {
        let repoName = huggingFaceId.split(separator: "/").last.map(String.init) ?? huggingFaceId
        guard let url = URL(string: "https://huggingface.co/\(huggingFaceId)") else {
            preconditionFailure("Invalid Hugging Face id in model catalog: \(huggingFaceId)")
        }
        return LocalModel(
            id: id,
            name: repoName,
            displayName: displayName,
            parameters: parameters,
            format: .mlx,
            downloadURL: url,
            filename: repoName,
            huggingFaceId: huggingFaceId,
            downloadBytes: downloadBytes,
            quantization: quantization,
            contextLength: contextLength,
            minimumDeviceMemoryGB: minimumDeviceMemoryGB,
            summary: summary
        )
    }

    private static let megabyte: Int64 = 1_000_000

    /// PrismML Bonsai: Qwen models distilled to 1-bit or ternary weights, so a much
    /// larger model fits in the same memory as a small 4-bit one.
    public static let bonsaiModels: [LocalModel] = [
        .mlx(
            id: "bonsai-8b-1bit-mlx",
            huggingFaceId: "prism-ml/Bonsai-8B-mlx-1bit",
            displayName: "Bonsai 8B",
            parameters: "8B",
            downloadBytes: 1_300 * megabyte,
            quantization: "1-bit",
            contextLength: 65_536,
            minimumDeviceMemoryGB: 6,
            summary: "8B Qwen in 1.3 GB. Best quality for its size."
        ),
        .mlx(
            id: "bonsai-4b-1bit-mlx",
            huggingFaceId: "prism-ml/Bonsai-4B-mlx-1bit",
            displayName: "Bonsai 4B",
            parameters: "4B",
            downloadBytes: 640 * megabyte,
            quantization: "1-bit",
            contextLength: 32_768,
            minimumDeviceMemoryGB: 4,
            summary: "4B Qwen in 640 MB."
        ),
        .mlx(
            id: "bonsai-1.7b-1bit-mlx",
            huggingFaceId: "prism-ml/Bonsai-1.7B-mlx-1bit",
            displayName: "Bonsai 1.7B",
            parameters: "1.7B",
            downloadBytes: 290 * megabyte,
            quantization: "1-bit",
            contextLength: 32_768,
            minimumDeviceMemoryGB: 4,
            summary: "Tiny and fast; good for older iPhones."
        ),
        .mlx(
            id: "ternary-bonsai-2-4b-mlx",
            huggingFaceId: "prism-ml/Ternary-Bonsai-2-4B-mlx-2bit",
            displayName: "Ternary Bonsai 2 4B",
            parameters: "4B",
            downloadBytes: 1_950 * megabyte,
            quantization: "Ternary",
            contextLength: 262_144,
            minimumDeviceMemoryGB: 6,
            summary: "Qwen 3.5 based; closer to full precision than 1-bit."
        ),
        .mlx(
            id: "ternary-bonsai-2-9b-mlx",
            huggingFaceId: "prism-ml/Ternary-Bonsai-2-9B-mlx-2bit",
            displayName: "Ternary Bonsai 2 9B",
            parameters: "9B",
            downloadBytes: 3_610 * megabyte,
            quantization: "Ternary",
            contextLength: 262_144,
            minimumDeviceMemoryGB: 8,
            summary: "Qwen 3.5 based 9B for Pro iPhones."
        ),
        .mlx(
            id: "bonsai-27b-1bit-mlx",
            huggingFaceId: "prism-ml/Bonsai-27B-mlx-1bit",
            displayName: "Bonsai 27B",
            parameters: "27B",
            downloadBytes: 5_160 * megabyte,
            quantization: "1-bit",
            contextLength: 262_144,
            minimumDeviceMemoryGB: 12,
            summary: "Qwen 3.6 27B in 5.2 GB. Needs a 12 GB device."
        ),
    ]

    // MLX models from mlx-community (optimized for Apple Silicon)
    // Ranked by quality and popularity - no Llama models per user preference
    public static let standardModels: [LocalModel] = [
        // === Tier 1: Ultra Light (<500MB) - Fast responses ===
        .mlx(
            id: "qwen3-0.6b-mlx",
            huggingFaceId: "mlx-community/Qwen3-0.6B-4bit",
            displayName: "Qwen3 0.6B (Fastest)",
            parameters: "0.6B",
            downloadBytes: 400 * megabyte,
            quantization: "4-bit",
            contextLength: 32_768,
            minimumDeviceMemoryGB: 4
        ),
        .mlx(
            id: "smollm2-360m-mlx",
            huggingFaceId: "mlx-community/SmolLM2-360M-Instruct-4bit",
            displayName: "SmolLM2 360M",
            parameters: "360M",
            downloadBytes: 200 * megabyte,
            quantization: "4-bit",
            contextLength: 8_192,
            minimumDeviceMemoryGB: 4
        ),

        // === Tier 2: Balanced (~1GB) - Best quality/size ratio ===
        .mlx(
            id: "qwen3-1.7b-mlx",
            huggingFaceId: "mlx-community/Qwen3-1.7B-4bit",
            displayName: "Qwen3 1.7B",
            parameters: "1.7B",
            downloadBytes: 1_000 * megabyte,
            quantization: "4-bit",
            contextLength: 32_768,
            minimumDeviceMemoryGB: 4
        ),
        .mlx(
            id: "gemma3-1b-mlx",
            huggingFaceId: "mlx-community/gemma-3-1b-it-qat-4bit",
            displayName: "Gemma 3 1B",
            parameters: "1B",
            downloadBytes: 600 * megabyte,
            quantization: "4-bit",
            contextLength: 32_768,
            minimumDeviceMemoryGB: 4
        ),

        // === Tier 3: High Quality (~2-3GB) - Best responses ===
        .mlx(
            id: "qwen3-4b-mlx",
            huggingFaceId: "mlx-community/Qwen3-4B-4bit",
            displayName: "Qwen3 4B",
            parameters: "4B",
            downloadBytes: 2_500 * megabyte,
            quantization: "4-bit",
            contextLength: 32_768,
            minimumDeviceMemoryGB: 6
        ),
        .mlx(
            id: "gemma3-4b-mlx",
            huggingFaceId: "mlx-community/gemma-3-4b-it-qat-4bit",
            displayName: "Gemma 3 4B",
            parameters: "4B",
            downloadBytes: 2_500 * megabyte,
            quantization: "4-bit",
            contextLength: 131_072,
            minimumDeviceMemoryGB: 6
        ),
        .mlx(
            id: "ministral-3b-mlx",
            huggingFaceId: "mlx-community/Ministral-3-3B-Instruct-2512-4bit",
            displayName: "Ministral 3B",
            parameters: "3B",
            downloadBytes: 1_800 * megabyte,
            quantization: "4-bit",
            contextLength: 131_072,
            minimumDeviceMemoryGB: 6
        ),

        // === Tier 4: Premium (~4GB+) - Maximum quality ===
        .mlx(
            id: "gemma3-12b-mlx",
            huggingFaceId: "mlx-community/gemma-3-12b-it-qat-4bit",
            displayName: "Gemma 3 12B",
            parameters: "12B",
            downloadBytes: 7_000 * megabyte,
            quantization: "4-bit",
            contextLength: 131_072,
            minimumDeviceMemoryGB: 16
        ),
    ]

    /// Every MLX model the app offers, Bonsai first.
    public static let mlxModels: [LocalModel] = bonsaiModels + standardModels

    // Legacy Core ML models (deprecated in favor of MLX)
    public static let coreMLModels: [LocalModel] = []

    // Legacy GGUF models (requires llama.cpp integration)
    public static let ggufModels: [LocalModel] = []

    public static var availableModels: [LocalModel] {
        // MLX models are the primary on-device option
        mlxModels
    }
}
