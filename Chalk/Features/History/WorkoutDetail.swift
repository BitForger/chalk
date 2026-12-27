import ChalkCore
import Foundation

/// A finished workout as the detail screen shows it. Being a value, it stays valid while the screen
/// closes after the workout has been deleted.
struct WorkoutDetail: Equatable {
    struct Line: Equatable, Identifiable {
        let id: UUID
        /// Position among the sets that are not warm-ups. `nil` for a warm-up.
        let number: Int?
        let kind: SetKind
        let rpe: Double?
        let values: SetValues
        let isCompleted: Bool
    }

    struct Exercise: Equatable, Identifiable {
        let id: UUID
        let exerciseID: String
        let name: String
        let notes: String
        let style: TrackingStyle
        let sets: [Line]
    }

    /// One exercise, or the neighbouring exercises of a superset.
    struct Group: Equatable, Identifiable {
        var exercises: [Exercise]
        var id: UUID { exercises[0].id }
        var isSuperset: Bool { exercises.count > 1 }
    }

    let title: String
    let notes: String
    /// With the exercises, what decides the cover.
    let routineID: UUID?
    let startedAt: Date
    let endedAt: Date
    let duration: TimeInterval
    let volumeKilograms: Double
    let completedSetCount: Int
    let muscles: MuscleLoadSummary
    let groups: [Group]

    var exerciseIDs: [String] { groups.flatMap(\.exercises).map(\.exerciseID) }

    init(_ workout: Workout, library: ExerciseLibrary) {
        let exercises = workout.orderedExercises
        title = WorkoutTitle.text(
            title: workout.title, startedAt: workout.startedAt,
            primaryMuscles: exercises.flatMap { library.definition(for: $0).primaryMuscles })
        routineID = workout.routineID
        notes = workout.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        startedAt = workout.startedAt
        endedAt = workout.endedAt ?? workout.startedAt
        duration = workout.duration ?? 0
        volumeKilograms = workout.totalVolumeKilograms
        completedSetCount = workout.completedSets.count
        // Only what was done, as in the numbers above the card. An imported workout can hold sets that were not.
        muscles = MuscleLoadSummary(exercises: exercises.map { exercise in
            (definition: library.definition(for: exercise),
             sets: exercise.orderedSets.filter(\.isCompleted).map { (kind: $0.kind, isCompleted: true) })
        })

        var groups: [Group] = []
        var previousSuperset: UUID?
        for exercise in exercises {
            let shown = Exercise(exercise, definition: library.definition(for: exercise))
            if let superset = exercise.supersetID, superset == previousSuperset {
                groups[groups.count - 1].exercises.append(shown)
            } else {
                groups.append(Group(exercises: [shown]))
            }
            previousSuperset = exercise.supersetID
        }
        self.groups = groups
    }

    /// Readable plain text for sharing.
    func shareText(weightUnit: WeightUnit, distanceUnit: DistanceUnit) -> String {
        var summary = [
            String(localized: "Duration: \(duration.workoutLength)"),
            String(localized: "Sets: \(completedSetCount)"),
        ]
        if volumeKilograms > 0 {
            summary.append(String(localized: "Volume: \(weightUnit.volume(fromKilograms: volumeKilograms))"))
        }
        var blocks = [[title, startedAt.formatted(date: .complete, time: .shortened), summary.joined(separator: " · ")]]
        if !notes.isEmpty { blocks.append([notes]) }
        for group in groups {
            for exercise in group.exercises {
                var lines = [group.isSuperset ? String(localized: "\(exercise.name) (superset)") : exercise.name]
                if !exercise.notes.isEmpty { lines.append(exercise.notes) }
                for set in exercise.sets where set.isCompleted {
                    let values = set.values.text(
                        style: exercise.style, weightUnit: weightUnit, distanceUnit: distanceUnit)
                    let label = set.number.map { "\($0.formatted())." } ?? "\(SetKind.warmUp.name):"
                    lines.append(([label, values] + (set.captions(records: []).map { "(\($0))" }.map { [$0] } ?? []))
                        .joined(separator: " "))
                }
                blocks.append(lines)
            }
        }
        return blocks.map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
    }
}

extension WorkoutDetail.Exercise {
    init(_ exercise: WorkoutExercise, definition: ExerciseDefinition) {
        var number = 0
        let sets = exercise.orderedSets.map { set in
            if set.kind != .warmUp { number += 1 }
            return WorkoutDetail.Line(
                id: set.id, number: set.kind == .warmUp ? nil : number, kind: set.kind, rpe: set.rpe,
                values: SetValues(set), isCompleted: set.isCompleted)
        }
        self.init(
            id: exercise.id, exerciseID: exercise.exerciseID, name: definition.name,
            notes: exercise.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            style: SetValues.style(for: sets.map(\.values), preferred: definition.tracking), sets: sets)
    }
}

extension WorkoutDetail.Line {
    /// The small print of a set: its type if special, effort, and any records. `nil` when there is none.
    func captions(records: [RecordKind]) -> String? {
        var parts: [String] = []
        if kind == .drop || kind == .failure { parts.append(kind.name) }
        if let rpe { parts.append(String(localized: "RPE \(rpe.formatted(.number.precision(.fractionLength(0...1))))")) }
        parts += records.map(\.name)
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}
