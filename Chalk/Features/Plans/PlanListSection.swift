import ChalkCore
import SwiftData
import SwiftUI

/// The user's plans as a `Section`, for the list on the Workout tab.
struct PlanListSection: View {
    /// Called when the user starts a workout from a plan.
    let onStart: (Routine) -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: PlanStore.sortOrder) private var plans: [TrainingPlan]
    @Query(sort: RoutineStore.sortOrder) private var routines: [Routine]
    /// Watched only so that the next workout moves on when one is finished.
    @Query private var newestFinished: [Workout]
    /// Watched so that the offer of a review goes once it is answered.
    @Query private var reviews: [PlanReview]
    @State private var reviewing: TrainingPlan?
    @State private var isBuilding = false
    @State private var openPlan: TrainingPlan?
    /// What the plan screen asked for, done once it has closed.
    @State private var exit: (plan: TrainingPlan, action: PlanExit)?
    @State private var error: (any Error)?

    init(onStart: @escaping (Routine) -> Void) {
        self.onStart = onStart
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        _newestFinished = Query(descriptor)
    }

    var body: some View {
        Section("Plan") {
            ForEach(plans) { plan in
                PlanRow(
                    plan: plan, next: next(in: plan), due: due(plan),
                    onOpen: { openPlan = plan }, onStart: onStart, onReview: { reviewing = plan })
            }
            // Presentation is attached to this row, which stays when a plan is deleted.
            Button(plans.isEmpty ? "Build a Plan" : "New Plan", systemImage: plans.isEmpty ? "wand.and.stars" : "plus") {
                isBuilding = true
            }
            .sheet(isPresented: $isBuilding) { PlanBuilderSheet() }
            .sheet(item: $openPlan, onDismiss: finishExit) { plan in
                PlanDetailView(plan: plan) { exit = (plan, $0) }
            }
            .sheet(item: $reviewing) { PlanReviewSheet(plan: $0) }
            .errorAlert($error)
        }
    }

    private func next(in plan: TrainingPlan) -> Routine? {
        // Reading `newestFinished` here is what ties the row to it.
        _ = newestFinished.first?.endedAt
        return try? PlanStore(context: context).nextRoutine(in: plan)
    }

    /// The plan's milestone, when it is time to offer a review.
    private func due(_ plan: TrainingPlan) -> PlanMilestone? {
        // Reading these is what ties the row to them.
        _ = reviews.map(\.reviewedAt)
        _ = newestFinished.first?.endedAt
        let milestone = try? PlanStore(context: context).milestone(of: plan)
        return milestone?.isDue == true ? milestone : nil
    }

    private func finishExit() {
        guard let exit else { return }
        self.exit = nil
        switch exit.action {
        case .start(let routine):
            onStart(routine)
        case .delete:
            do {
                try withAnimation { try PlanStore(context: context).delete(exit.plan) }
            } catch {
                self.error = error
            }
        }
    }
}

/// A plan's name, what comes next, and a button that starts it.
private struct PlanRow: View {
    let plan: TrainingPlan
    let next: Routine?
    let due: PlanMilestone?
    let onOpen: () -> Void
    let onStart: (Routine) -> Void
    let onReview: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if !plan.wasDeleted {
            VStack(alignment: .leading, spacing: 12) {
                Button(action: onOpen) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(plan.name)
                                .font(.headline)
                            if let next {
                                Text("Next: \(next.name)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        // The largest text needs the whole width for the name.
                        if !typeSize.isAccessibilitySize {
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the plan")
                if let next {
                    Button { onStart(next) } label: {
                        Text("Start \(next.name)")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity, minHeight: 30)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                if let due { review(due) }
            }
            .padding(.vertical, 4)
        }
    }

    /// One quiet line. Starting stays the main thing to do.
    private func review(_ milestone: PlanMilestone) -> some View {
        let summary = Text(milestone.summary)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        let button = Button(action: onReview) {
            Text("What’s Next?")
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 30)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        return ViewThatFits(in: .horizontal) {
            HStack {
                summary
                Spacer(minLength: 8)
                button
            }
            VStack(alignment: .leading, spacing: 4) {
                summary
                    .fixedSize(horizontal: false, vertical: true)
                button
            }
        }
    }
}

#Preview(traits: .sampleData) {
    NavigationStack {
        List { PlanListSection { _ in } }
            .navigationTitle("Workout")
    }
}
