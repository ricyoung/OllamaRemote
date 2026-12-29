import SwiftUI
import SwiftData

/// Model Duel: one question, two models, one vote.
struct DuelView: View {
    let session: DuelSession
    @Environment(\.dismiss) private var dismiss
    @State private var showScoreboard = false

    var body: some View {
        NavigationStack {
            Group {
                if session.phase == .setup {
                    DuelSetupView(session: session)
                } else {
                    DuelArenaView(session: session)
                }
            }
            .navigationTitle(session.phase == .setup ? "Model Duel" : session.askedQuestion)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    trailingButton
                }
            }
            .sheet(isPresented: $showScoreboard) {
                DuelScoreboardView()
            }
        }
    }

    @ViewBuilder
    private var trailingButton: some View {
        switch session.phase {
        case .setup:
            Button("Scoreboard", systemImage: "trophy") { showScoreboard = true }
        case .answering:
            Button("Stop", systemImage: "stop.fill") { session.reset(clearingQuestion: false) }
        case .voting, .revealed, .noContest:
            Button("New Duel", systemImage: "arrow.counterclockwise") {
                session.reset(clearingQuestion: session.phase != .noContest)
            }
        }
    }
}

// MARK: - The two answers

/// Shows both answers: one on each side of the Duo's fold, side by side on
/// iPad, and one at a time with an A/B switch where the screen is narrow.
struct DuelArenaView: View {
    let session: DuelSession
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @State private var visiblePosition: DuelPosition = .a

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                wideLayout
            } else {
                narrowLayout
            }
        }
        .onChange(of: session.phase) { _, phase in
            announce(phase)
        }
    }

    // Every control sits inside a pane, so nothing crosses the fold.
    @ViewBuilder
    private var wideLayout: some View {
        if #available(iOS 27.1, *) {
            ArrangementView {
                pane(.a)
            } secondary: {
                pane(.b)
            }
            .arrangementViewStyle(.split)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    pane(.a).frame(minWidth: 380)
                    Divider()
                    pane(.b).frame(minWidth: 380)
                }
                VStack(spacing: 0) {
                    pane(.a)
                    Divider()
                    pane(.b)
                }
            }
        }
    }

    private var narrowLayout: some View {
        VStack(spacing: 0) {
            Picker("Answer", selection: $visiblePosition) {
                ForEach(DuelPosition.allCases) { position in
                    Text("Answer \(position.letter)").tag(position)
                }
            }
            .pickerStyle(.segmented)
            .padding()

            pane(visiblePosition)
        }
    }

    private func pane(_ position: DuelPosition) -> some View {
        DuelAnswerPane(session: session, position: position, onVote: castVote)
    }

    private func castVote(_ vote: DuelVote) {
        guard let record = session.vote(vote) else { return }
        modelContext.insert(record)
        if appState.hapticsEnabled {
            HapticService.shared.success()
        }
    }

    private func announce(_ phase: DuelSession.Phase) {
        switch phase {
        case .voting:
            AccessibilityNotification.Announcement("Both answers are ready. Pick the better one.").post()
        case .noContest:
            AccessibilityNotification.Announcement("No contest. A model didn't answer.").post()
        case .setup, .answering, .revealed:
            break
        }
    }
}

/// One answer with its own vote buttons.
struct DuelAnswerPane: View {
    let session: DuelSession
    let position: DuelPosition
    let onVote: (DuelVote) -> Void

    var body: some View {
        if let answer = session.answers[position] {
            VStack(spacing: 0) {
                header(answer)
                ScrollView {
                    content(answer)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                footer(answer)
                    .padding()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Answer \(position.letter)")
        }
    }

    private func header(_ answer: DuelAnswer) -> some View {
        HStack {
            Text(session.showsIdentities ? answer.contender.name : "Answer \(position.letter)")
                .font(.headline)
                .lineLimit(2)
            Spacer()
            if session.phase == .revealed(position == .a ? .a : .b) {
                Label("Your pick", systemImage: "checkmark.seal.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)
            }
        }
        .padding([.horizontal, .top])
    }

    @ViewBuilder
    private func content(_ answer: DuelAnswer) -> some View {
        if session.phase == .answering && !session.showsIdentities {
            // Shown together once both are done: speed would give a model away.
            waiting("Both models are answering…")
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if !answer.text.isEmpty {
                    MarkdownTextView(content: answer.text)
                }
                switch answer.status {
                case .running:
                    if answer.text.isEmpty { waiting("Thinking…") }
                case .finished:
                    EmptyView()
                case .declined:
                    Label("This model declined to answer.", systemImage: "hand.raised")
                        .foregroundStyle(.secondary)
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func waiting(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func footer(_ answer: DuelAnswer) -> some View {
        switch session.phase {
        case .voting:
            VStack(spacing: 10) {
                Button {
                    onVote(position == .a ? .a : .b)
                } label: {
                    Text("\(position.letter) is better")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                HStack(spacing: 10) {
                    secondaryVote("Tie", .tie)
                    secondaryVote("Both bad", .bothBad)
                }
            }
            .controlSize(.large)
        case .revealed:
            VStack(alignment: .leading, spacing: 4) {
                if case .revealed(.tie) = session.phase { Text("You called it a tie.") }
                if case .revealed(.bothBad) = session.phase { Text("You said both were bad.") }
                Text(DuelFormat.stats(for: answer))
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .noContest:
            Text("Not scored, because a model didn't answer.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .setup, .answering:
            EmptyView()
        }
    }

    private func secondaryVote(_ title: String, _ vote: DuelVote) -> some View {
        Button {
            onVote(vote)
        } label: {
            Text(title)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }
}

enum DuelFormat {
    /// "First word 0.4 s · Finished 2.1 s · $0.00012"
    static func stats(for answer: DuelAnswer) -> String {
        var parts: [String] = []
        if let first = answer.firstWordSeconds {
            parts.append("First word \(seconds(first))")
        }
        if let total = answer.totalSeconds {
            parts.append("Finished \(seconds(total))")
        }
        parts.append(cost(of: answer))
        return parts.joined(separator: " · ")
    }

    static func seconds(_ value: Double) -> String {
        String(format: "%.1f s", value)
    }

    static func cost(of answer: DuelAnswer) -> String {
        if answer.contender.provider == .appleIntelligence { return "Free, on this device" }
        guard let cost = answer.cost else {
            return answer.contender.isFree ? "Free" : "Cost not reported"
        }
        return cost == 0 ? "Free" : String(format: "$%.5f", cost)
    }
}
