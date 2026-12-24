import ChalkCore
import SwiftUI

/// One exercise and its targets, read-only.
struct RoutineExerciseSummary: View {
    let exercise: RoutineDraft.Exercise
    let supersetNumber: Int?

    @Environment(ExerciseLibrary.self) private var library
    @Environment(AppSettings.self) private var settings

    private var lines: [String] {
        let tracking = library.definition(for: exercise.exerciseID)?.tracking ?? exercise.fallbackTracking
        return RoutineTargetText.lines(for: exercise.sets, tracking: tracking, unit: settings.weightUnit)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let supersetNumber { RoutineSupersetLabel(number: supersetNumber) }
            Text(library.definition(for: exercise.exerciseID)?.name ?? exercise.name)
                .font(.headline)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !exercise.notes.isEmpty {
                Text(exercise.notes)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
