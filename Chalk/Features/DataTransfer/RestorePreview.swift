import ChalkCore
import SwiftUI

/// What a Chalk backup holds, and the choice between merging and replacing.
struct RestorePreview: View {
    let backup: ChalkBackup
    let currentWorkouts: Int
    let reachesOtherDevices: Bool
    let onRestore: (RestoreMode) -> Void

    @Environment(WorkoutSessionStore.self) private var session
    @Environment(\.confirm) private var confirm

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
                Button("Replace All My Data…", systemImage: "arrow.triangle.2.circlepath", role: .destructive, action: requestReplace)
                .foregroundStyle(session.active == nil ? Color.red : Color.secondary)
                .disabled(session.active != nil)
            } footer: {
                if session.active != nil {
                    Text("Finish or discard your current workout before replacing your data.")
                } else if reachesOtherDevices {
                    Text("Makes Chalk match this file exactly. This also replaces the data on your other devices that sync. A copy of your current data is saved first, so you can go back.")
                } else {
                    Text("Makes Chalk match this file exactly. A copy of your current data is saved first, so you can go back.")
                }
            }
        }
    }

    private func requestReplace() {
        confirm(
            Text("Replace all data in Chalk?"),
            message: reachesOtherDevices
                ? Text("^[\(currentWorkouts) workout](inflect: true) now in Chalk will be replaced by ^[\(backup.workouts.count) workout](inflect: true) from this file, also on your other devices that sync. A copy of your current data is saved first under Automatic Backups.")
                : Text("^[\(currentWorkouts) workout](inflect: true) now in Chalk will be replaced by ^[\(backup.workouts.count) workout](inflect: true) from this file. A copy of your current data is saved first under Automatic Backups."),
            button: "Replace Everything") { onRestore(.replace) }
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
