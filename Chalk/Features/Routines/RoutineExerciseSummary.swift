import ChalkCore
import SwiftUI

/// One exercise and its targets on the routine's page, like a song on an album.
struct RoutineExerciseSummary: View {
    /// Its place in the workout, or `nil` where that says nothing.
    let number: Int?
    let exercise: RoutineDraft.Exercise
    let supersetNumber: Int?
    /// Whether to show what the next workout starts with, as filled in by `ProgressionReader`.
    var showsNext = false

    @Environment(ExerciseLibrary.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize

    private var tracking: TrackingStyle {
        library.definition(for: exercise.exerciseID)?.tracking ?? exercise.fallbackTracking
    }

    private var lines: [String] { RoutineTargetText.lines(for: exercise.sets, tracking: tracking) }

    var body: some View {
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize {
                if let number {
                    Text(number, format: .number)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 16)
                        .accessibilityHidden(true)
                }
                ExerciseTile(exerciseID: exercise.exerciseID)
            }
            VStack(alignment: .leading, spacing: 2) {
                if let supersetNumber { RoutineSupersetLabel(number: supersetNumber) }
                Text(library.definition(for: exercise.exerciseID)?.name ?? exercise.name)
                    .font(.headline)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if showsNext, let next = RoutineTargetText.next(for: exercise.sets, tracking: tracking, unit: settings.weightUnit) {
                    Text(next)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                if !exercise.notes.isEmpty {
                    Text(exercise.notes)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.vertical, number == nil ? 0 : 9)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
