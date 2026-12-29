import Foundation
import FoundationModels
import SwiftData
import Testing
@testable import OllamaRemoteFeature

// MARK: - OpenRouter usage

@Suite("OpenRouter usage after the finish reason")
struct OpenRouterUsageTests {
    private let answer = #"data: {"choices":[{"delta":{"content":"Hi"},"finish_reason":"stop"}]}"#
    private let usage = #"data: {"choices":[{"delta":{"content":""},"finish_reason":"stop"}],"usage":{"prompt_tokens":10,"completion_tokens":4,"total_tokens":14,"cost":0.00012}}"#

    @Test("Waiting for usage keeps the text and reports tokens and cost")
    func readsUsage() throws {
        var parser = OpenAIStreamParser(waitsForUsage: true)
        let first = try #require(try parser.consume(answer))
        #expect(first.delta == "Hi")
        #expect(!first.isFinished)
        #expect(parser.answerIsComplete)

        let last = try #require(try parser.consume(usage))
        #expect(last.isFinished)
        #expect(last.delta.isEmpty)
        #expect(last.usage?.completionTokens == 4)
        #expect(last.usage?.cost == 0.00012)
        #expect(parser.endOfStream() == nil)
    }

    @Test("Usage missing: [DONE] still ends the stream")
    func doneWithoutUsage() throws {
        var parser = OpenAIStreamParser(waitsForUsage: true)
        _ = try parser.consume(answer)
        #expect(try parser.consume("data: [DONE]")?.isFinished == true)
    }

    @Test("Other servers still end at the finish reason")
    func defaultEndsAtFinishReason() throws {
        var parser = OpenAIStreamParser()
        #expect(try parser.consume(answer)?.isFinished == true)
    }
}

// MARK: - Duel engine

private struct FakeFailure: LocalizedError {
    var errorDescription: String? { "server down" }
}

/// Replays canned chunks, then ends, throws, or never ends.
private actor FakeProvider: LLMProvider {
    enum Ending { case finish, fail, hang }

    let configuration: AnyProviderConfiguration = .appleIntelligence(AppleIntelligenceConfig())
    private let chunks: [StreamChunk]
    private let ending: Ending

    init(_ text: String, cost: Double? = nil, ending: Ending = .finish) {
        let usage = StreamChunk.TokenUsage(promptTokens: 1, completionTokens: 1, totalTokens: 2, cost: cost)
        self.chunks = [
            StreamChunk(delta: text, isFinished: false),
            StreamChunk(delta: "", isFinished: true, usage: usage),
        ]
        self.ending = ending
    }

    func testConnection() async throws -> Bool { true }
    func fetchModels() async throws -> [LLMModel] { [] }
    func chat(request: ChatRequest) async throws -> ChatResponse { throw FakeFailure() }
    func cancelCurrentRequest() {}

    func chatStream(request: ChatRequest) -> AsyncThrowingStream<StreamChunk, Error> {
        AsyncThrowingStream { continuation in
            switch ending {
            case .finish:
                chunks.forEach { continuation.yield($0) }
                continuation.finish()
            case .fail:
                continuation.finish(throwing: FakeFailure())
            case .hang:
                break
            }
        }
    }
}

private let apple = DuelContender.appleIntelligence
private let cloud = DuelContender(provider: .openRouter, modelID: "vendor/model", name: "Cloud", isFree: false)

@Suite("Duel Session")
@MainActor
struct DuelSessionTests {
    private func makeSession(timeout: Duration = .seconds(10)) -> DuelSession {
        let session = DuelSession(timeout: timeout, screenAwake: ScreenAwakeService { _ in })
        session.question = " Why is the sky blue? "
        return session
    }

    @Test("Both answers finish, stay anonymous, then reveal on the vote")
    func blindDuel() async throws {
        let session = makeSession()
        let task = try #require(session.start(apple, against: cloud, swapSides: true) { contender in
            contender == apple ? FakeProvider("From Apple") : FakeProvider("From cloud", cost: 0.5)
        })
        #expect(!session.showsIdentities)
        await task.value

        #expect(session.phase == .voting)
        #expect(!session.showsIdentities)
        #expect(session.answers[.a]?.contender == cloud)
        #expect(session.answers[.a]?.cost == 0.5)
        #expect(session.answers[.b]?.text == "From Apple")

        let record = try #require(session.vote(.a))
        #expect(record.question == "Why is the sky blue?")
        #expect(record.firstModelID == cloud.id)
        #expect(session.showsIdentities)
        #expect(session.vote(.b) == nil, "A duel is voted on once")
    }

    @Test("An open duel shows names from the start")
    func openDuel() async throws {
        let session = makeSession()
        session.isBlind = false
        let task = session.start(apple, against: cloud) { _ in FakeProvider("Hi") }
        #expect(session.showsIdentities)
        await task?.value
    }

    @Test("One failure keeps the other answer and isn't scored")
    func oneSideFails() async {
        let session = makeSession()
        await session.start(apple, against: cloud, swapSides: false) { contender in
            contender == apple ? FakeProvider("Fine") : FakeProvider("", ending: .fail)
        }?.value

        #expect(session.phase == .noContest)
        #expect(session.answers[.a]?.status == .finished)
        #expect(session.answers[.b]?.status == .failed("server down"))
        #expect(session.vote(.a) == nil)
    }

    @Test("Apple's refusals on iOS 26 count as declining, other errors don't")
    func refusals() {
        let context = LanguageModelSession.GenerationError.Context(debugDescription: "test")
        #expect(DuelSession.isRefusal(LanguageModelSession.GenerationError.guardrailViolation(context)))
        #expect(DuelSession.isRefusal(LanguageModelSession.GenerationError.refusal(.init(transcriptEntries: []), context)))
        #expect(!DuelSession.isRefusal(LanguageModelSession.GenerationError.rateLimited(context)))
        #expect(!DuelSession.isRefusal(FakeFailure()))
    }

    @Test("Apple's refusals on iOS 27 count as declining, other errors don't")
    @available(iOS 27.0, *)
    func refusalsOnIOS27() {
        #expect(DuelSession.isRefusal(LanguageModelError.guardrailViolation(.init(debugDescription: "test"))))
        #expect(DuelSession.isRefusal(LanguageModelError.refusal(.init(explanation: "no", debugDescription: "test"))))
        #expect(!DuelSession.isRefusal(LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "test"))))
    }

    @Test("An empty answer isn't scored")
    func emptyAnswer() async {
        let session = makeSession()
        await session.start(apple, against: cloud) { contender in
            FakeProvider(contender == apple ? "Fine" : "  ")
        }?.value
        #expect(session.phase == .noContest)
    }

    @Test("A model that never answers times out")
    func timeout() async {
        // The timeout covers both sides, and the whole suite shares the main
        // actor, so the side that does answer needs room to finish.
        let session = makeSession(timeout: .seconds(5))
        await session.start(apple, against: cloud, swapSides: false) { contender in
            contender == apple ? FakeProvider("Fine") : FakeProvider("", ending: .hang)
        }?.value
        #expect(session.phase == .noContest)
        #expect(session.answers[.a]?.status == .finished)
        #expect(session.answers[.b]?.status == .failed("Took too long to answer."))
    }

    @Test("Stopping returns to the question and ignores late answers")
    func stop() async {
        let session = makeSession()
        let task = session.start(apple, against: cloud) { _ in FakeProvider("", ending: .hang) }
        session.reset(clearingQuestion: false)
        await task?.value
        #expect(session.phase == .setup)
        #expect(session.answers.isEmpty)
        #expect(!session.question.isEmpty)
    }

    @Test("A blank question or the same model twice doesn't start")
    func invalidStart() {
        let session = makeSession()
        #expect(session.start(apple, against: apple) { _ in FakeProvider("Hi") } == nil)
        session.question = "  "
        #expect(session.start(apple, against: cloud) { _ in FakeProvider("Hi") } == nil)
        #expect(session.phase == .setup)
    }

    @Test("Duels send the exact model picked, whatever Prefer Free Models says")
    func ignoresFreeOnly() throws {
        let suite = "duel-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let appState = AppState(settingsStore: SettingsStore(defaults: defaults))

        #expect(appState.openRouterConfiguration?.preferFreeModels == true)
        #expect(appState.duelOpenRouterConfiguration?.preferFreeModels == false)
        #expect(appState.openRouterConfiguration?.preferFreeModels == true, "Chats keep the setting")
    }
}

// MARK: - History and scoreboard

@Suite("Duel Records")
@MainActor
struct DuelRecordTests {
    private func record(_ vote: DuelVote) -> DuelRecord {
        DuelRecord(
            question: "Q",
            isBlind: true,
            first: DuelAnswer(contender: apple, status: .finished, text: "one"),
            second: DuelAnswer(contender: cloud, status: .finished, text: "two"),
            vote: vote
        )
    }

    @Test("Wins count for the pick; ties and both-bad count as duels only")
    func standings() {
        let standings = DuelScoreboard.standings(from: [record(.a), record(.a), record(.b), record(.tie), record(.bothBad)])
        #expect(standings.map(\.name) == ["Apple Intelligence", "Cloud"])
        #expect(standings.map(\.wins) == [2, 1])
        #expect(standings.map(\.duels) == [5, 5])
        #expect(standings.allSatisfy { $0.winRate == nil })
    }

    @Test("A percentage appears at ten duels")
    func percentage() {
        let standings = DuelScoreboard.standings(from: (0..<10).map { record($0 < 7 ? .a : .b) })
        #expect(standings.first?.winRate == 0.7)
    }

    @Test("Auto-delete removes old text but keeps the score")
    func retention() throws {
        let container = try ModelContainer(
            for: Conversation.self, Message.self, DuelRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let old = record(.a)
        old.createdAt = Date(timeIntervalSinceNow: -40 * 86_400)
        let recent = record(.b)
        context.insert(old)
        context.insert(recent)

        DuelRecord.removeOldText(olderThanDays: 0, in: context)
        #expect(old.hasText)

        DuelRecord.removeOldText(olderThanDays: 30, in: context)
        #expect(!old.hasText)
        #expect(old.firstAnswer.isEmpty)
        #expect(recent.hasText)
        #expect(DuelScoreboard.standings(from: [old, recent]).map(\.duels) == [2, 2])
    }

    @Test("Clear All Conversations deletes duels too and drops the open one")
    func clearHistory() throws {
        let suite = "duel-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let appState = AppState(settingsStore: SettingsStore(defaults: defaults))
        let container = try ModelContainer(
            for: Conversation.self, Message.self, DuelRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        context.insert(Conversation(title: "Chat"))
        context.insert(record(.a))
        try context.save()
        appState.duelSession.question = "Private question"

        appState.clearHistory(in: context)

        #expect(try context.fetchCount(FetchDescriptor<Conversation>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<DuelRecord>()) == 0)
        #expect(appState.duelSession.question.isEmpty)
    }

    @Test("A store made before duels existed opens with its chats intact")
    func upgradesExistingStore() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "chats.store")

        do {
            let before = try ModelContainer(
                for: Conversation.self, Message.self,
                configurations: ModelConfiguration(url: url)
            )
            before.mainContext.insert(Conversation(title: "Old chat"))
            try before.mainContext.save()
        }

        let after = try ModelContainer(
            for: Conversation.self, Message.self, DuelRecord.self,
            configurations: ModelConfiguration(url: url)
        )
        let chats = try after.mainContext.fetch(FetchDescriptor<Conversation>())
        #expect(chats.map(\.title) == ["Old chat"])
        #expect(try after.mainContext.fetchCount(FetchDescriptor<DuelRecord>()) == 0)
    }
}
