import Foundation

// MARK: - Ollama API Request/Response Types

struct OllamaChatRequest: Encodable {
    let model: String
    let messages: [OllamaMessage]
    let stream: Bool
    let options: OllamaOptions?

    struct OllamaMessage: Encodable {
        let role: String
        let content: String
    }

    struct OllamaOptions: Encodable {
        let temperature: Double?
        let num_predict: Int?
    }

    init(
        model: String,
        messages: [ChatRequest.ChatMessage],
        stream: Bool,
        temperature: Double? = nil,
        maxTokens: Int? = nil
    ) {
        self.model = model
        self.messages = messages.map { OllamaMessage(role: $0.role, content: $0.content) }
        self.stream = stream
        self.options = (temperature != nil || maxTokens != nil)
            ? OllamaOptions(temperature: temperature, num_predict: maxTokens)
            : nil
    }
}

struct OllamaChatResponse: Decodable {
    let model: String
    let message: OllamaResponseMessage
    let done: Bool
    let total_duration: Int?
    let eval_count: Int?

    struct OllamaResponseMessage: Decodable {
        let role: String
        let content: String
    }
}

struct OllamaStreamChunk: Decodable {
    let model: String
    let message: OllamaMessage
    let done: Bool
    let eval_count: Int?

    struct OllamaMessage: Decodable {
        let role: String
        let content: String
        /// Thinking models stream their reasoning here, separate from `content`,
        /// on Ollama versions that split it out.
        let thinking: String?
    }
}

/// The line Ollama sends instead of a chunk when generation fails mid-stream.
struct OllamaStreamError: Decodable {
    let error: String
}

/// Turns Ollama stream chunks into answer and reasoning text. Handles both the
/// separate `thinking` field and reasoning inlined in `content` as `<think>` tags.
struct OllamaStreamSplitter {
    private var thinkFilter = ThinkTagFilter()
    private var finished = false

    /// Reads one line of the stream. Ollama reports a failure partway through a
    /// reply as `{"error":"…"}`, which is thrown with the server's own words.
    mutating func consume(_ line: Data) throws -> StreamChunk {
        let decoder = JSONDecoder()
        if let failure = try? decoder.decode(OllamaStreamError.self, from: line) {
            throw OpenAIStreamParser.StreamError.server(failure.error)
        }
        return split(try decoder.decode(OllamaStreamChunk.self, from: line))
    }

    /// Call when the connection closes. Returns the final chunk if the server
    /// never sent a done message, so held-back text isn't lost.
    mutating func endOfStream() -> StreamChunk? {
        guard !finished else { return nil }
        finished = true
        let answer = thinkFilter.finish()
        return StreamChunk(delta: answer, reasoningDelta: thinkFilter.takeReasoning(), isFinished: true)
    }

    mutating func split(_ chunk: OllamaStreamChunk) -> StreamChunk {
        var answer = thinkFilter.consume(chunk.message.content)
        if chunk.done {
            finished = true
            answer += thinkFilter.finish()
        }
        let reasoning = (chunk.message.thinking ?? "") + thinkFilter.takeReasoning()
        return StreamChunk(delta: answer, reasoningDelta: reasoning, isFinished: chunk.done)
    }
}

/// `GET /api/ps`: models currently loaded in memory.
struct OllamaRunningModelsResponse: Decodable {
    let models: [RunningModel]

    struct RunningModel: Decodable {
        let name: String
        let model: String?
    }

    /// Names to match against `/api/tags`, which may use either field.
    var loadedNames: Set<String> {
        Set(models.flatMap { [$0.name, $0.model].compactMap { $0 } })
    }
}

struct OllamaModelsResponse: Decodable {
    let models: [OllamaModelInfo]

    struct OllamaModelInfo: Decodable {
        let name: String
        let modified_at: String?
        let size: Int?
    }
}

// MARK: - OpenRouter/OpenAI API Types

struct OpenAIChatRequest: Encodable {
    let model: String
    let messages: [OpenAIMessage]
    let stream: Bool
    let temperature: Double?
    let max_tokens: Int?

    struct OpenAIMessage: Encodable {
        let role: String
        let content: String
    }

    init(
        model: String,
        messages: [ChatRequest.ChatMessage],
        stream: Bool,
        temperature: Double? = nil,
        maxTokens: Int? = nil
    ) {
        self.model = model
        self.messages = messages.map { OpenAIMessage(role: $0.role, content: $0.content) }
        self.stream = stream
        self.temperature = temperature
        self.max_tokens = maxTokens
    }
}

struct OpenAIChatResponse: Decodable {
    let id: String
    let choices: [Choice]
    let usage: Usage?

    struct Choice: Decodable {
        let message: Message
        let finish_reason: String?

        struct Message: Decodable {
            let role: String
            let content: String
        }
    }

    struct Usage: Decodable {
        let prompt_tokens: Int
        let completion_tokens: Int
        let total_tokens: Int
    }
}

struct OpenAIStreamChunk: Decodable {
    let id: String
    let choices: [Choice]

    struct Choice: Decodable {
        let delta: Delta
        let finish_reason: String?

        struct Delta: Decodable {
            let content: String?
            /// Reasoning text: OpenRouter sends `reasoning`, some
            /// OpenAI-compatible servers send `reasoning_content`.
            let reasoning: String?
            let reasoning_content: String?

            var reasoningText: String {
                (reasoning ?? "") + (reasoning_content ?? "")
            }
        }
    }
}

struct OpenAIModelsResponse: Decodable {
    let data: [OpenAIModel]

    struct OpenAIModel: Decodable {
        let id: String
    }
}

struct OpenRouterModelsResponse: Decodable {
    let data: [OpenRouterModel]

    struct OpenRouterModel: Decodable {
        let id: String
        let name: String?
        let context_length: Int?
        let pricing: Pricing?
        let architecture: Architecture?

        struct Pricing: Decodable {
            let prompt: String?
            let completion: String?
        }

        struct Architecture: Decodable {
            let input_modalities: [String]?
            let output_modalities: [String]?
        }

        var isFree: Bool {
            guard let pricing = pricing else { return false }
            let promptCost = Double(pricing.prompt ?? "1") ?? 1
            let completionCost = Double(pricing.completion ?? "1") ?? 1
            return promptCost == 0 && completionCost == 0
        }

        /// Whether the model replies with text. Music and image generators also
        /// appear in the catalog but cannot hold a chat.
        var producesText: Bool {
            architecture?.output_modalities?.contains("text") ?? true
        }

        /// True for models that can hold a text chat. Image, audio and video
        /// generators (e.g. "Nano Banana") list text among their outputs too,
        /// but fail or cost per image when used for chat.
        var isChatModel: Bool {
            guard producesText else { return false }
            let outputs = Set(architecture?.output_modalities ?? [])
            return outputs.isDisjoint(with: ["image", "audio", "video"])
        }

        /// The model as a picker entry, or nil when it cannot chat.
        var cloudPick: CloudModelPick? {
            guard isChatModel else { return nil }
            // Prices are USD per token; the picker shows them per million tokens.
            let perMillion = { (price: String?) in price.flatMap(Double.init).map { $0 * 1_000_000 } }
            return CloudModelPick(
                id: id,
                name: name ?? id,
                isFree: isFree,
                acceptsImages: architecture?.input_modalities?.contains("image") ?? false,
                inputPricePerMillion: isFree ? nil : perMillion(pricing?.prompt),
                outputPricePerMillion: isFree ? nil : perMillion(pricing?.completion)
            )
        }
    }
}
