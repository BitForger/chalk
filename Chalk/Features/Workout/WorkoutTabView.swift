import ChalkCore
import SwiftUI

struct WorkoutTabView: View {
    @Environment(AppModel.self) private var app
    @State private var summary: FinishedWorkoutSummary?
    @State private var error: (any Error)?

    var body: some View {
        NavigationStack {
            if let workout = app.session.active {
                ActiveWorkoutView(
                    workout: workout, app: app, onFinish: { summary = $0 }, onDiscardError: { error = $0 })
                    .id(workout.id)
            } else {
                WorkoutStartView(onStartEmpty: startEmpty, onStartRoutine: start)
            }
        }
        .sheet(item: $summary) { WorkoutSummaryView(summary: $0) }
        .errorAlert($error)
        #if DEBUG
        .task { WorkoutDemo.startIfRequested(app) }
        #endif
    }

    private func startEmpty() {
        do {
            try app.session.startEmpty(title: WorkoutStartView.suggestedTitle())
        } catch {
            self.error = error
        }
    }

    private func start(_ routine: Routine) {
        do {
            try app.session.start(routine)
        } catch {
            self.error = error
        }
    }
}

#Preview(traits: .sampleData) {
    WorkoutTabView()
}
