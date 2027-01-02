import ChalkCore
import SwiftData
import SwiftUI

/// Makes routines from imported workouts, one at a time. For a history without a pattern Chalk could find.
struct RoutinesFromWorkoutsView: View {
    let onDone: () -> Void

    @Query private var workouts: [Workout]
    @Query(sort: RoutineStore.sortOrder) private var routines: [Routine]
    @State private var chosen: Workout?

    init(onDone: @escaping () -> Void) {
        self.onDone = onDone
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.importID != nil && $0.endedAt != nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 50
        _workouts = Query(descriptor)
    }

    var body: some View {
        List {
            if !routines.isEmpty {
                Section("Your Routines") {
                    ForEach(routines) { routine in
                        if !routine.wasDeleted { Label(routine.name, systemImage: "checkmark.circle") }
                    }
                }
            }
            Section {
                ForEach(workouts) { workout in
                    if !workout.wasDeleted { WorkoutChoiceRow(workout: workout) { chosen = workout } }
                }
            } header: {
                Text("Imported Workouts")
            } footer: {
                Text("Later you can do this with any workout in History: open it and choose Save as Routine.")
            }
        }
        .navigationTitle("Choose a Workout")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
        }
        .sheet(item: $chosen) { RoutineEditorView(workout: $0) }
    }
}

private struct WorkoutChoiceRow: View {
    let workout: Workout
    let onChoose: () -> Void

    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        let definitions = workout.orderedExercises.map { library.definition(for: $0) }
        Button(action: onChoose) {
            VStack(alignment: .leading, spacing: 2) {
                Text(WorkoutTitle.text(
                    title: workout.title, startedAt: workout.startedAt,
                    primaryMuscles: definitions.flatMap(\.primaryMuscles)))
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                Text(workout.startedAt.recentDay)
                Text(definitions.map(\.name).formatted(.list(type: .and, width: .narrow)))
            }
            .font(.subheadline)
            .foregroundStyle(Color.secondary)
            .multilineTextAlignment(.leading)
        }
        .accessibilityHint("Makes a routine from it")
    }
}
