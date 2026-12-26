import ChalkCore
import Foundation

/// What the Workout tab opens over its list.
///
/// The list itself presents these, never one of its rows. iOS can make rows anew while the app is in the background,
/// and a sheet that belongs to a row then starts over empty, together with everything typed into it.
enum WorkoutStartSheet: Identifiable {
    case newRoutine
    case routine(Routine)
    case editRoutine(Routine)
    /// An unsaved routine from before the app was closed, when what it was opened for is not at hand.
    case unsavedRoutine(UnsavedRoutine.Source)
    case newPlan
    case plan(TrainingPlan)
    case reviewPlan(TrainingPlan)

    enum ID: Hashable {
        case newRoutine, routine(UUID), editRoutine(UUID), unsavedRoutine(UnsavedRoutine.Source)
        case newPlan, plan(UUID), reviewPlan(UUID)
    }

    var id: ID {
        switch self {
        case .newRoutine: .newRoutine
        case .routine(let routine): .routine(routine.id)
        case .editRoutine(let routine): .editRoutine(routine.id)
        case .unsavedRoutine(let source): .unsavedRoutine(source)
        case .newPlan: .newPlan
        case .plan(let plan): .plan(plan.id)
        case .reviewPlan(let plan): .reviewPlan(plan.id)
        }
    }
}
