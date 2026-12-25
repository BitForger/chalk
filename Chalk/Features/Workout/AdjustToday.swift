import ChalkCore
import SwiftUI

/// What the row and the workout's menu do to adjust today's workout.
struct AdjustToday {
    let editor: WorkoutEditor
    let prompt: CyclePrompt
    let unfocus: () -> Void

    var isLighter: Bool { editor.adjustment?.isLighter == true }
    var minutes: Int? { editor.adjustment?.minutes }

    func setLighter(_ isLighter: Bool) {
        apply(isLighter: isLighter, minutes: minutes)
        if isLighter { prompt.answer(.lighter) }
    }

    func setMinutes(_ minutes: Int?) {
        apply(isLighter: isLighter, minutes: minutes)
    }

    func undo() {
        apply(isLighter: false, minutes: nil)
    }

    private func apply(isLighter: Bool, minutes: Int?) {
        unfocus()
        editor.adjust(isLighter: isLighter, minutes: minutes)
    }

    /// The time limits, for a menu.
    var timePicker: some View {
        Picker("Time Limit", selection: Binding(get: { minutes }, set: setMinutes)) {
            Text("No Time Limit").tag(Int?.none)
            ForEach(SessionAdjuster.minuteChoices, id: \.self) { Text("\($0) Minutes").tag(Int?.some($0)) }
        }
        .pickerStyle(.inline)
    }
}
