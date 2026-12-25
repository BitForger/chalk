import ChalkCore
import SwiftUI

// Views of their own, so that ticking a set redraws these and not the whole workout screen.

/// The muscle card of the workout in progress.
struct WorkoutMusclesSection: View {
    let workout: Workout
    let onShow: () -> Void

    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        let summary = MuscleLoadSummary(workout) { library.definition(for: $0) }
        Section {
            MuscleSummaryCard(
                summary: summary, showsProgress: true,
                // Digits of one width, so that a tick can't rewrap the line and move the rows below.
                lastLine: summary.plannedSets == 0 ? nil : Text(SetCount.progress(
                    done: Double(summary.doneSets), planned: Double(summary.plannedSets))).monospacedDigit(),
                action: onShow)
        }
    }
}

/// Follows the workout while open: sets can also be ticked on the watch.
struct WorkoutMusclesSheet: View {
    let workout: Workout

    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        MuscleSheet(summary: MuscleLoadSummary(workout) { library.definition(for: $0) }, showsProgress: true)
    }
}
