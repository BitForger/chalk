import ChalkCore
import SwiftData
import SwiftUI

/// The bar above the tabs: the workout in progress, or the next one ready to start.
///
/// Takes plain values, because the workout or routine may be deleted while this is still on screen.
struct UpNextBar: View {
    enum Content: Equatable {
        case running(RunningWorkout)
        case next(NextRoutine)
    }

    struct RunningWorkout: Equatable {
        let title: String
        let startedAt: Date
        /// The exercise of the next set, or of the last one once all are done.
        let exerciseID: String?
        let exerciseName: String?
        /// "Set 2 of 3"
        let detail: String?
    }

    struct NextRoutine: Equatable {
        let id: UUID
        let name: String
        let exerciseNames: [String]
        let cover: WorkoutCover
    }

    let content: Content
    let onStart: () -> Void

    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(spacing: 10) {
            switch content {
            case .running(let workout): running(workout)
            case .next(let routine): next(routine)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The system gives the bar a fixed height. Larger sizes get the large content viewer.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func running(_ workout: RunningWorkout) -> some View {
        let title = workout.title.isEmpty ? String(localized: "Workout") : workout.title
        return Button { router.isWorkoutOpen = true } label: {
            HStack(spacing: 10) {
                picture(workout.exerciseID.map { WorkoutCover(style: .stage, exerciseID: $0) } ?? WorkoutCover())
                texts(workout.exerciseName ?? title, workout.detail ?? title)
                RunningWorkoutTime(startedAt: workout.startedAt)
            }
            .contentShape(.rect)
        }
        .accessibilityLabel("Workout in Progress")
        .accessibilityValue(Text("\(title), \(Text(workout.startedAt, style: .relative))"))
        .accessibilityHint("Opens the workout")
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: "dumbbell.fill") }
    }

    @ViewBuilder private func next(_ routine: NextRoutine) -> some View {
        let names = routine.exerciseNames.formatted(.list(type: .and, width: .narrow))
        Button { router.openRoutine(routine.id) } label: {
            HStack(spacing: 10) {
                picture(routine.cover)
                texts(String(localized: "Next: \(routine.name)"), names)
            }
            .contentShape(.rect)
        }
        .accessibilityLabel("Next: \(routine.name)")
        .accessibilityHint("Shows the exercises")
        .accessibilityShowsLargeContentViewer { Label(routine.name, systemImage: "dumbbell.fill") }
        Button(action: onStart) {
            Image(systemName: "play.fill")
                .font(.system(size: 16))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Brand.cobalt, in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel("Start \(routine.name)")
        .accessibilityInputLabels(["Start \(routine.name)", "Start"])
        .accessibilityShowsLargeContentViewer { Label("Start \(routine.name)", systemImage: "play.fill") }
    }

    private func picture(_ cover: WorkoutCover) -> some View {
        CoverView(cover: cover, size: 36).clipShape(.circle)
    }

    private func texts(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A ring with the rest time left, or the time since the workout started.
private struct RunningWorkoutTime: View {
    let startedAt: Date

    @Environment(RestTimer.self) private var restTimer

    var body: some View {
        if let interval = restTimer.interval {
            Text(timerInterval: interval, countsDown: true)
                .font(.system(size: 11, weight: .bold))
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .multilineTextAlignment(.center)
                .frame(width: 30)
                .frame(width: 38, height: 38)
                .background { RestRing(interval: interval) }
                .padding(.trailing, 3)
                .accessibilityHidden(true)
        } else {
            Text(timerInterval: startedAt...Date.distantFuture, countsDown: false)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
                .padding(.trailing, 8)
        }
    }
}

private struct RestRing: View {
    let interval: ClosedRange<Date>

    var body: some View {
        TimelineView(.periodic(from: interval.lowerBound, by: 0.5)) { timeline in
            Circle().stroke(.tint.opacity(0.2), lineWidth: 3)
            Circle()
                .trim(from: 0, to: interval.fractionLeft(at: timeline.date))
                .stroke(.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(1.5)
    }
}

extension ClosedRange<Date> {
    /// From 1 at the lower bound to 0 at the end.
    func fractionLeft(at date: Date) -> Double {
        let length = upperBound.timeIntervalSince(lowerBound)
        guard length > 0 else { return 0 }
        return Swift.min(Swift.max(upperBound.timeIntervalSince(date) / length, 0), 1)
    }
}

extension View {
    /// Put on the tab view. Uses the system's place above the tab bar, which can only be hidden from iOS 26.1.
    func upNextAccessory() -> some View { modifier(UpNextAccessory()) }

    /// Put on the content of every tab. Does the same on systems before iOS 26.1.
    func upNextInset() -> some View { modifier(UpNextInset()) }
}

private struct UpNextAccessory: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            UpNextReader { bar in
                content.tabViewBottomAccessory(isEnabled: bar != nil) { bar }
            }
        } else {
            content
        }
    }
}

private struct UpNextInset: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content
        } else {
            UpNextReader { bar in
                content.safeAreaInset(edge: .bottom, spacing: 0) {
                    if let bar {
                        bar
                            .frame(height: 52)
                            .background(.regularMaterial, in: .capsule)
                            .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                            .frame(maxWidth: 600)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 8)
                    }
                }
            }
        }
    }
}

/// Looks up what the bar shows, and copies it out of the models.
private struct UpNextReader<Content: View>: View {
    @ViewBuilder let content: (UpNextBar?) -> Content

    @Environment(AppModel.self) private var app
    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.modelContext) private var context
    @Environment(\.workoutCovers) private var covers
    // Watched, so that the next workout moves on when one is finished, added or removed.
    @Query private var newestFinished: [Workout]
    @Query private var routines: [Routine]
    @Query private var plans: [TrainingPlan]
    @State private var error: (any Error)?

    init(@ViewBuilder content: @escaping (UpNextBar?) -> Content) {
        self.content = content
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        _newestFinished = Query(descriptor)
    }

    var body: some View {
        content(running ?? next).errorAlert($error)
    }

    private var running: UpNextBar? {
        guard let workout = app.session.active, !workout.wasDeleted else { return nil }
        let set = workout.nextUnfinishedSet
        let exercise = set?.exercise ?? workout.orderedExercises.last
        let detail = set.flatMap { set in
            exercise.map { SetText.position(of: set, in: $0) }
        }
        return UpNextBar(content: .running(.init(
            title: workout.title, startedAt: workout.startedAt, exerciseID: exercise?.exerciseID,
            exerciseName: exercise.map { library.definition(for: $0).name },
            detail: detail ?? (exercise == nil ? nil : String(localized: "All sets done"))))) {}
    }

    private var next: UpNextBar? {
        _ = newestFinished.first?.endedAt
        _ = (routines.count, plans.map(\.routineIDs))
        guard let routine = try? PlanStore(context: context).upNext(), !routine.wasDeleted else { return nil }
        let exercises = routine.orderedExercises
        return UpNextBar(content: .next(.init(
            id: routine.id, name: routine.name,
            exerciseNames: exercises.map { library.definition(for: $0.exerciseID)?.name ?? $0.exerciseName },
            cover: covers.cover(routineID: routine.id, exerciseIDs: exercises.map(\.exerciseID))))) {
            guard !routine.wasDeleted else { return }
            do { try app.start(routine) } catch { self.error = error }
        }
    }
}
