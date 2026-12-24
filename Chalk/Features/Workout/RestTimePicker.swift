import ChalkCore
import SwiftUI

/// Chooses how long to rest after this exercise, in every workout.
struct RestTimePicker: View {
    let exercise: WorkoutExercise
    let editor: WorkoutEditor

    @Environment(AppSettings.self) private var settings

    private static let choices: [Double] = [0, 30, 45, 60, 90, 120, 150, 180, 240, 300]

    var body: some View {
        let current = editor.restSeconds(for: exercise)
        let selection = Binding(get: { current }, set: { editor.setRestSeconds($0, for: exercise) })
        // Keeps a value set elsewhere selectable.
        let choices = Set(Self.choices + [current].compactMap(\.self)).sorted()
        Picker("Rest Time", systemImage: "timer", selection: selection) {
            Text("Default (\(settings.defaultRestSeconds.clock))").tag(Double?.none)
            ForEach(choices, id: \.self) { seconds in
                Text(seconds == 0 ? String(localized: "Off") : seconds.clock).tag(Double?.some(seconds))
            }
        }
        .pickerStyle(.menu)
    }
}
