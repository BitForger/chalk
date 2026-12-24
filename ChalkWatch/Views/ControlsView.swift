import SwiftUI

struct ControlsView: View {
    @Environment(WatchModel.self) private var model
    /// Goes back to the current set.
    let onDone: () -> Void
    @State private var isFinishing = false
    @State private var isDiscarding = false

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                if model.workout?.rest != nil {
                    Button("Skip Rest", systemImage: "forward.end.fill") {
                        model.skipRest()
                        onDone()
                    }
                } else if model.manualRestSeconds != nil {
                    Button("Start Rest", systemImage: "timer") {
                        model.startRest()
                        onDone()
                    }
                }
                Button("Finish", systemImage: "checkmark") { isFinishing = true }
                    .tint(.accentColor)
                    .disabled(!hasCompletedSets)
                    .confirmationDialog("Finish workout?", isPresented: $isFinishing, titleVisibility: .visible) {
                        Button("Finish", action: model.finish)
                    } message: {
                        if let open = openSetCount, open > 0 {
                            Text("^[\(open) set](inflect: true) not completed will be removed.")
                        }
                    }
                Button("Discard", systemImage: "trash", role: .destructive) { isDiscarding = true }
                    .confirmationDialog("Discard workout?", isPresented: $isDiscarding, titleVisibility: .visible) {
                        Button("Discard", role: .destructive, action: model.discard)
                    } message: {
                        Text("This deletes everything you logged in this workout.")
                    }
                if model.waitingChangeCount > 0 {
                    Text("^[\(model.waitingChangeCount) change](inflect: true) waiting for iPhone. Nothing is lost.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private var hasCompletedSets: Bool { (model.workout?.completedSetCount ?? 0) > 0 }

    private var openSetCount: Int? {
        model.workout.map { workout in workout.exercises.reduce(0) { $0 + $1.sets.count } - workout.completedSetCount }
    }
}
