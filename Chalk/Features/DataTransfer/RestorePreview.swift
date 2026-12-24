import ChalkCore
import SwiftUI

/// What a Chalk backup holds, and the choice between merging and replacing.
struct RestorePreview: View {
    let backup: ChalkBackup
    let currentWorkouts: Int
    let onRestore: (RestoreMode) -> Void

    @Environment(WorkoutSessionStore.self) private var session
    @State private var isConfirmingReplace = false

    var body: some View {
        Form {
            Section("In This File") {
                LabeledContent("Saved", value: backup.createdAt, format: .dateTime.day().month().year().hour().minute())
                LabeledContent("Workouts", value: backup.workouts.count, format: .number)
                if let dates = backup.dateRange { DateRangeRow(dates: dates) }
                LabeledContent("Routines", value: backup.routines.count, format: .number)
                LabeledContent("Custom Exercises", value: backup.customExercises.count, format: .number)
                if backup.hasWorkoutInProgress {
                    Label("Includes a workout that was still in progress", systemImage: "figure.strengthtraining.traditional")
                        .font(.subheadline)
                }
            }
            Section {
                Button("Merge with My Data", systemImage: "arrow.triangle.merge") { onRestore(.merge) }
            } footer: {
                Text("Adds what’s missing. Everything already in Chalk stays as it is, and nothing is added twice.")
            }
            Section {
                Button("Replace All My Data…", systemImage: "arrow.triangle.2.circlepath", role: .destructive) {
                    isConfirmingReplace = true
                }
                .foregroundStyle(session.active == nil ? Color.red : Color.secondary)
                .disabled(session.active != nil)
                .confirmationDialog("Replace all data in Chalk?", isPresented: $isConfirmingReplace, titleVisibility: .visible) {
                    Button("Replace Everything", role: .destructive) { onRestore(.replace) }
                } message: {
                    Text("^[\(currentWorkouts) workout](inflect: true) now in Chalk will be replaced by ^[\(backup.workouts.count) workout](inflect: true) from this file. A copy of your current data is saved first under Automatic Backups.")
                }
            } footer: {
                Text(session.active == nil
                    ? "Makes Chalk match this file exactly. A copy of your current data is saved first, so you can go back."
                    : "Finish or discard your current workout before replacing your data.")
            }
        }
    }
}

struct DateRangeRow: View {
    let dates: ClosedRange<Date>

    var body: some View {
        LabeledContent("Dates") {
            Text("\(dates.lowerBound, format: .dateTime.day().month().year()) – \(dates.upperBound, format: .dateTime.day().month().year())")
        }
    }
}
