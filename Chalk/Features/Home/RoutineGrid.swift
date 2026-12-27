import ChalkCore
import SwiftData
import SwiftUI

/// The user's routines as covers, and the ways to train without one.
struct RoutineGrid: View {
    let routines: [Routine]
    /// With those of plans, which keep their places when the others move.
    let allRoutines: [Routine]
    let hasPlan: Bool
    @Binding var sheet: HomeSheet?
    @Binding var error: (any Error)?
    let onStart: (Routine) -> Void
    let onStartEmpty: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.confirm) private var confirm
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0

    private var columns: Int {
        typeSize.isAccessibilitySize ? 1 : max(2, min(5, Int(width / 170)))
    }

    var body: some View {
        EqualColumns(count: columns, spacing: 14) {
            ForEach(routines) { routine in
                RoutineTile(routine: routine)
                    .contextMenu { menu(for: routine) }
            }
            ShortcutTile(title: "Start Empty Workout", shortTitle: "Empty Workout", systemImage: "plus", action: onStartEmpty)
            if hasPlan {
                ShortcutTile(title: "New Routine", shortTitle: "New Routine", systemImage: "square.and.pencil") {
                    sheet = .newRoutine
                }
            } else {
                ShortcutTile(title: "Build a Plan", shortTitle: "Build a Plan", systemImage: "wand.and.stars") {
                    sheet = .newPlan
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    @ViewBuilder private func menu(for routine: Routine) -> some View {
        Button("Start", systemImage: "play") { onStart(routine) }
        Button("Edit", systemImage: "pencil") { sheet = .editRoutine(routine) }
        Button("Duplicate", systemImage: "plus.square.on.square") { duplicate(routine) }
        if routine !== routines.first {
            Button("Move Earlier", systemImage: "arrow.backward") { move(routine, by: -1) }
        }
        if routine !== routines.last {
            Button("Move Later", systemImage: "arrow.forward") { move(routine, by: 1) }
        }
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) {
            confirm(
                Text("Delete “\(routine.name)”?"), message: Text("Workouts you did with it stay in your history."),
                button: "Delete Routine") { perform { try $0.delete(routine) } }
        }
    }

    private func move(_ routine: Routine, by offset: Int) {
        guard let index = routines.firstIndex(where: { $0 === routine }) else { return }
        let target = index + offset
        guard routines.indices.contains(target) else { return }
        var order = routines
        order.swapAt(index, target)
        // Reordering takes every routine, so those of plans keep their places.
        let shown = Set(order.map(\.id))
        var next = order.makeIterator()
        let everyRoutine = allRoutines.map { shown.contains($0.id) ? next.next() ?? $0 : $0 }
        perform { try $0.reorder(everyRoutine) }
    }

    private func duplicate(_ routine: Routine) {
        perform { store in
            do { try store.duplicate(routine) } catch is SaveError { throw RoutineNotCreatedError() }
        }
    }

    private func perform(_ change: (RoutineStore) throws -> Void) {
        do {
            try withAnimation { try change(RoutineStore(context: context)) }
        } catch {
            self.error = error
        }
    }
}

/// A routine's cover and name. Opens its page.
private struct RoutineTile: View {
    let routine: Routine

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.workoutCovers) private var covers
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if !routine.wasDeleted {
            let exercises = routine.orderedExercises
            let cover = covers.cover(routineID: routine.id, exerciseIDs: exercises.map(\.exerciseID))
            NavigationLink(value: HomeRoute.routine(routine.id)) {
                VStack(alignment: .leading, spacing: 8) {
                    CoverFace(cover: cover)
                        .aspectRatio(typeSize.isAccessibilitySize ? 2 : 1, contentMode: .fit)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(routine.name).font(.headline)
                        Text("^[\(exercises.count) exercise](inflect: true)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 4)
                }
                .contentShape(.rect(cornerRadius: 24))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows the exercises")
        }
    }
}

/// A cover that fills the space it is given.
struct CoverFace: View {
    let cover: WorkoutCover
    var cornerRadius = 24.0

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(cover.style.background)
            .overlay {
                if let exerciseID = cover.exerciseID {
                    let hasFigure = ExercisePicture.hasFigure(exerciseID)
                    ExercisePicture(exerciseID: exerciseID, style: cover.style)
                        .padding(hasFigure ? 14 : 0)
                } else {
                    Image(systemName: "dumbbell.fill")
                        .font(.largeTitle)
                        .foregroundStyle(cover.style.highlight)
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
            .accessibilityHidden(true)
    }
}

private struct ShortcutTile: View {
    /// For VoiceOver and Voice Control.
    let title: LocalizedStringKey
    let shortTitle: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.tint)
                    .frame(maxWidth: .infinity)
                    .frame(height: 80)
                    .background(.fill.tertiary, in: .rect(cornerRadius: 20))
                    .accessibilityHidden(true)
                Text(shortTitle)
                    .font(.headline)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 4)
            }
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }
}
