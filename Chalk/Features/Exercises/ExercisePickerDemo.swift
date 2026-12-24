#if DEBUG
import ChalkCore
import SwiftUI

/// Opens the picker on its own and shows what it returned. Only with the launch argument `-exercise-picker-demo`.
struct ExercisePickerDemo: View {
    static let isEnabled = ProcessInfo.processInfo.arguments.contains("-exercise-picker-demo")

    @State private var mode: Mode?
    @State private var calls = 0
    @State private var result = ""

    private enum Mode: Identifiable {
        case multiple, single
        var id: Self { self }
    }

    var body: some View {
        Menu("Picker Demo", systemImage: "ladybug") {
            Button("Pick Several") { mode = .multiple }
            Button("Pick One") { mode = .single }
            Text(verbatim: "Calls: \(calls). \(result)")
        }
        .sheet(item: $mode) { mode in
            ExercisePicker(allowsMultipleSelection: mode == .multiple) { picked in
                calls += 1
                result = picked.map(\.name).joined(separator: ", ")
            }
        }
    }
}
#endif
