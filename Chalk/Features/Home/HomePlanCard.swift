import ChalkCore
import SwiftData
import SwiftUI

/// A plan on Home: its next workout, and the offer of a review when it is time for one.
struct HomePlanCard: View {
    let plan: TrainingPlan
    let onStart: (Routine) -> Void
    let onReview: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    /// Watched only so that the next workout moves on when one is finished.
    @Query private var newestFinished: [Workout]

    init(plan: TrainingPlan, onStart: @escaping (Routine) -> Void, onReview: @escaping () -> Void) {
        self.plan = plan
        self.onStart = onStart
        self.onReview = onReview
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        _newestFinished = Query(descriptor)
    }

    var body: some View {
        if !plan.wasDeleted {
            VStack(spacing: 8) {
                if let next {
                    NextWorkoutCard(
                        planName: plan.name, routine: next, minutes: plan.request?.minutesPerWorkout,
                        openHint: "Opens the plan", onOpen: open, onStart: { onStart(next) })
                } else {
                    // Every one of its routines has been deleted.
                    Button(action: open) {
                        Text(plan.name)
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(18)
                            .background(.fill.quaternary, in: .rect(cornerRadius: 24))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the plan")
                }
                PlanReviewOffer(plan: plan, onReview: onReview)
            }
        }
    }

    private var next: Routine? {
        // Reading `newestFinished` here is what ties the card to it.
        _ = newestFinished.first?.endedAt
        return try? PlanStore(context: context).nextRoutine(in: plan)
    }

    private func open() { router.homePath.append(.plan(plan.id)) }
}
