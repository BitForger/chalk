#if DEBUG
import ChalkCore
import Foundation

/// Drives the app in the simulator, where the watch cannot be tapped from a script.
///
/// `-demo 1` shows a sample workout without a phone, `-demo store` the one in the App Store pictures.
/// `-script "wait 5, complete, weight 2, reps -1, next, rest, skip, lighter, usual, finish"` performs actions.
/// `-page controls|set|metrics` and `-list 1` choose what is open first.
enum WatchDebugScript {
    static var isForStorePictures: Bool { UserDefaults.standard.string(forKey: "demo") == "store" }

    static func runIfAsked(on model: WatchModel) {
        let defaults = UserDefaults.standard
        if isForStorePictures {
            model.receive(storeState)
        } else if defaults.bool(forKey: "demo") {
            model.receive(demoState)
        }
        guard let script = defaults.string(forKey: "script") else { return }
        Task {
            for step in script.split(separator: ",") {
                let words = step.split(separator: " ").map(String.init)
                let number = words.count > 1 ? Double(words[1]) ?? 0 : 0
                switch words.first {
                case "wait": try? await Task.sleep(for: .seconds(number))
                case "complete": model.toggleCompleted()
                case "weight": model.adjust(.weight, by: Int(number))
                case "reps": model.adjust(.reps, by: Int(number))
                case "next": model.moveSelection(by: 1)
                case "rest": model.startRest()
                case "skip": model.skipRest()
                case "lighter": model.setLighter(true)
                case "usual": model.setLighter(false)
                case "finish": model.finish()
                case "discard": model.discard()
                default: assertionFailure("Unknown step \(step)")
                }
            }
        }
    }

    /// The same Leg Day as `SampleData.fillForStore`.
    private static var storeState: WatchState {
        func exercise(_ name: String, _ pounds: Double, sets: Int, reps: Int, done: Int = 0) -> WorkoutSnapshot.Exercise {
            func values(_ pounds: Double, _ reps: Int?) -> WatchSetValues {
                WatchSetValues(weightKilograms: pounds * WeightUnit.kilogramsPerPound, reps: reps)
            }
            return .init(
                id: UUID(), name: name, tracking: .weightAndReps, restSeconds: 120,
                sets: (0..<sets).map { index in
                    .init(
                        id: UUID(), values: values(pounds, reps), previous: values(pounds - 10, reps),
                        targetRepsLower: reps, targetRepsUpper: reps, isCompleted: index < done)
                })
        }
        return WatchState(revision: Int(Date.now.timeIntervalSince1970 * 1000), workout: WorkoutSnapshot(
            id: UUID(), title: "Leg Day", startedAt: .now.addingTimeInterval(-760),
            units: DisplayUnits(weight: .pounds, usesMiles: true), isLighter: false,
            exercises: [
                exercise("Barbell Squat", 225, sets: 4, reps: 5, done: 2),
                exercise("Romanian Deadlift", 185, sets: 3, reps: 8),
                exercise("Leg Press", 320, sets: 3, reps: 10),
                exercise("Standing Calf Raises", 140, sets: 3, reps: 12),
            ]))
    }

    private static var demoState: WatchState {
        func sets(_ weight: Double, done: Int, advised: Double? = nil) -> [WorkoutSnapshot.Set] {
            (0..<4).map { index in
                .init(
                    id: UUID(), kind: index == 0 ? .warmUp : .working,
                    values: WatchSetValues(weightKilograms: index == 0 ? 20 : weight, reps: index < done ? 5 : nil),
                    previous: WatchSetValues(weightKilograms: index == 0 ? 20 : weight - 2.5, reps: 5),
                    advised: index == 0 ? nil : advised.map { WatchSetValues(weightKilograms: $0, reps: 5) },
                    targetRepsLower: 5, targetRepsUpper: 8, isCompleted: index < done)
            }
        }
        return WatchState(revision: Int(Date.now.timeIntervalSince1970 * 1000), workout: WorkoutSnapshot(
            id: UUID(), title: "Workout A", startedAt: .now.addingTimeInterval(-1_500),
            units: DisplayUnits(weight: .kilograms, usesMiles: false), isLighter: false,
            exercises: [
                .init(id: UUID(), name: "Barbell Squat", tracking: .weightAndReps, restSeconds: 120, sets: sets(82.5, done: 2)),
                .init(id: UUID(), name: "Barbell Bench Press - Medium Grip", tracking: .weightAndReps, restSeconds: 120,
                    advice: .init(weightKilograms: 62.5, message: "You hit 8 reps on every set. Try 2.5 kg more."),
                    sets: sets(61.25, done: 0, advised: 62.5)),
                .init(id: UUID(), name: "Plank", tracking: .duration, restSeconds: 60, sets: [.init(id: UUID(), previous: WatchSetValues(durationSeconds: 60))]),
                .init(id: UUID(), name: "Running, Treadmill", tracking: .distanceAndDuration, sets: [.init(id: UUID(), previous: WatchSetValues(durationSeconds: 1_500, distanceMeters: 5_000))]),
            ]))
    }
}
#endif
