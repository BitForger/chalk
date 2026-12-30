#if DEBUG
import ChalkCore
import Foundation

/// About four weeks of a training partner: push, pull, legs and a run, getting a little heavier.
nonisolated enum SampleSharedWorkouts {
    private typealias Exercise = SharedWorkout.Exercise
    private typealias Set = SharedWorkout.Set

    static func make(now: Date, catalog: ExerciseCatalog = .bundled, calendar: Calendar = .current) -> [SharedWorkout] {
        let daysAgo = [1, 3, 5, 7, 8, 10, 12, 14, 16, 18, 20, 22]
        return daysAgo.enumerated().compactMap { index, days in
            // 0 for the oldest round of four workouts, 2 for the newest.
            let round = 2 - index / 4
            let day = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -days, to: now) ?? now)
            let (title, minutes, exercises): (String, Double, [Exercise]) = switch index % 4 {
            case 0: ("Push", 58, push(round, catalog))
            case 1: ("Pull", 63, pull(round, catalog))
            case 2: ("Morning Run", 31, run(round, catalog))
            default: ("Legs", 66, legs(round, catalog))
            }
            let hour = title == "Morning Run" ? 7 : 18
            guard let start = calendar.date(bySettingHour: hour, minute: index * 7 % 40, second: 0, of: day)
            else { return nil }
            return SharedWorkout(
                id: UUID(), title: title, startedAt: start,
                endedAt: start.addingTimeInterval((minutes + Double(index % 3) * 4) * 60), exercises: exercises)
        }
    }

    private static func push(_ round: Int, _ catalog: ExerciseCatalog) -> [Exercise] {
        let superset = UUID()
        return [
            exercise("Barbell_Bench_Press_-_Medium_Grip", catalog, sets: [
                Set(kindRaw: SetKind.warmUp.rawValue, weightKilograms: 40, reps: 8),
                lift(70 + 2.5 * Double(round), 6), lift(70 + 2.5 * Double(round), 6), lift(70 + 2.5 * Double(round), 5),
            ]),
            exercise(
                "Dumbbell_Shoulder_Press", catalog, superset: superset,
                sets: [lift(20, 10), lift(20, 9), lift(20, 8 + round)]),
            exercise(
                "Side_Lateral_Raise", catalog, superset: superset,
                sets: [lift(8, 15), lift(8, 14), lift(8, 12 + round)]),
            exercise("Triceps_Pushdown", catalog, sets: [
                lift(25, 12), lift(25, 11), Set(kindRaw: SetKind.drop.rawValue, weightKilograms: 17.5, reps: 12),
            ]),
        ]
    }

    private static func pull(_ round: Int, _ catalog: ExerciseCatalog) -> [Exercise] {
        [
            exercise("Pullups", catalog, sets: [8 + round, 7, 6].map { Set(kindRaw: working, reps: $0) }),
            exercise("Seated_Cable_Rows", catalog, sets: [10, 10, 9].map { lift(55 + 2.5 * Double(round), $0) }),
            // Not in the catalog, and nothing the user has.
            Exercise(
                exerciseID: "custom.sample-towel-row", name: "Towel Row",
                trackingRaw: TrackingStyle.weightAndReps.rawValue,
                primaryMusclesRaw: [Muscle.middleBack.rawValue, Muscle.forearms.rawValue],
                sets: [lift(30, 12), lift(30, 11), lift(30, 10)]),
            exercise("Barbell_Curl", catalog, sets: [lift(30, 10), lift(30, 9), lift(30, 8)]),
        ]
    }

    private static func legs(_ round: Int, _ catalog: ExerciseCatalog) -> [Exercise] {
        [
            exercise("Barbell_Squat", catalog, sets: [
                Set(kindRaw: SetKind.warmUp.rawValue, weightKilograms: 60, reps: 5),
                lift(95 + 5 * Double(round), 5), lift(95 + 5 * Double(round), 5), lift(95 + 5 * Double(round), 5),
            ]),
            exercise("Romanian_Deadlift", catalog, sets: [lift(80, 8), lift(80, 8), lift(80, 8)]),
            exercise("Plank", catalog, sets: [hold(60 + 10 * Double(round)), hold(50), hold(45)]),
        ]
    }

    private static func run(_ round: Int, _ catalog: ExerciseCatalog) -> [Exercise] {
        [
            exercise("Running_Outdoor", catalog, sets: [
                Set(kindRaw: working, durationSeconds: 1_790 - 45 * Double(round), distanceMeters: 5_000),
            ]),
        ]
    }

    private static let working = SetKind.working.rawValue

    private static func lift(_ weight: Double, _ reps: Int) -> Set {
        Set(kindRaw: working, weightKilograms: weight, reps: reps)
    }

    private static func hold(_ seconds: Double) -> Set { Set(kindRaw: working, durationSeconds: seconds) }

    private static func exercise(
        _ id: String, _ catalog: ExerciseCatalog, superset: UUID? = nil, sets: [Set]
    ) -> Exercise {
        let definition = catalog[id]
        return Exercise(
            exerciseID: id, name: definition?.name ?? id,
            trackingRaw: (definition?.tracking ?? .weightAndReps).rawValue,
            primaryMusclesRaw: definition?.primaryMuscles.map(\.rawValue) ?? [], supersetID: superset, sets: sets)
    }
}
#endif
