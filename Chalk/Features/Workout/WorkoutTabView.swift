import ChalkCore
import SwiftUI

struct WorkoutTabView: View {
    @Environment(AppModel.self) private var app
    @State private var summary: FinishedWorkoutSummary?
    @State private var discardError: (any Error)?
    @State private var error: (any Error)?

    var body: some View {
        NavigationStack {
            if let workout = app.session.active {
                ActiveWorkoutView(
                    workout: workout, app: app, onFinish: { summary = $0 }, onDiscardError: { discardError = $0 })
                    .id(workout.id)
            } else if let summary {
                // Not a sheet or an alert: iOS 27 drops those while the dialog that ended the workout is closing.
                WorkoutSummaryView(summary: summary) { self.summary = nil }
            } else {
                WorkoutStartView(discardError: discardError, onStartEmpty: startEmpty, onStartRoutine: start)
            }
        }
        .onChange(of: app.session.active?.id) { _, started in
            guard started != nil else { return }
            summary = nil
            discardError = nil
        }
        .errorAlert($error)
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
