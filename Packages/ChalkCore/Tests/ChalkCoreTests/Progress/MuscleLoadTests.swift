import Foundation
import SwiftData
import Testing
@testable import ChalkCore

private typealias Sets = [(kind: SetKind, isCompleted: Bool)]

private func sets(_ count: Int, _ kind: SetKind = .working, done: Bool = true) -> Sets {
    Array(repeating: (kind: kind, isCompleted: done), count: count)
}

private func exercise(_ primary: [Muscle], _ secondary: [Muscle] = []) -> ExerciseDefinition {
    ExerciseDefinition(id: "test", name: "Test", primaryMuscles: primary, secondaryMuscles: secondary)
}

private func load(_ muscle: Muscle, _ planned: Double, done: Double) -> MuscleLoad {
    MuscleLoad(muscle: muscle, planned: planned, done: done)
}

@Suite struct MuscleLoadTests {
    @Test func mainMusclesGetASetAndSecondaryOnesHalf() {
        let summary = MuscleLoadSummary(exercises: [(exercise([.chest], [.triceps]), sets(3))])
        #expect(summary.loads == [load(.chest, 3, done: 3), load(.triceps, 1.5, done: 1.5)])
        #expect(summary.skippedExercises == 0)
    }

    @Test func eachMuscleCountsOncePerSet() {
        let definition = exercise([.chest, .chest], [.chest, .triceps, .triceps])
        let summary = MuscleLoadSummary(exercises: [(definition, sets(1))])
        #expect(summary.loads == [load(.chest, 1, done: 1), load(.triceps, 0.5, done: 0.5)])
    }

    @Test func warmUpsDoNotCountAndOtherKindsDo() {
        let all = sets(2, .warmUp) + sets(1) + sets(1, .drop) + sets(1, .failure)
        let summary = MuscleLoadSummary(exercises: [(exercise([.chest]), all)])
        #expect(summary.loads == [load(.chest, 3, done: 3)])
    }

    @Test func unfinishedSetsArePlannedButNotDone() {
        let summary = MuscleLoadSummary(exercises: [
            (exercise([.chest], [.triceps]), sets(1) + sets(2, done: false))
        ])
        #expect(summary.loads == [load(.chest, 3, done: 1), load(.triceps, 1.5, done: 0.5)])
    }

    @Test func mostPlannedFirstThenByRawValue() {
        let summary = MuscleLoadSummary(exercises: [
            (exercise([.triceps, .middleBack, .lowerBack]), sets(2, done: false)),
            (exercise([.abdominals]), sets(2)),
            (exercise([.traps]), sets(3, done: false)),
        ])
        // Done sets do not change the order. "lower back" comes before "middle back".
        #expect(summary.loads.map(\.muscle) == [.traps, .abdominals, .lowerBack, .middleBack, .triceps])
    }

    @Test(arguments: [
        (0, MuscleLoad.Level.none), (0.5, .light), (2.5, .light), (3, .moderate), (5.5, .moderate),
        (6, .high), (8.5, .high), (9, .veryHigh), (20, .veryHigh),
    ])
    func levelBorders(sets: Double, expected: MuscleLoad.Level) {
        #expect(MuscleLoad.level(forSets: sets) == expected)
        #expect(load(.chest, sets, done: 0).level == expected)
    }

    @Test func levelsAreOrdered() {
        #expect(MuscleLoad.Level.allCases == MuscleLoad.Level.allCases.sorted())
        #expect(MuscleLoad.Level.none < .light)
    }

    @Test func countsEachSetOnceWhateverItTrains() {
        let summary = MuscleLoadSummary(exercises: [
            (exercise([.chest, .shoulders], [.triceps]), sets(2, .warmUp) + sets(1) + sets(2, done: false)),
            // Sets count even when no muscle is listed.
            (nil, sets(1, .drop) + sets(1, .failure, done: false)),
        ])
        #expect(summary.plannedSets == 5)
        #expect(summary.doneSets == 2)
    }

    @Test func nothingToCount() {
        let empty = MuscleLoadSummary(exercises: [])
        #expect(empty.loads.isEmpty)
        #expect(empty.skippedExercises == 0)
        #expect(empty.plannedSets == 0)
    }

    @Test func skipsAndCountsExercisesWithoutMuscles() {
        let summary = MuscleLoadSummary(exercises: [
            (nil, sets(2)),
            (exercise([]), sets(2)),
            (exercise([.chest]), sets(1)),
            // Nothing of these would have counted, so they are not reported as missing.
            (nil, sets(2, .warmUp)),
            (nil, []),
        ])
        #expect(summary.loads == [load(.chest, 1, done: 1)])
        #expect(summary.skippedExercises == 2)
    }

    @Test func routineDraftWithSupersets() {
        let catalog = ExerciseCatalog.bundled
        var draft = RoutineDraft()
        draft.add(catalog["Barbell_Bench_Press_-_Medium_Grip"]!)
        draft.add(catalog["Bent_Over_Barbell_Row"]!)
        draft.add(ExerciseDefinition(id: "gone", name: "Gone"))
        draft.supersetWithNext(draft.exercises[0].id)
        var bench = draft.exercises[0]
        bench.addSet()
        bench.addSet()
        bench.sets[0].kind = .warmUp
        draft.update(bench)

        let summary = MuscleLoadSummary(draft) { catalog[$0] }
        #expect(summary.loads == [
            load(.chest, 2, done: 0), load(.shoulders, 1.5, done: 0), load(.middleBack, 1, done: 0),
            load(.triceps, 1, done: 0), load(.biceps, 0.5, done: 0), load(.lats, 0.5, done: 0),
        ])
        #expect(summary.skippedExercises == 1)
    }
}

@MainActor @Suite struct WorkoutMuscleLoadTests {
    let container: ModelContainer
    let store: WorkoutSessionStore
    let catalog = ExerciseCatalog.bundled

    init() throws {
        container = try ChalkStore.inMemory()
        store = try WorkoutSessionStore(context: container.mainContext)
    }

    /// An exercise with exactly these sets.
    @discardableResult
    private func add(_ id: String, _ values: Sets, to workout: Workout) throws -> WorkoutExercise {
        let exercise = try store.addExercise(try #require(catalog[id]), to: workout)
        while exercise.orderedSets.count < values.count { try store.addSet(to: exercise) }
        for (set, value) in zip(exercise.orderedSets, values) {
            try store.edit(workout) { _ in set.kind = value.kind }
            try store.setCompleted(value.isCompleted, set)
        }
        return exercise
    }

    private func summary(of workout: Workout) -> MuscleLoadSummary {
        MuscleLoadSummary(workout) { catalog[$0.exerciseID]! }
    }

    @Test func squatBenchAndRow() throws {
        let workout = try store.startEmpty()
        try add("Barbell_Squat", sets(1, .warmUp) + sets(3), to: workout)
        try add("Barbell_Bench_Press_-_Medium_Grip", sets(2) + sets(1, done: false), to: workout)
        try add("Bent_Over_Barbell_Row", sets(4), to: workout)

        let expected = [
            load(.middleBack, 4, done: 4),
            load(.shoulders, 3.5, done: 3),
            load(.chest, 3, done: 2),
            load(.quadriceps, 3, done: 3),
            load(.biceps, 2, done: 2),
            load(.lats, 2, done: 2),
            load(.calves, 1.5, done: 1.5),
            load(.glutes, 1.5, done: 1.5),
            load(.hamstrings, 1.5, done: 1.5),
            load(.lowerBack, 1.5, done: 1.5),
            load(.triceps, 1.5, done: 1),
        ]
        #expect(summary(of: workout).loads == expected)
        // Finishing removes the set that was not ticked off, so only what was done is left.
        try store.finish()
        let finished = summary(of: workout).loads
        #expect(finished.map(\.muscle) == [
            .middleBack, .quadriceps, .shoulders, .biceps, .chest, .lats,
            .calves, .glutes, .hamstrings, .lowerBack, .triceps,
        ])
        #expect(finished.map(\.planned) == [4, 3, 3, 2, 2, 2, 1.5, 1.5, 1.5, 1.5, 1])
        #expect(finished.map(\.done) == finished.map(\.planned))
    }

    @Test func emptyWorkout() throws {
        #expect(summary(of: try store.startEmpty()).loads.isEmpty)
    }

    @Test func removedExerciseAndDeletedWorkout() throws {
        let workout = try store.startEmpty()
        let squat = try add("Barbell_Squat", sets(2), to: workout)
        try add("Barbell_Bench_Press_-_Medium_Grip", sets(1), to: workout)

        try store.remove(squat)
        #expect(summary(of: workout).loads.map(\.muscle) == [.chest, .shoulders, .triceps])

        try store.discard()
        let after = MuscleLoadSummary(workout) { _ in
            Issue.record("A deleted workout has no exercises to look up")
            return ExerciseDefinition(id: "gone", name: "Gone")
        }
        #expect(after.loads.isEmpty)
        #expect(after.skippedExercises == 0)
    }
}
