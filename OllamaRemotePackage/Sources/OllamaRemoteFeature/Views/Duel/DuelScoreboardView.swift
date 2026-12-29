import SwiftUI
import SwiftData

/// How each model has done, and the duels behind it.
struct DuelScoreboardView: View {
    @Query(sort: \DuelRecord.createdAt, order: .reverse) private var records: [DuelRecord]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            List {
                if !records.isEmpty {
                    Section {
                        ForEach(DuelScoreboard.standings(from: records)) { standing in
                            standingRow(standing)
                        }
                    } header: {
                        Text("Scoreboard")
                    } footer: {
                        Text("Your own votes on this device. Percentages appear after \(DuelStanding.minimumDuelsForPercentage) duels.")
                    }

                    Section("History") {
                        ForEach(records) { record in
                            if record.hasText {
                                NavigationLink {
                                    DuelRecordView(record: record)
                                } label: {
                                    recordRow(record)
                                }
                            } else {
                                recordRow(record)
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets { modelContext.delete(records[index]) }
                        }
                    }

                    Section {
                        Button("Clear Duel History", role: .destructive) { confirmClear = true }
                    }
                }
            }
            .overlay {
                if records.isEmpty {
                    ContentUnavailableView(
                        "No Duels Yet",
                        systemImage: "trophy",
                        description: Text("Vote on a duel and the winner shows up here.")
                    )
                }
            }
            .navigationTitle("Duels")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Clear Duel History", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear", role: .destructive) {
                    for record in records { modelContext.delete(record) }
                }
            } message: {
                Text("This deletes every duel and resets the scoreboard.")
            }
        }
    }

    private func standingRow(_ standing: DuelStanding) -> some View {
        HStack {
            Text(standing.name)
            Spacer()
            VStack(alignment: .trailing) {
                Text("\(standing.wins) of \(standing.duels) won")
                if let rate = standing.winRate {
                    Text(rate, format: .percent.precision(.fractionLength(0)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func recordRow(_ record: DuelRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.hasText ? record.question : "Question deleted")
                .lineLimit(2)
                .foregroundStyle(record.hasText ? .primary : .secondary)
            Text(record.resultLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct DuelRecordView: View {
    let record: DuelRecord

    var body: some View {
        List {
            Section("Question") {
                Text(record.question)
            }
            Section(record.firstName) {
                MarkdownTextView(content: record.firstAnswer)
            }
            Section(record.secondName) {
                MarkdownTextView(content: record.secondAnswer)
            }
            Section("Result") {
                Text(record.resultLabel)
            }
        }
        .navigationTitle(record.createdAt.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension DuelRecord {
    var resultLabel: String {
        switch vote {
        case .a: "\(firstName) beat \(secondName)"
        case .b: "\(secondName) beat \(firstName)"
        case .tie: "\(firstName) and \(secondName) tied"
        case .bothBad: "\(firstName) and \(secondName): both bad"
        }
    }
}
