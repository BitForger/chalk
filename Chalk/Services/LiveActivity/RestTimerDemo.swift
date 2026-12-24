#if DEBUG
import ChalkCore
import SwiftData
import SwiftUI

/// Drives a workout by hand to try the rest timer, Live Activity and widgets: launch with `-rest-timer-demo`.
struct RestTimerDemo: View {
    let session: WorkoutSessionStore
    let restTimer: RestTimer
    @State private var error: (any Error)?
    @State private var isDiscarding = false

    private static var isShown = false

    static func presentIfAsked(session: WorkoutSessionStore, restTimer: RestTimer) {
        guard !isShown, ProcessInfo.processInfo.arguments.contains("-rest-timer-demo") else { return }
        isShown = true
        Task {
            let host = UIHostingController(rootView: RestTimerDemo(session: session, restTimer: restTimer))
            while host.presentingViewController == nil {
                // The first window may not be on screen yet.
                try? await Task.sleep(for: .milliseconds(200))
                let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                scenes.first?.keyWindow?.rootViewController?.present(host, animated: false)
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let workout = session.active {
                    LabeledContent("Workout", value: workout.title)
                    LabeledContent("Next", value: workout.nextSet(unit: .kilograms)?.exerciseName ?? "Done")
                    Button("Complete Next Set") { run { try completeNextSet(of: workout) } }
                    Button("Finish") { run { try session.finish() } }
                    Button("Discard") { isDiscarding = true }
                        .confirmationDialog("Discard this workout?", isPresented: $isDiscarding, titleVisibility: .visible) {
                            Button("Discard Workout", role: .destructive) { run { try session.discard() } }
                        }
                } else {
                    Button("Start Routine") { run { try startRoutine() } }
                }
                Button("Rest 20 Seconds") { restTimer.start(seconds: 20) }
                Button("Rest 90 Seconds") { restTimer.start(seconds: 90) }
            }
            .navigationTitle("Rest Timer Demo")
            .safeAreaInset(edge: .bottom) {
                RestTimerBar()
                    .environment(restTimer)
                    .padding()
            }
            .errorAlert($error)
        }
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error }
    }

    private func startRoutine() throws {
        guard let routine = try session.context.fetch(.init(sortBy: [SortDescriptor(\Routine.sortIndex)])).first
        else { try session.startEmpty(title: "Demo"); return }
        try session.start(routine)
    }

    private func completeNextSet(of workout: Workout) throws {
        guard let set = workout.nextUnfinishedSet else { return }
        try session.setCompleted(true, set)
        restTimer.start(seconds: 90)
    }
}
#endif
