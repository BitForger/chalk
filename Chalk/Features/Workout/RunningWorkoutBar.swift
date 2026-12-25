import ChalkCore
import SwiftUI

/// The workout in progress, shown on the other tabs. Tapping it opens the Workout tab.
/// Takes plain values, because the workout may be deleted while this is still on screen.
struct RunningWorkoutBar: View {
    let title: String
    let startedAt: Date

    @Environment(AppRouter.self) private var router

    var body: some View {
        let name = title.isEmpty ? String(localized: "Workout") : title
        Button { router.tab = .workout } label: {
            HStack(spacing: 10) {
                Image(systemName: "dumbbell.fill").foregroundStyle(.tint)
                Text(name).fontWeight(.semibold).lineLimit(1)
                Spacer(minLength: 0)
                RunningWorkoutTime(startedAt: startedAt)
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // The system gives the bar a fixed height. Larger sizes get the large content viewer.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel("Workout in Progress")
        .accessibilityValue(Text("\(name), \(Text(startedAt, style: .relative))"))
        .accessibilityHint("Opens the workout")
        .accessibilityShowsLargeContentViewer { Label(name, systemImage: "dumbbell.fill") }
    }
}

/// The rest time left, or the time since the workout started.
private struct RunningWorkoutTime: View {
    let startedAt: Date

    @Environment(RestTimer.self) private var restTimer

    var body: some View {
        if restTimer.interval != nil {
            RestCountdownLabel()
        } else {
            Text(timerInterval: startedAt...Date.distantFuture, countsDown: false)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

extension View {
    /// Put on the tab view. Uses the system's place above the tab bar, which can only be hidden from iOS 26.1.
    func runningWorkoutAccessory() -> some View { modifier(RunningWorkoutAccessory()) }

    /// Put on the content of every tab but Workout. Does the same on systems before iOS 26.1.
    func runningWorkoutInset() -> some View { modifier(RunningWorkoutInset()) }
}

private struct RunningWorkoutAccessory: ViewModifier {
    @Environment(WorkoutSessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            // Copied here, so the closure never reads the model after it has been deleted.
            let workout = router.tab == .workout ? nil : session.active
            let title = workout?.title
            let startedAt = workout?.startedAt
            content.tabViewBottomAccessory(isEnabled: workout != nil) {
                if let title, let startedAt { RunningWorkoutBar(title: title, startedAt: startedAt) }
            }
        } else {
            content
        }
    }
}

private struct RunningWorkoutInset: ViewModifier {
    @Environment(WorkoutSessionStore.self) private var session

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                if let workout = session.active {
                    RunningWorkoutBar(title: workout.title, startedAt: workout.startedAt)
                        .frame(height: 48)
                        .background(.regularMaterial, in: .rect(cornerRadius: 14))
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                        .frame(maxWidth: 600)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                }
            }
        }
    }
}
