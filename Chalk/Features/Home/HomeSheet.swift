import ChalkCore
import Foundation

/// What Home opens over its content.
///
/// The screen itself presents these, never one of its tiles or rows. iOS can make those anew while the app is in
/// the background, and a sheet that belongs to one then starts over empty, together with everything typed into it.
enum HomeSheet: Identifiable {
    case newRoutine
    case editRoutine(Routine)
    /// An unsaved routine from before the app was closed, when what it was opened for is not at hand.
    case unsavedRoutine(UnsavedRoutine.Source)
    case newPlan
    case reviewPlan(TrainingPlan)

    enum ID: Hashable {
        case newRoutine, editRoutine(UUID), unsavedRoutine(UnsavedRoutine.Source)
        case newPlan, reviewPlan(UUID)
    }

    var id: ID {
        switch self {
        case .newRoutine: .newRoutine
        case .editRoutine(let routine): .editRoutine(routine.id)
        case .unsavedRoutine(let source): .unsavedRoutine(source)
        case .newPlan: .newPlan
        case .reviewPlan(let plan): .reviewPlan(plan.id)
        }
    }
}
