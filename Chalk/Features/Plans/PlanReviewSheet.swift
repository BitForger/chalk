import ChalkCore
import SwiftData
import SwiftUI

/// How a plan has gone, and whether to carry on with it, freshen it or change its focus.
/// Present it as a sheet; it brings its own navigation stack.
struct PlanReviewSheet: View {
    let plan: TrainingPlan

    var body: some View {
        NavigationStack {
            if !plan.wasDeleted {
                PlanReviewContent(plan: plan)
            }
        }
        .confirmationHost()
    }
}

/// What the sheet shows, read once when it opens so that nothing moves while the user decides.
private struct PlanReviewFacts {
    var milestone: PlanMilestone
    var lifts: [PlanLiftGain]
    var days: [RoutineDraft]
    var freshening: PlanRefresher.Result
}

private struct PlanReviewContent: View {
    let plan: TrainingPlan

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(ExerciseLibrary.self) private var library
    @Environment(AppSettings.self) private var settings
    @State private var facts: PlanReviewFacts?
    @State private var isFreshening = false
    @State private var isChangingFocus = false
    @State private var isReplaced = false
    @State private var outcome = ErrorThenAction()

    var body: some View {
        List {
            if let facts {
                progress(facts)
                Section {
                    choice("Keep Going", "Nothing changes.", action: keepGoing)
                }
                Section {
                    if facts.freshening.swaps.isEmpty {
                        ChoiceLabel(
                            title: "Freshen Exercises",
                            detail: "There’s little to swap in this plan, so there’s nothing to freshen.",
                            isAvailable: false)
                    } else {
                        choice("Freshen Exercises", "Swap some smaller exercises. Your main lifts stay.") {
                            isFreshening = true
                        }
                    }
                }
                Section {
                    choice("Change Focus", "Answer the questions again for a new set of workouts.") {
                        isChangingFocus = true
                    }
                }
            }
        }
        .navigationTitle("What’s Next?")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(facts?.milestone.isDue == true ? "Later" : "Close") { dismiss() }
            }
        }
        .navigationDestination(isPresented: $isFreshening) {
            if let facts {
                PlanFreshenView(plan: plan, days: facts.days, freshening: facts.freshening) { dismiss() }
            }
        }
        .sheet(isPresented: $isChangingFocus, onDismiss: closeIfReplaced) {
            PlanBuilderSheet(replacing: plan) { isReplaced = true }
        }
        .errorAlert($outcome)
        .onAppear(perform: load)
    }

    @ViewBuilder
    private func progress(_ facts: PlanReviewFacts) -> some View {
        if facts.milestone.workouts > 0 {
            Section {
                Text(facts.milestone.summary)
                    .font(.headline)
            }
        }
        if !facts.lifts.isEmpty {
            Section {
                ForEach(facts.lifts) { lift in
                    let from = settings.weightUnit.string(fromKilograms: lift.fromKilograms)
                    let to = settings.weightUnit.string(fromKilograms: lift.toKilograms)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(library.definition(for: lift.exerciseID)?.name ?? lift.name)
                        Text("\(from) → \(to)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("From \(from) to \(to)")
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("Lifts That Went Up")
            } footer: {
                Text("Your heaviest set in the same rep range, first time and latest.")
            }
        }
    }

    private func choice(
        _ title: LocalizedStringKey, _ detail: LocalizedStringKey, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ChoiceLabel(title: title, detail: detail)
        }
    }

    private func load() {
        guard facts == nil, !plan.wasDeleted else { return }
        let store = PlanStore(context: context)
        outcome.attempt {
            let milestone = try store.milestone(of: plan)
            facts = PlanReviewFacts(
                milestone: milestone,
                lifts: try store.liftsUp(in: plan, workouts: milestone.workouts),
                days: try store.drafts(of: plan),
                freshening: try store.freshening(
                    of: plan, avoiding: library.unsuggestedIDs, definition: { library.definition(for: $0) }))
        } then: {}
    }

    private func keepGoing() {
        outcome.attempt {
            try PlanStore(context: context).markReviewed(plan)
        } then: {
            dismiss()
        }
    }

    /// Waits for the builder to be gone, so that closing this sheet too is not lost.
    private func closeIfReplaced() {
        if isReplaced { dismiss() }
    }
}

private struct ChoiceLabel: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    var isAvailable = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
                .foregroundStyle(isAvailable ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary))
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Due", traits: .sampleData) {
    PlanReviewPreview()
}

#Preview("Nothing to Swap", traits: .sampleData) {
    PlanReviewPreview(mainLiftsOnly: true)
}

/// Adds a plan with two months of workouts, then shows its review.
private struct PlanReviewPreview: View {
    var mainLiftsOnly = false

    @Environment(\.modelContext) private var context
    @State private var plan: TrainingPlan?

    var body: some View {
        Group {
            if let plan { PlanReviewSheet(plan: plan) }
        }
        .task {
            plan = try? PlanReviewSample.add(to: context, mainLiftsOnly: mainLiftsOnly)
        }
    }
}
#endif
