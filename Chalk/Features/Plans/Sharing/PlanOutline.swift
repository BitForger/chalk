import ChalkCore
import SwiftUI

// What a plan file holds, shown the same way when adding it and in its Quick Look preview (`ChalkPreview`).

/// The plan's name and what it was made for.
struct PlanHeading: View {
    let file: PlanFile
    let dayCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(file.name)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text("^[\(dayCount) day](inflect: true) a week")
                .font(.headline)
            if let request = file.request {
                Text(request.goal.title)
                Text("About \(request.minutesPerWorkout) minutes each")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct PlanWeightsNote: View {
    var body: some View {
        Text("Weights aren’t included. You’ll find your starting weights in the first workout.")
    }
}

/// One day of the plan, for a list.
struct PlanDaySection: View {
    let day: RoutineDraft

    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        Section(day.name) {
            if !day.notes.isEmpty {
                Text(day.notes)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(day.exercises) { exercise in
                VStack(alignment: .leading, spacing: 6) {
                    RoutineExerciseSummary(
                        number: nil, exercise: exercise, supersetNumber: day.supersetNumber(of: exercise))
                    if library.isAvoided(exercise.exerciseID) {
                        // Not a `Label`, which would reserve a list's icon column.
                        HStack(spacing: 4) {
                            Image(systemName: "hand.raised.fill").accessibilityHidden(true)
                            Text("You avoid this exercise")
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.orange)
                    }
                }
            }
        }
    }
}

extension PlanGoal {
    var title: LocalizedStringKey {
        switch self {
        case .buildMuscle: "Build Muscle"
        case .getStronger: "Get Stronger"
        case .generalFitness: "General Fitness"
        }
    }
}
