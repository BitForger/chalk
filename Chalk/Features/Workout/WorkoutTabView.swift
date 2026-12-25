import ChalkCore
import SwiftData
import SwiftUI

struct WorkoutTabView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var summary: FinishedWorkoutSummary?
    @State private var viewedID: UUID?
    @State private var discardError: (any Error)?
    @State private var error: (any Error)?

    var body: some View {
        NavigationStack {
            ZStack {
                // Shows while the next screen fades in.
                Color(.systemGroupedBackground).ignoresSafeArea()
                if let workout = app.session.active {
                    ActiveWorkoutView(
                        workout: workout, app: app, onFinish: { summary = $0 },
                        onDiscardError: { discardError = $0 })
                        .id(workout.id)
                        .transition(.screen(reduceMotion: reduceMotion))
                } else if let summary {
                    // Not a sheet: iOS 27 drops one that opens while the question that ended the workout is closing.
                    WorkoutSummaryView(
                        summary: summary, onView: { viewedID = summary.id }, onDone: { self.summary = nil })
                        .transition(.screen(reduceMotion: reduceMotion))
                } else {
                    WorkoutStartView(discardError: discardError, onStartEmpty: startEmpty, onStartRoutine: start)
                        .transition(.screen(reduceMotion: reduceMotion))
                }
            }
            .animation(reduceMotion ? Motion.fade : Motion.screen, value: stage)
            // Here rather than on the summary, which goes away when Repeat starts a workout from the pushed screen.
            .navigationDestination(item: $viewedID) { id in
                HomeWorkoutView(id: id) { summary = nil }
            }
        }
        .onChange(of: app.session.active?.id) { _, started in
            guard started != nil else { return }
            viewedID = nil
            summary = nil
            discardError = nil
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: app.session.active?.id) { $0 == nil && $1 != nil }
        // Also runs when the tab comes back, which picks up changes made in History.
        .task(id: viewedID) {
            // A summary of a workout that is not stored keeps saying so.
            guard viewedID == nil, let summary, summary.saveError == nil else { return }
            await refreshSummary(summary.id)
        }
        .errorAlert($error)
    }

    /// Which screen the tab shows.
    private enum Stage: Equatable { case start, active(UUID), summary(UUID) }

    private var stage: Stage {
        if let workout = app.session.active { return .active(workout.id) }
        return summary.map { .summary($0.id) } ?? .start
    }

    /// The workout may have been edited or deleted since the summary was made.
    private func refreshSummary(_ id: UUID) async {
        do {
            var descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            guard let workout = try app.session.context.fetch(descriptor).first else { return summary = nil }
            let broken = try await WorkoutRecords.find(in: workout, container: app.container)
            guard summary?.id == id, !workout.isGone else { return }
            summary = FinishedWorkoutSummary(workout, broken: broken, library: app.library, saveError: nil)
        } catch is CancellationError {
        } catch {
            self.error = error
        }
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
