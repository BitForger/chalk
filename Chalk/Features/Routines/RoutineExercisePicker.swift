import ChalkCore
import SwiftUI

/// The shared exercise picker. Debug builds launched with `-debug-routine-picker` get a plain list instead,
/// so routines can be tested without it.
struct RoutineExercisePicker: View {
    let onPick: ([ExerciseDefinition]) -> Void

    var body: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-debug-routine-picker") {
            RoutineDebugPicker(onPick: onPick)
        } else {
            ExercisePicker(onPick: onPick)
        }
        #else
        ExercisePicker(onPick: onPick)
        #endif
    }
}
