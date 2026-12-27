import ChalkCore
import SwiftData
import SwiftUI

/// Offers to look back at a plan that has been going for a while. Quiet: starting stays the main thing to do.
struct PlanReviewOffer: View {
    let plan: TrainingPlan
    let onReview: () -> Void

    @Environment(\.modelContext) private var context
    /// Watched so that the offer goes once it is answered, and comes with the workout that makes it due.
    @Query private var reviews: [PlanReview]
    @Query private var newestFinished: [Workout]

    init(plan: TrainingPlan, onReview: @escaping () -> Void) {
        self.plan = plan
        self.onReview = onReview
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        _newestFinished = Query(descriptor)
    }

    var body: some View {
        if let due {
            ViewThatFits(in: .horizontal) {
                HStack {
                    summary(due)
                    Spacer(minLength: 8)
                    button
                }
                VStack(alignment: .leading, spacing: 8) {
                    summary(due).fixedSize(horizontal: false, vertical: true)
                    button
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12)
            .padding(.leading, 18)
            .padding(.trailing, 12)
            .background(.fill.quaternary, in: .rect(cornerRadius: 24))
        }
    }

    private func summary(_ milestone: PlanMilestone) -> some View {
        Text(milestone.summary).font(.subheadline.weight(.medium))
    }

    private var button: some View {
        Button("What’s Next?", action: onReview)
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
    }

    /// The plan's milestone, when it is time to offer a review.
    private var due: PlanMilestone? {
        // Reading these is what ties the offer to them.
        _ = reviews.map(\.reviewedAt)
        _ = newestFinished.first?.endedAt
        guard !plan.wasDeleted else { return nil }
        let milestone = try? PlanStore(context: context).milestone(of: plan)
        return milestone?.isDue == true ? milestone : nil
    }
}
