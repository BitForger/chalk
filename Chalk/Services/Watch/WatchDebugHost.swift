#if DEBUG
import ChalkCore
import SwiftData
import SwiftUI

/// Runs the watch connection without the rest of the app: launch with `-watch-debug`.
/// It switches the watch on and covers the app with a plain list of the workout and the watch settings.
struct WatchDebugHost: View {
    let watch: WatchService
    let session: WorkoutSessionStore
    let restTimer: RestTimer
    @State private var error: (any Error)?

    static func showIfAsked(
        watch: WatchService, session: WorkoutSessionStore, restTimer: RestTimer, settings: AppSettings
    ) {
        guard ProcessInfo.processInfo.arguments.contains("-watch-debug") else { return }
        settings.usesWatch = true
        settings.savesToHealth = true
        Task {
            let host = UIHostingController(rootView: NavigationStack {
                WatchDebugHost(watch: watch, session: session, restTimer: restTimer)
            }.environment(settings))
            host.modalPresentationStyle = .fullScreen
            for _ in 0..<50 {
                try? await Task.sleep(for: .milliseconds(200))
                let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                guard let root = scenes.first?.keyWindow?.rootViewController else { continue }
                return root.present(host, animated: false)
            }
        }
    }

    var body: some View {
        List {
            if let workout = session.active {
                Section(workout.title) {
                    LabeledContent("Recorder", value: workout.healthRecorder.rawValue)
                    if let end = restTimer.endDate, end > .now {
                        LabeledContent("Rest") { Text(timerInterval: Date.now...end) }
                    }
                    Button("Finish") { attempt { try session.finish() } }
                    Button("Discard", role: .destructive) { attempt { try session.discard() } }
                }
                ForEach(workout.orderedExercises) { exercise in
                    Section(exercise.exerciseName) {
                        ForEach(exercise.orderedSets) { set in
                            Button {
                                attempt { try session.setCompleted(!set.isCompleted, set) }
                            } label: {
                                Label(
                                    "\(set.weightKilograms ?? 0, format: .number) kg × \(set.reps ?? 0)",
                                    systemImage: set.isCompleted ? "checkmark.circle.fill" : "circle")
                            }
                        }
                    }
                }
            } else {
                Button("Start Workout") {
                    attempt {
                        let routines = try session.context.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.sortIndex)]))
                        if let routine = routines.first { try session.start(routine) }
                    }
                }
                LastWorkout(session: session, attempt: attempt)
            }
            NavigationLink("Watch Settings") { WatchSettingsForm(watch: watch) }
        }
        .navigationTitle("Watch Debug")
        .errorAlert($error)
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error }
    }
}

private struct LastWorkout: View {
    let session: WorkoutSessionStore
    let attempt: (() throws -> Void) -> Void

    var body: some View {
        if let last = try? WorkoutHistory(context: session.context).finished(limit: 1).first {
            Section("Last Workout") {
                LabeledContent("Sets", value: "\(last.completedSets.count)")
                LabeledContent("Recorder", value: last.healthRecorder.rawValue)
                LabeledContent("Health ID", value: last.healthKitID?.uuidString ?? "None")
                Button("End 10 Seconds Later") {
                    attempt { try session.edit(last) { $0.endedAt = $0.endedAt?.addingTimeInterval(10) } }
                }
                Button("Delete", role: .destructive) { attempt { try session.delete(last) } }
            }
        }
    }
}
#endif
