import ChalkCore
import SwiftData
import SwiftUI

/// Name, exercises and when the routine was last done.
struct RoutineRowLabel: View {
    let routine: Routine
    @Environment(ExerciseLibrary.self) private var library
    @Query private var lastWorkouts: [Workout]

    /// Whole days, so it reads "today" instead of a count of seconds that goes stale.
    private static let daysAgo = Date.RelativeFormatStyle(
        allowedFields: [.year, .month, .week, .day], presentation: .named)

    init(routine: Routine) {
        self.routine = routine
        let id: UUID? = routine.id
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.routineID == id && $0.endedAt != nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        _lastWorkouts = Query(descriptor)
    }

    private var summary: String {
        routine.orderedExercises
            .map { library.definition(for: $0.exerciseID)?.name ?? $0.exerciseName }
            .joined(separator: " · ") // names contain commas
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(routine.name)
                .font(.headline)
            Text(summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if let last = lastWorkouts.first {
                Text("Last done \(last.startedAt, format: Self.daysAgo)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("Not done yet")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
