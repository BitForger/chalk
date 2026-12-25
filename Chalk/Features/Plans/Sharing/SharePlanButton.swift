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

    @State private var isPreparing = false
    @State private var shareSheet = ShareSheet()
    @State private var error: (any Error)?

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
                        sendButton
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
        .errorAlert($error)
        .presentationDetents([.medium, .large])
    }

    private var sendButton: some View {
        Button(action: send) {
            // Both are always laid out, so that the row keeps its height at every text size.
            ZStack(alignment: .leading) {
                Label("Send Plan File", systemImage: "square.and.arrow.up")
                    .opacity(isPreparing ? 0 : 1)
                Label {
                    Text("Preparing File…")
                } icon: {
                    ProgressView()
                }
                .opacity(isPreparing ? 1 : 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ShareSheet.Anchor(sheet: shareSheet))
        }
        .accessibilityLabel(isPreparing ? Text("Preparing File…") : Text("Send Plan File"))
        .disabled(isPreparing)
    }

    private func send() {
        guard !isPreparing else { return }
        isPreparing = true
        shareSheet.prepare()
        AccessibilityNotification.Announcement(String(localized: "Preparing File…")).post()
        let shared = SharedPlan(id: plan.id, container: context.container)
        let name = plan.name
        Task {
            defer { isPreparing = false }
            do {
                // Lets the spinner reach the screen before reading the plan holds the main actor.
                try await Task.sleep(for: .milliseconds(100))
                let file = try await shared.writeFile()
                await shareSheet.present(file, title: name)
            } catch {
                self.error = error
            }
        }
    }
}
