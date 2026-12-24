import ChalkCore
import SwiftUI

/// Takes the place of the workout once it is finished.
struct WorkoutSummaryView: View {
    let summary: FinishedWorkoutSummary
    let onDone: () -> Void

    @Environment(AppSettings.self) private var settings

    var body: some View {
        List {
            Section {
                LabeledContent("Duration", value: summary.duration.workoutLength)
                LabeledContent("Sets", value: summary.setCount.formatted())
                if summary.volumeKilograms > 0 {
                    LabeledContent("Volume", value: settings.weightUnit.volume(fromKilograms: summary.volumeKilograms))
                }
            } header: {
                if summary.saveError == nil {
                    Label("Workout Saved", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(.green)
                        .textCase(nil)
                }
            } footer: {
                if let saveError = summary.saveError {
                    Label(saveError.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
            if !summary.records.isEmpty {
                Section("New Records") {
                    ForEach(summary.records) { record in
                        Label {
                            VStack(alignment: .leading) {
                                Text(record.exerciseName)
                                Text(WorkoutRecordBook.names(of: record.kinds))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "trophy.fill").foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
        .navigationTitle(summary.title.isEmpty ? String(localized: "Workout") : summary.title)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
        }
    }
}
