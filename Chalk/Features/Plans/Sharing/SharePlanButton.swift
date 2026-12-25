import ChalkCore
import SwiftData
import SwiftUI

/// Sends a plan as a file. Says first what goes with it and what stays.
struct SharePlanButton: View {
    let plan: TrainingPlan

    @State private var isPresented = false

    var body: some View {
        Button("Share Plan", systemImage: "square.and.arrow.up") { isPresented = true }
            .sheet(isPresented: $isPresented) { SharePlanSheet(plan: plan) }
    }
}

private struct SharePlanSheet: View {
    let plan: TrainingPlan

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        // The plan can be deleted in another window.
        let routines = plan.wasDeleted ? [] : (try? PlanStore(context: context).routines(of: plan)) ?? []
        let exercises = routines.flatMap(\.orderedExercises)
        let hasNotes = routines.contains { !$0.notes.isEmpty }
            || exercises.contains { exercise in
                !exercise.notes.isEmpty || library.definition(for: exercise.exerciseID).map {
                    $0.isCustom && !$0.instructions.isEmpty
                } ?? false
            }

        NavigationStack {
            List {
                Section {
                    Text("Send this plan to someone who has Chalk. They get its days, exercises, sets and reps.")
                    Label("Your weights and history are not included.", systemImage: "lock")
                    if hasNotes {
                        Label("The notes you wrote in this plan and its exercises are included.", systemImage: "note.text")
                    }
                }
                if !exercises.isEmpty {
                    Section {
                        ShareLink(
                            item: SharedPlan(id: plan.id, name: plan.name, container: context.container),
                            preview: SharePreview(plan.name)
                        ) {
                            Label("Send Plan File", systemImage: "square.and.arrow.up")
                        }
                    }
                } else {
                    Section { Text("This plan has no exercises to send yet.") }
                }
            }
            .navigationTitle("Share Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
