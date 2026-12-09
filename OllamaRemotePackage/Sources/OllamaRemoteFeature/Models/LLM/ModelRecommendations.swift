import Foundation

/// A cloud model offered in the model picker.
public struct CloudModelPick: Identifiable, Equatable, Sendable {
    /// OpenRouter model id, e.g. "thinkingmachines/inkling-2-mini".
    public let id: String
    public let name: String
    public let note: String?
    public let isFree: Bool
    public let acceptsImages: Bool
    /// USD per million input tokens; nil for free models.
    public let inputPricePerMillion: Double?
    /// USD per million output tokens; nil for free models.
    public let outputPricePerMillion: Double?

    public init(
        id: String,
        name: String,
        note: String? = nil,
        isFree: Bool,
        acceptsImages: Bool = false,
        inputPricePerMillion: Double? = nil,
        outputPricePerMillion: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.note = note
        self.isFree = isFree
        self.acceptsImages = acceptsImages
        self.inputPricePerMillion = inputPricePerMillion
        self.outputPricePerMillion = outputPricePerMillion
    }

    /// "Free" or e.g. "$0.06 in / $0.24 out per 1M tokens".
    public var priceLabel: String {
        guard !isFree, let input = inputPricePerMillion, let output = outputPricePerMillion else {
            return "Free"
        }
        return String(format: "$%.2f in / $%.2f out per 1M tokens", input, output)
    }
}

/// Which model to suggest first on each tier of the model picker.
public enum ModelRecommendations {
    /// On-device picks in order of preference: the biggest that fits wins.
    static let onDevicePreference = [
        "bonsai-8b-1bit-mlx",
        "bonsai-4b-1bit-mlx",
        "bonsai-1.7b-1bit-mlx",
    ]

    /// The best on-device model for a device with this much RAM.
    public static func recommendedOnDeviceModel(physicalMemoryBytes: UInt64) -> LocalModel? {
        let models = onDevicePreference.compactMap { id in
            LocalModel.availableModels.first { $0.id == id }
        }
        return models.first { $0.fits(physicalMemoryBytes: physicalMemoryBytes) } ?? models.last
    }

    /// The best on-device model for this device.
    public static var recommendedOnDeviceModel: LocalModel? {
        recommendedOnDeviceModel(physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory)
    }

    /// New models too large for a phone, offered through OpenRouter. Prices are
    /// shown as a fallback until the live catalog loads.
    public static let bestValueCloudModels: [CloudModelPick] = [
        CloudModelPick(
            id: "thinkingmachines/inkling-2-mini",
            name: "Inkling 2 Mini",
            note: "Thinking Machines. Strong reasoning, tools and images.",
            isFree: false,
            acceptsImages: true,
            inputPricePerMillion: 0.06,
            outputPricePerMillion: 0.24
        ),
        CloudModelPick(
            id: "qwen/qwen4-35b-a3b",
            name: "Qwen 4 35B",
            note: "The new Qwen 4. Fast mixture-of-experts with images.",
            isFree: false,
            acceptsImages: true,
            inputPricePerMillion: 0.06,
            outputPricePerMillion: 0.36
        ),
    ]

    /// Free OpenRouter models from the live catalog, best first.
    ///
    /// The `openrouter/free` auto-router goes first because it keeps working when
    /// individual free models are retired.
    public static func freeChatModels(from catalog: [CloudModelPick]) -> [CloudModelPick] {
        let free = catalog.filter(\.isFree)
        let router = free.filter { $0.id == "openrouter/free" }
        let rest = free
            .filter { $0.id != "openrouter/free" }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return router + rest
    }

    /// The best-value picks, with prices and image support taken from the live
    /// catalog when it lists them.
    public static func bestValueModels(from catalog: [CloudModelPick]) -> [CloudModelPick] {
        bestValueCloudModels.map { pick in
            guard let live = catalog.first(where: { $0.id == pick.id }) else { return pick }
            return CloudModelPick(
                id: pick.id,
                name: pick.name,
                note: pick.note,
                isFree: live.isFree,
                acceptsImages: live.acceptsImages,
                inputPricePerMillion: live.inputPricePerMillion ?? pick.inputPricePerMillion,
                outputPricePerMillion: live.outputPricePerMillion ?? pick.outputPricePerMillion
            )
        }
    }
}
