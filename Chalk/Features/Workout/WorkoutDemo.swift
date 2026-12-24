#if DEBUG
import ChalkCore
import Foundation

/// Debug launch arguments for trying the live workout without the exercise picker.
/// `-workout-demo` starts one with an exercise of each tracking style, `-workout-demo-large` one with 12 × 5 sets.
enum WorkoutDemo {
    static func startIfRequested(_ app: AppModel) {
        let arguments = ProcessInfo.processInfo.arguments
        let isLarge = arguments.contains("-workout-demo-large")
        guard isLarge || arguments.contains("-workout-demo"), app.session.active == nil else { return }
        do {
            let workout = try app.session.startEmpty(title: "Demo Workout")
            var definitions = ["Barbell_Squat", "Pullups", "Plank", "Running_Treadmill"].compactMap(app.library.definition)
            if isLarge {
                definitions += app.library.all.filter { $0.equipment == .barbell && $0.tracking == .weightAndReps }.prefix(8)
            }
            for definition in definitions {
                let exercise = try app.session.addExercise(definition, to: workout)
                for _ in 1..<(isLarge ? 5 : 2) { try app.session.addSet(to: exercise) }
            }
        } catch {
            assertionFailure("Could not start the demo workout: \(error)")
        }
    }
}
#endif
