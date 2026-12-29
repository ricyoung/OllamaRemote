import Foundation
import FoundationModels

/// One model's side of a duel.
struct DuelAnswer: Equatable {
    enum Status: Equatable {
        case running
        case finished
        /// The model refused to answer.
        case declined
        case failed(String)
    }

    let contender: DuelContender
    var status: Status = .running
    var text = ""
    var firstWordSeconds: Double?
    var totalSeconds: Double?
    var cost: Double?
}

/// Runs one duel: the same question to two models at once, then a vote. It
/// lives outside the view, so folding the phone mid-answer loses nothing.
@Observable
@MainActor
public final class DuelSession {
    enum Phase: Equatable {
        case setup
        case answering
        case voting
        case revealed(DuelVote)
        /// A model refused or failed, so there is nothing fair to vote on.
        case noContest
    }

    typealias ProviderSource = @MainActor (DuelContender) throws -> any LLMProvider

    /// Keeps answers short enough for half a screen and similar in shape.
    nonisolated static let instructions = """
    Answer the question directly in under 150 words. Don't say which AI model you are or who made you.
    """

    var question = ""
    var isBlind = true
    private(set) var phase: Phase = .setup
    private(set) var askedQuestion = ""
    private(set) var ranBlind = true
    private(set) var answers: [DuelPosition: DuelAnswer] = [:]

    private let timeout: Duration
    private let screenAwake: ScreenAwakeService
    private var runID = UUID()
    private var runTask: Task<Void, Never>?

    init(timeout: Duration = .seconds(120), screenAwake: ScreenAwakeService = .shared) {
        self.timeout = timeout
        self.screenAwake = screenAwake
    }

    /// Whether names, answers in progress and speed may be shown.
    var showsIdentities: Bool {
        guard ranBlind else { return true }
        switch phase {
        case .revealed, .noContest: return true
        case .setup, .answering, .voting: return false
        }
    }

    /// Starts a duel and returns the task running it. `swapSides` is random
    /// unless a test sets it.
    @discardableResult
    func start(
        _ first: DuelContender,
        against second: DuelContender,
        swapSides: Bool = Bool.random(),
        providerSource: @escaping ProviderSource
    ) -> Task<Void, Never>? {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, first != second else { return nil }

        runTask?.cancel()
        let id = UUID()
        runID = id
        askedQuestion = trimmed
        ranBlind = isBlind
        answers = [
            .a: DuelAnswer(contender: swapSides ? second : first),
            .b: DuelAnswer(contender: swapSides ? first : second),
        ]
        phase = .answering

        let task = Task {
            screenAwake.beginGeneration()
            defer { screenAwake.endGeneration() }

            async let sideA: Void = answer(.a, runID: id, providerSource: providerSource)
            async let sideB: Void = answer(.b, runID: id, providerSource: providerSource)
            _ = await (sideA, sideB)

            guard runID == id, phase == .answering else { return }
            let bothFinished = answers.values.allSatisfy { $0.status == .finished }
            phase = bothFinished ? .voting : .noContest
        }
        runTask = task
        return task
    }

    /// Records the verdict and returns the duel to save, or nil when there is
    /// nothing to vote on.
    func vote(_ vote: DuelVote) -> DuelRecord? {
        guard phase == .voting, let first = answers[.a], let second = answers[.b] else { return nil }
        phase = .revealed(vote)
        return DuelRecord(
            question: askedQuestion,
            isBlind: ranBlind,
            first: first,
            second: second,
            vote: vote
        )
    }

    /// Stops any duel in progress and goes back to the question.
    func reset(clearingQuestion: Bool) {
        runTask?.cancel()
        runTask = nil
        runID = UUID()
        answers = [:]
        phase = .setup
        if clearingQuestion { question = "" }
    }

    // MARK: - One side

    private func answer(_ position: DuelPosition, runID id: UUID, providerSource: @escaping ProviderSource) async {
        let stream = Task { await readAnswer(position, runID: id, providerSource: providerSource) }
        let watchdog = Task {
            do {
                try await Task.sleep(for: timeout)
            } catch {
                return // The answer ended first.
            }
            update(position, runID: id) { $0.status = .failed("Took too long to answer.") }
            stream.cancel()
        }
        await withTaskCancellationHandler {
            await stream.value
        } onCancel: {
            stream.cancel()
        }
        watchdog.cancel()
    }

    private func readAnswer(_ position: DuelPosition, runID id: UUID, providerSource: ProviderSource) async {
        guard let contender = answers[position]?.contender else { return }
        let request = ChatRequest(
            model: contender.modelID,
            messages: ChatService.buildMessages(
                history: [ChatRequest.ChatMessage(role: "user", content: askedQuestion)],
                systemPrompt: Self.instructions
            ),
            systemPrompt: Self.instructions
        )
        let clock = ContinuousClock()
        let start = clock.now
        var text = ""
        var firstWord: Double?
        var cost: Double?
        // Rendering every token as Markdown is slow; see ChatService.
        var throttle = UpdateThrottle(interval: .milliseconds(100))

        do {
            let provider = try providerSource(contender)
            for try await chunk in await provider.chatStream(request: request) {
                if firstWord == nil, !chunk.delta.isEmpty {
                    firstWord = Self.seconds(clock.now - start)
                }
                text += chunk.delta
                cost = chunk.usage?.cost ?? cost
                if throttle.shouldFire(at: clock.now) {
                    update(position, runID: id) { $0.text = text }
                }
            }
            guard !Task.isCancelled else { return }
            let answer = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let total = Self.seconds(clock.now - start)
            update(position, runID: id) {
                $0.text = answer
                $0.firstWordSeconds = firstWord
                $0.totalSeconds = total
                $0.cost = cost
                $0.status = answer.isEmpty ? .failed("Sent an empty answer.") : .finished
            }
        } catch {
            guard !Task.isCancelled else { return }
            update(position, runID: id) {
                $0.text = text
                $0.status = Self.isRefusal(error) ? .declined : .failed(error.localizedDescription)
            }
        }
    }

    /// Changes one side, unless that side has ended or a newer duel replaced it.
    private func update(_ position: DuelPosition, runID id: UUID, _ change: (inout DuelAnswer) -> Void) {
        guard runID == id, var answer = answers[position], answer.status == .running else { return }
        change(&answer)
        answers[position] = answer
    }

    nonisolated private static func seconds(_ duration: Duration) -> Double {
        duration / .seconds(1)
    }

    nonisolated static func isRefusal(_ error: Error) -> Bool {
        // iOS 27 replaced GenerationError with LanguageModelError.
        if #available(iOS 27.0, *), let error = error as? LanguageModelError {
            switch error {
            case .guardrailViolation, .refusal: return true
            default: return false
            }
        }
        guard let error = error as? LanguageModelSession.GenerationError else { return false }
        switch error {
        case .guardrailViolation, .refusal: return true
        default: return false
        }
    }
}

enum DuelError: LocalizedError {
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .unsupported(let name): "\(name) can't take part in a duel yet."
        }
    }
}

extension AppState {
    /// A provider for one side of a duel. It is never cached, and it sends the
    /// exact model picked: "Prefer Free Models" would otherwise swap a paid model
    /// for its free version, and chats keep that setting untouched.
    func duelProvider(
        for contender: DuelContender,
        factory: ProviderFactory = .shared
    ) throws -> any LLMProvider {
        switch contender.provider {
        case .appleIntelligence:
            return factory.makeProvider(for: .appleIntelligence(AppleIntelligenceConfig()))
        case .openRouter:
            guard let config = duelOpenRouterConfiguration else { throw ProviderError.missingAPIKey }
            return factory.makeProvider(for: .openRouter(config))
        default:
            throw DuelError.unsupported(contender.name)
        }
    }

    var duelOpenRouterConfiguration: OpenRouterConfig? {
        var config = openRouterConfiguration
        config?.preferFreeModels = false
        return config
    }

    var isOpenRouterConnected: Bool {
        guard let config = openRouterConfiguration else { return false }
        return configuredProviderIds.contains(config.id.uuidString)
    }
}
