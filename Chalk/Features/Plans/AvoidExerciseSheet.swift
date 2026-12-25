import ChalkCore
import SwiftData
import SwiftUI

/// Stops suggesting an exercise and offers a swap for it in every plan that uses it.
struct AvoidExerciseSheet: View {
    let exerciseID: String
    /// Called with the chosen replacement, after the plans were changed.
    var onSwap: ((ExerciseDefinition) -> Void)?

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: PlanStore.sortOrder) private var plans: [TrainingPlan]
    @Query(sort: RoutineStore.sortOrder) private var routines: [Routine]
    @State private var outcome = ErrorThenAction()

    private var affectedPlans: [TrainingPlan] {
        plans.filter { plan in
            plan.days(in: routines).contains { day in
                day.orderedExercises.contains { $0.exerciseID == exerciseID }
            }
        }
    }

    var body: some View {
        let affected = affectedPlans
        // A caller that takes a replacement wants one even when no plan has the exercise.
        let offersReplacement = onSwap != nil || !affected.isEmpty
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(library.definition(for: exerciseID)?.name ?? String(localized: "This Exercise"))
                            .font(.headline)
                        Text("Chalk won’t suggest it again. You can undo this in Settings.")
                        Text("Sharp pain is a reason to stop and see a professional.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                if offersReplacement {
                    ReplacementSection(
                        exerciseID: exerciseID,
                        equipment: affected.isEmpty
                            ? Set(Equipment.allCases) : affected.reduce(into: []) { $0.formUnion($1.equipment) },
                        excluded: neighbors(in: affected),
                        footer: affected.isEmpty
                            ? "The replacement takes its place."
                            : "The replacement is used in every plan with this exercise. Weights start empty."
                    ) { avoid(replacingWith: $0) }
                }
                Section {
                    Button(offersReplacement ? "Avoid Without Replacing" : "Avoid Exercise") {
                        avoid(replacingWith: nil)
                    }
                }
            }
            .navigationTitle("Avoid Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            .errorAlert($outcome)
        }
    }

    /// What the workouts with this exercise already have.
    private func neighbors(in plans: [TrainingPlan]) -> Set<String> {
        let days = plans.flatMap { $0.days(in: routines) }.map { $0.orderedExercises.map(\.exerciseID) }
        return Set(days.filter { $0.contains(exerciseID) }.joined())
    }

    private func avoid(replacingWith replacement: ExerciseDefinition?) {
        let affected = affectedPlans
        outcome.attempt {
            // A failed save keeps its change in memory, so the other changes are made all the same.
            var failure: (any Error)?
            func apply(_ change: () throws -> Void) {
                do { try change() } catch { failure = error }
            }
            apply { try library.setAvoided(true, for: exerciseID) }
            if let replacement {
                let store = PlanStore(context: context)
                for plan in affected {
                    apply { try store.replaceExercise(exerciseID, with: replacement, in: plan) }
                }
            }
            if let failure { throw failure }
        } then: {
            if let replacement { onSwap?(replacement) }
            dismiss()
        }
    }
}

#Preview(traits: .sampleData) {
    AvoidExerciseSheet(exerciseID: "Barbell_Squat")
}
