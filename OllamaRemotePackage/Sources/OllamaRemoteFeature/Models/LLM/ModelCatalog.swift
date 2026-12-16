import Foundation

/// Groups a provider's models into families (Google, DeepSeek, Qwen, …) for the
/// model browser, with natural sorting, search and a free-only filter.
public enum ModelCatalog {

    public struct Entry: Identifiable, Hashable, Sendable {
        public let model: LLMModel
        /// The name without its family prefix ("Gemma 4 26B" for "Google: Gemma 4 26B").
        public let displayName: String
        public var id: String { model.id }
    }

    public struct Group: Identifiable, Hashable, Sendable {
        public let title: String
        public let entries: [Entry]
        public var id: String { title }
    }

    public static let loadedGroupTitle = "Loaded in Memory"

    public static func groups(
        for models: [LLMModel],
        freeOnly: Bool = false,
        query: String = ""
    ) -> [Group] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var loaded: [Entry] = []
        var families: [String: [Entry]] = [:]

        for model in models where !freeOnly || model.isFree {
            let (family, displayName) = familyAndName(for: model)
            if !needle.isEmpty {
                let haystack = "\(family) \(displayName) \(model.id)".lowercased()
                guard haystack.contains(needle) else { continue }
            }
            let entry = Entry(model: model, displayName: displayName)
            if model.isLoaded == true {
                loaded.append(entry)
            } else {
                families[family, default: []].append(entry)
            }
        }

        var groups = families
            .map { Group(title: $0.key, entries: sorted($0.value)) }
            .sorted { naturalOrder($0.title, $1.title) }
        if !loaded.isEmpty {
            groups.insert(Group(title: loadedGroupTitle, entries: sorted(loaded)), at: 0)
        }
        return groups
    }

    /// The family a model belongs to and the name to show under it.
    static func familyAndName(for model: LLMModel) -> (family: String, name: String) {
        // OpenRouter names read "Vendor: Model".
        if let range = model.name.range(of: ": ") {
            let vendor = String(model.name[..<range.lowerBound])
            let name = String(model.name[range.upperBound...])
            return (vendor, name)
        }
        // OpenRouter ids are "vendor/model".
        if model.provider == .openRouter, let slash = model.id.firstIndex(of: "/") {
            return (prettyFamily(String(model.id[..<slash])), model.name)
        }
        // Ollama and local servers: the model's own family, not the uploader
        // ("richardyoung/qwen4-35b" is a Qwen model).
        let base = model.id.split(separator: "/").last.map(String.init) ?? model.id
        let letters = String(base.prefix { $0.isLetter })
        return (letters.isEmpty ? "Other" : prettyFamily(letters), model.name)
    }

    private static let knownFamilies: [String: String] = [
        "openai": "OpenAI", "gpt": "GPT", "google": "Google", "gemma": "Gemma", "gemini": "Gemini",
        "meta-llama": "Meta Llama", "llama": "Llama", "deepseek": "DeepSeek", "mistralai": "Mistral",
        "mistral": "Mistral", "ministral": "Mistral", "qwen": "Qwen", "anthropic": "Anthropic",
        "x-ai": "xAI", "nvidia": "NVIDIA", "microsoft": "Microsoft", "phi": "Phi", "cohere": "Cohere",
        "moonshotai": "Moonshot AI", "z-ai": "Z.ai", "minimax": "MiniMax", "smollm": "SmolLM",
    ]

    static func prettyFamily(_ raw: String) -> String {
        let key = raw.lowercased()
        if let known = knownFamilies[key] {
            return known
        }
        return key
            .split(separator: "-")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    private static func sorted(_ entries: [Entry]) -> [Entry] {
        entries.sorted { naturalOrder($0.displayName, $1.displayName) }
    }

    /// "Gemma 4" before "Gemma 12", ignoring case.
    private static func naturalOrder(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.numeric, .caseInsensitive]) == .orderedAscending
    }
}
