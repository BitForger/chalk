import ChalkCore
import SwiftData
import SwiftUI

/// What a workout looks like everywhere in the app: a color and one of its exercises.
struct WorkoutCover: Hashable {
    var style = CoverStyle.plain
    /// `nil` for a workout without exercises.
    var exerciseID: String?
}

/// The covers of all routines. A routine keeps its color as long as its place in the list stays the same.
struct WorkoutCovers: Equatable {
    private var covers: [UUID: WorkoutCover] = [:]

    init() {}

    init(routines: [(id: UUID, exerciseIDs: [String])]) {
        var shown: Set<String> = []
        for (index, routine) in routines.enumerated() {
            // Routines often begin with the same lift. One that no cover has yet tells them apart.
            let drawn = routine.exerciseIDs.filter(ExercisePicture.hasFigure)
            let exerciseID = drawn.first { !shown.contains($0) } ?? drawn.first ?? routine.exerciseIDs.first
            if let exerciseID { shown.insert(exerciseID) }
            covers[routine.id] = WorkoutCover(
                style: CoverStyle.covers[index % CoverStyle.covers.count], exerciseID: exerciseID)
        }
    }

    /// A workout that belongs to no routine, or to one that was deleted, shows its first exercise without a color.
    func cover(routineID: UUID?, exerciseIDs: [String]) -> WorkoutCover {
        if let routineID, let cover = covers[routineID] { return cover }
        return WorkoutCover(exerciseID: exerciseIDs.first(where: ExercisePicture.hasFigure) ?? exerciseIDs.first)
    }
}

extension EnvironmentValues {
    @Entry var workoutCovers = WorkoutCovers()
}

extension View {
    /// Works the covers out once for everything inside.
    func providesWorkoutCovers() -> some View { modifier(ProvidesWorkoutCovers()) }
}

private struct ProvidesWorkoutCovers: ViewModifier {
    @Query(sort: RoutineStore.sortOrder) private var routines: [Routine]

    func body(content: Content) -> some View {
        content.environment(\.workoutCovers, WorkoutCovers(routines: routines.filter { !$0.wasDeleted }.map {
            (id: $0.id, exerciseIDs: $0.orderedExercises.map(\.exerciseID))
        }))
    }
}

/// A cover as a rounded square. Decoration, as the workout's name is always next to it.
struct CoverView: View {
    let cover: WorkoutCover
    var size = 52.0

    var body: some View {
        if let exerciseID = cover.exerciseID {
            ExerciseTile(exerciseID: exerciseID, style: cover.style, size: size)
        } else {
            Image(systemName: "dumbbell.fill")
                .font(.system(size: size * 0.36))
                .foregroundStyle(cover.style.highlight)
                .frame(width: size, height: size)
                .background(cover.style.background, in: .rect(cornerRadius: size * 0.24))
                .accessibilityHidden(true)
        }
    }
}
