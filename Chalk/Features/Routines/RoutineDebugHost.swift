#if DEBUG
import ChalkCore
import SwiftData
import SwiftUI

/// Stands in for the Workout tab while testing routines. It shows the active workout's stored targets as plain text.
struct RoutineDebugHost: View {
    @Environment(WorkoutSessionStore.self) private var session
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse)
    private var finished: [Workout]
    @State private var error: (any Error)?

    var body: some View {
        NavigationStack {
            List {
                if let workout = session.active {
                    Section("Active: \(workout.title)") {
                        ForEach(workout.orderedExercises) { exercise in
                            Text(verbatim: describe(exercise)).font(.footnote)
                        }
                        Button("Finish All Sets") { perform { try finish(workout) } }
                        Button("Discard") { perform { try session.discard() } }
                    }
                }
                RoutineListSection { routine in perform { try session.start(routine) } }
                if let last = finished.first {
                    Section("Last Finished: \(last.title)") { SaveAsRoutineButton(workout: last) }
                }
            }
            .navigationTitle("Workout")
            .errorAlert($error)
        }
    }

    private func finish(_ workout: Workout) throws {
        for set in workout.orderedExercises.flatMap(\.orderedSets) { try session.setCompleted(true, set) }
        try session.finish()
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error }
    }

    private func describe(_ exercise: WorkoutExercise) -> String {
        let sets = exercise.orderedSets.map { set in
            "\(set.kindRaw) kg=\(set.weightKilograms.map { "\($0)" } ?? "-")"
                + " reps=\(set.targetRepsLower ?? 0)-\(set.targetRepsUpper ?? 0)"
                + " s=\(set.durationSeconds ?? 0) m=\(set.distanceMeters ?? 0)"
        }
        let superset = exercise.supersetID.map { " [superset \($0.uuidString.prefix(4))]" } ?? ""
        return ([exercise.exerciseName + superset] + sets).joined(separator: "\n")
    }
}

/// A few exercises of every tracking style.
struct RoutineDebugPicker: View {
    let onPick: ([ExerciseDefinition]) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(ExerciseLibrary.self) private var library

    private static let ids = [
        "Barbell_Squat", "Barbell_Bench_Press_-_Medium_Grip", "Pullups", "Plank", "Running_Treadmill",
    ]

    var body: some View {
        NavigationStack {
            List(Self.ids.compactMap(library.definition(for:))) { exercise in
                Button(exercise.name) { pick([exercise]) }
            }
            .navigationTitle("Debug Picker")
            .toolbar { Button("Add All") { pick(Self.ids.compactMap(library.definition(for:))) } }
        }
    }

    private func pick(_ exercises: [ExerciseDefinition]) {
        onPick(exercises)
        dismiss()
    }
}

#Preview("Debug Host", traits: .sampleData) {
    RoutineDebugHost()
}
#endif
