import ChalkCore
import Foundation

/// What opens over the workout. The workout's screen presents these, because the screens in it come and go.
enum WorkoutSheet: Identifiable {
    case upNext, addExercises
    case plates(PlateCalculatorTarget)
    case avoid(AvoidTarget)

    /// The exercise the user asked to avoid, by its place in the workout.
    struct AvoidTarget: Hashable {
        let id: UUID
        let exerciseID: String
    }

    var id: String {
        switch self {
        case .upNext: "upNext"
        case .addExercises: "addExercises"
        case .plates(let target): "plates \(target.id)"
        case .avoid(let target): "avoid \(target.id)"
        }
    }
}

/// What the screens of a workout ask of `ActiveWorkoutView`, which owns the keyboard, the sheets and the questions.
struct WorkoutActions {
    let adjust: AdjustToday
    let show: (WorkoutSheet) -> Void
    let showDetails: (_ exerciseID: String) -> Void
    let tick: (WorkoutSet) -> Void
    /// Moves the keyboard, or closes it.
    let focus: (WorkoutEntryField?) -> Void
    let openRest: () -> Void
    let finish: () -> Void
    let discard: () -> Void
}
