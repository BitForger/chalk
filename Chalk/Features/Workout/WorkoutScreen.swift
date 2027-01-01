import ChalkCore
import SwiftData
import SwiftUI

/// The workout in progress, and its summary once it is finished. Lies over the tabs.
struct WorkoutScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var summary: FinishedWorkoutSummary?
    @State private var viewedID: UUID?
    @State private var error: (any Error)?

    var body: some View {
        NavigationStack {
            ZStack {
                // Shows while the next screen fades in.
                Color(.systemBackground).ignoresSafeArea()
                if let workout = app.session.active {
                    ActiveWorkoutView(
                        workout: workout, app: app, onFinish: { summary = $0 },
                        onDiscardError: { app.discardError = $0 })
                        .id(workout.id)
                        .transition(.screen(reduceMotion: reduceMotion))
                } else if let summary {
                    // Not a sheet: iOS 27 drops one that opens while the question that ended the workout is closing.
                    WorkoutSummaryView(summary: summary, onView: { viewedID = summary.id }, onDone: close)
                        .transition(.screen(reduceMotion: reduceMotion))
                }
            }
            .animation(reduceMotion ? Motion.fade : Motion.screen, value: stage)
            // Here rather than on the summary, which goes away when Repeat starts a workout from the pushed screen.
            .navigationDestination(item: $viewedID) { id in
                HomeWorkoutView(id: id) { summary = nil }
            }
        }
        .onChange(of: stage) { _, stage in
            // Discarded, deleted from its summary, or finished on the watch.
            if stage == nil { close() }
        }
        .onChange(of: app.session.active?.id) { _, started in
            guard started != nil else { return }
            viewedID = nil
            summary = nil
        }
        // Picks up changes made to the workout after opening it from the summary.
        .task(id: viewedID) {
            // A summary of a workout that is not stored keeps saying so.
            guard viewedID == nil, let summary, summary.saveError == nil else { return }
            await refreshSummary(summary.id)
        }
        .errorAlert($error)
    }

    /// Which screen is shown. `nil` when there is nothing left to show.
    private enum Stage: Equatable { case active(UUID), summary(UUID) }

    private var stage: Stage? {
        if let workout = app.session.active { return .active(workout.id) }
        return summary.map { .summary($0.id) }
    }

    private func close() { app.router.isWorkoutOpen = false }

    /// The workout may have been edited or deleted since the summary was made.
    private func refreshSummary(_ id: UUID) async {
        do {
            var descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            guard let workout = try app.session.context.fetch(descriptor).first else { return summary = nil }
            let broken = try await WorkoutRecords.find(in: workout, container: app.container)
            guard summary?.id == id, !workout.wasDeleted else { return }
            summary = FinishedWorkoutSummary(workout, broken: broken, library: app.library, saveError: nil)
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }
}

#Preview(traits: .sampleData) {
    WorkoutScreen()
}
