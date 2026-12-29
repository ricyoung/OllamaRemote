import Foundation
import SwiftData

/// A duel the user voted on. Every property is a plain value so adding this
/// model leaves existing chat stores readable without a migration plan.
@Model
public final class DuelRecord {
    @Attribute(.unique) public var id: UUID
    public var createdAt: Date
    public var question: String
    public var isBlind: Bool
    public var voteRaw: String

    public var firstModelID: String
    public var firstName: String
    public var firstAnswer: String
    public var firstTotalSeconds: Double?
    public var firstCost: Double?

    public var secondModelID: String
    public var secondName: String
    public var secondAnswer: String
    public var secondTotalSeconds: Double?
    public var secondCost: Double?

    public var vote: DuelVote { DuelVote(rawValue: voteRaw) ?? .tie }

    /// False once the retention setting has removed the question and answers.
    public var hasText: Bool { !question.isEmpty }

    init(question: String, isBlind: Bool, first: DuelAnswer, second: DuelAnswer, vote: DuelVote) {
        self.id = UUID()
        self.createdAt = Date()
        self.question = question
        self.isBlind = isBlind
        self.voteRaw = vote.rawValue
        self.firstModelID = first.contender.id
        self.firstName = first.contender.name
        self.firstAnswer = first.text
        self.firstTotalSeconds = first.totalSeconds
        self.firstCost = first.cost
        self.secondModelID = second.contender.id
        self.secondName = second.contender.name
        self.secondAnswer = second.text
        self.secondTotalSeconds = second.totalSeconds
        self.secondCost = second.cost
    }

    /// Applies the app's auto-delete setting: old questions and answers go, the
    /// result stays so the scoreboard keeps counting. Zero days means keep all.
    @MainActor
    static func removeOldText(olderThanDays days: Int, in context: ModelContext, now: Date = Date()) {
        guard days > 0,
              let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: now) else { return }
        let old = FetchDescriptor<DuelRecord>(
            predicate: #Predicate { $0.createdAt < cutoff && $0.question != "" }
        )
        do {
            for record in try context.fetch(old) {
                record.question = ""
                record.firstAnswer = ""
                record.secondAnswer = ""
            }
        } catch {
            let message = "Removing old duels failed: \(error.localizedDescription)"
            Task {
                await DiagnosticsStore.shared.record(category: "duel", level: .warning, message: message)
            }
        }
    }
}
