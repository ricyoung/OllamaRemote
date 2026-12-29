import Foundation

/// Each model's record across the user's duels.
struct DuelStanding: Identifiable, Equatable {
    let id: String
    let name: String
    var wins = 0
    var duels = 0

    /// Too few duels say little, so no percentage until there are ten.
    static let minimumDuelsForPercentage = 10

    var winRate: Double? {
        guard duels >= Self.minimumDuelsForPercentage else { return nil }
        return Double(wins) / Double(duels)
    }
}

enum DuelScoreboard {
    /// Models with a win rate first, best rate on top; then the rest by wins.
    @MainActor
    static func standings(from records: [DuelRecord]) -> [DuelStanding] {
        var byID: [String: DuelStanding] = [:]

        func add(id: String, name: String, won: Bool) {
            var standing = byID[id] ?? DuelStanding(id: id, name: name)
            standing.duels += 1
            if won { standing.wins += 1 }
            byID[id] = standing
        }

        for record in records {
            add(id: record.firstModelID, name: record.firstName, won: record.vote == .a)
            add(id: record.secondModelID, name: record.secondName, won: record.vote == .b)
        }

        return byID.values.sorted { lhs, rhs in
            let left = lhs.winRate ?? -1
            let right = rhs.winRate ?? -1
            if left != right { return left > right }
            if lhs.wins != rhs.wins { return lhs.wins > rhs.wins }
            if lhs.duels != rhs.duels { return lhs.duels < rhs.duels }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}
