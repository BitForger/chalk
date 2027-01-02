import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct ProgressionReaderTests {
    let container: ModelContainer
    let store: WorkoutSessionStore
    let plans: PlanStore
    let squat = ExerciseCatalog.bundled["Barbell_Squat"]!
    let pullups = ExerciseCatalog.bundled["Pullups"]!
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    init() throws {
        container = try ChalkStore.inMemory()
        store = try WorkoutSessionStore(context: container.mainContext)
        plans = PlanStore(context: container.mainContext)
    }

    private var context: ModelContext { container.mainContext }
    private var reader: ProgressionReader {
        ProgressionReader(context: context, steps: WeightSteps(unit: .kilograms))
    }

    /// A plan with one routine per range, each squatting `sets` sets.
    private func plan(_ ranges: [ClosedRange<Int>] = [6...10], sets: Int = 3) throws -> [Routine] {
        let days = ranges.enumerated().map { index, range in
            PlanProposal.Day(name: "Day \(index)", exercises: [
                .init(exerciseID: squat.id, sets: sets, repsLower: range.lowerBound, repsUpper: range.upperBound)
            ])
        }
        let plan = try plans.create(PlanProposal(name: "Plan", request: PlanRequest(), days: days)) { $0 }
        return try plans.routines(of: plan)
    }

    private func date(daysAgo: Double) -> Date { now.addingTimeInterval(-daysAgo * 86_400) }

    /// Does a routine, ticking one set for each number of reps, and finishes.
    @discardableResult
    private func perform(
        _ routine: Routine, daysAgo: Double, weight: Double? = 60, reps: [Int], steady: Bool? = nil
    ) throws -> Workout {
        let workout = try store.start(routine, at: date(daysAgo: daysAgo))
        let exercise = workout.orderedExercises[0]
        while exercise.orderedSets.count < reps.count { try store.addSet(to: exercise) }
        for (set, count) in zip(exercise.orderedSets, reps) {
            try store.edit(workout) { _ in (set.weightKilograms, set.reps) = (weight, count) }
            try store.setCompleted(true, set)
        }
        if let steady { try store.setSteady(steady, for: exercise) }
        return try store.finish(at: date(daysAgo: daysAgo))
    }

    private func reading(_ routine: Routine) throws -> ProgressionReader.Reading? {
        let workout = try store.start(routine, at: now)
        defer { try? store.discard() }
        return try reader.reading(for: workout.orderedExercises[0], definition: squat, now: now)
    }

    @Test func aPlanWorkoutWithNoHistoryAsksForAStartingWeight() throws {
        let reading = try #require(try reading(plan()[0]))
        #expect(reading.suggestion.reason == .findStartingWeight)
        #expect(reading.plannedSets == 3)
    }

    @Test func anyRoutineGetsAdviceButOtherWorkoutsDoNot() throws {
        let routine = Routine(name: "Own")
        context.insert(routine)
        let exercise = RoutineExercise(exerciseID: squat.id, exerciseName: "Squat")
        routine.append(exercise)
        exercise.append(RoutineSet(targetRepsLower: 6, targetRepsUpper: 10))
        try context.save()
        #expect(try reading(routine)?.suggestion.reason == .findStartingWeight)
        let empty = try store.startEmpty()
        let added = try store.addExercise(squat, to: empty)
        #expect(try reader.reading(for: added, definition: squat) == nil)
    }

    @Test func topOfTheRangeAddsAStepForTheEquipment() throws {
        let routine = try plan()[0]
        try perform(routine, daysAgo: 3, reps: [10, 10, 10])
        let suggestion = try #require(try reading(routine)).suggestion
        #expect(suggestion.weightKilograms == 62.5)
        #expect(suggestion.reps == 6)
    }

    @Test func warmUpsAndDropSetsAreLeftOut() throws {
        let routine = try plan()[0]
        let workout = try perform(routine, daysAgo: 3, reps: [10, 10, 10])
        try store.edit(workout) { workout in
            let exercise = workout.orderedExercises[0]
            for (index, kind) in [SetKind.warmUp, .drop].enumerated() {
                let set = WorkoutSet(sortIndex: 10 + index, kind: kind, weightKilograms: 200, reps: 1, completedAt: now)
                exercise.append(set)
            }
        }
        #expect(try reading(routine)?.suggestion.weightKilograms == 62.5)
    }

    @Test func setsDeletedOnFinishingAreNoticedThroughTheRoutine() throws {
        let routine = try plan()[0]
        try perform(routine, daysAgo: 3, reps: [10, 10])
        let suggestion = try #require(try reading(routine)).suggestion
        #expect(suggestion.reason == .finishAllSets)
        #expect(suggestion.weightKilograms == 60)
    }

    @Test func addingASetToTheRoutineDoesNotDoubtAnAnsweredSession() throws {
        let routine = try plan()[0]
        try perform(routine, daysAgo: 3, reps: [10, 10, 10], steady: true)
        routine.orderedExercises[0].append(RoutineSet(sortIndex: 3, targetRepsLower: 6, targetRepsUpper: 10))
        try context.save()
        let reading = try #require(try reading(routine))
        #expect(reading.plannedSets == 4)
        #expect(reading.suggestion.weightKilograms == 62.5)
    }

    @Test func anEditedSetCountIsRightAgainAfterOneWorkout() throws {
        let routine = try plan()[0]
        try perform(routine, daysAgo: 6, reps: [10, 10, 10])
        routine.orderedExercises[0].append(RoutineSet(sortIndex: 3, targetRepsLower: 6, targetRepsUpper: 10))
        try context.save()
        #expect(try reading(routine)?.suggestion.reason == .finishAllSets)
        try perform(routine, daysAgo: 3, reps: [10, 10, 10, 10])
        #expect(try reading(routine)?.suggestion.weightKilograms == 62.5)
    }

    @Test func notSteadyRepeatsTheWeight() throws {
        let routine = try plan()[0]
        try perform(routine, daysAgo: 3, reps: [10, 10, 10], steady: false)
        #expect(try reading(routine)?.suggestion.reason == .repeatUntilSteady)
    }

    @Test func heavyAndLightDaysDoNotDisturbEachOther() throws {
        let days = try plan([4...6, 10...15])
        try perform(days[0], daysAgo: 7, weight: 100, reps: [6, 6, 6])
        try perform(days[1], daysAgo: 4, weight: 60, reps: [11, 11, 11])
        let heavy = try #require(try reading(days[0])).suggestion
        #expect(heavy.weightKilograms == 102.5)
        #expect(heavy.reps == 4)
        let light = try #require(try reading(days[1])).suggestion
        #expect(light.weightKilograms == 60)
        #expect(light.reps == 12)
    }

    @Test func theFirstLightDayIsEstimatedFromTheHeavyOne() throws {
        let days = try plan([4...6, 10...15])
        try perform(days[0], daysAgo: 4, weight: 100, reps: [5, 5, 5])
        let light = try #require(try reading(days[1])).suggestion
        #expect(light.reason == .matchRepRange(lower: 10, upper: 15))
        #expect(try #require(light.weightKilograms) < 100)
    }

    @Test func importedSessionsCount() throws {
        let routine = try plan()[0]
        let old = Workout(title: "Imported", startedAt: date(daysAgo: 5), endedAt: date(daysAgo: 5))
        old.importID = "csv-1"
        context.insert(old)
        let exercise = WorkoutExercise(exerciseID: squat.id, exerciseName: "Squat")
        old.append(exercise)
        exercise.append(WorkoutSet(weightKilograms: 70, reps: 8, completedAt: date(daysAgo: 5)))
        try context.save()
        let suggestion = try #require(try reading(routine)).suggestion
        #expect(suggestion.weightKilograms == 70)
        #expect(suggestion.reps == 9)
    }

    @Test func aDeletedRoutineLeavesThePlannedCountUnknown() throws {
        let days = try plan([6...10, 6...10])
        try perform(days[0], daysAgo: 3, reps: [10, 10])
        context.delete(days[0])
        try context.save()
        #expect(try reading(days[1])?.suggestion.weightKilograms == 62.5)
    }

    @Test func anEditedRangeIsMatched() throws {
        let routine = try plan()[0]
        try perform(routine, daysAgo: 3, reps: [10, 10, 10])
        for set in routine.orderedExercises[0].orderedSets { (set.targetRepsLower, set.targetRepsUpper) = (3, 5) }
        try context.save()
        #expect(try reading(routine)?.suggestion.reason == .matchRepRange(lower: 3, upper: 5))
    }

    @Test func differentRangesInOneExerciseGetNoAdvice() throws {
        let routine = try plan()[0]
        routine.orderedExercises[0].orderedSets[0].targetRepsUpper = 12
        try context.save()
        #expect(try reading(routine) == nil)
    }

    @Test func steadinessIsAskedOnlyWhenEveryPlannedSetReachedTheTop() throws {
        let workout = try store.start(plan()[0], at: now)
        let exercise = workout.orderedExercises[0]
        let reading = try #require(try reader.reading(for: exercise, definition: squat, now: now))
        for set in exercise.orderedSets {
            #expect(!reading.asksIfSteady(exercise))
            try store.edit(workout) { _ in (set.weightKilograms, set.reps) = (60, 10) }
            try store.setCompleted(true, set)
        }
        #expect(reading.asksIfSteady(exercise))
        // With a planned set removed, two of three were done.
        try store.remove(exercise.orderedSets[2])
        #expect(!reading.asksIfSteady(exercise))
    }

    // MARK: Swapping

    @Test func swappingAnUntouchedExerciseKeepsItsPlaceAndTargets() throws {
        let workout = try store.start(plan()[0], at: now)
        let exercise = workout.orderedExercises[0]
        let group = UUID()
        try store.edit(workout) { _ in
            exercise.supersetID = group
            exercise.orderedSets[0].weightKilograms = 60
            exercise.orderedSets[1].reps = 8
        }
        try store.addExercise(pullups, to: workout)
        try store.replaceExercise(exercise, with: pullups)
        let saved = try #require(try ModelContext(container).fetch(FetchDescriptor<Workout>()).first)
        let first = saved.orderedExercises[0]
        #expect(saved.orderedExercises.count == 2)
        #expect(first.id == exercise.id && first.exerciseID == pullups.id && first.supersetID == group)
        #expect(first.orderedSets.map(\.targetRepsUpper) == [10, 10, 10])
        #expect(first.orderedSets.allSatisfy { $0.weightKilograms == nil && $0.reps == nil })
    }

    @Test func swappingAStartedExerciseAddsTheRestAfterIt() throws {
        let workout = try store.start(plan()[0], at: now)
        let exercise = workout.orderedExercises[0]
        let group = UUID()
        try store.addExercise(pullups, to: workout)
        try store.edit(workout) { _ in
            exercise.supersetID = group
            for set in exercise.orderedSets { set.weightKilograms = 60 }
            exercise.orderedSets[0].reps = 8
        }
        try store.setCompleted(true, exercise.orderedSets[0])
        let curl = try #require(ExerciseCatalog.bundled["Barbell_Curl"])
        try store.replaceExercise(exercise, with: curl)
        let saved = try #require(try ModelContext(container).fetch(FetchDescriptor<Workout>()).first)
        let exercises = saved.orderedExercises
        #expect(exercises.map(\.exerciseID) == [squat.id, curl.id, pullups.id])
        #expect(exercises.map(\.sortIndex) == [0, 1, 2])
        #expect(exercises[0].orderedSets.map(\.reps) == [8])
        #expect(exercises[0].orderedSets[0].weightKilograms == 60)
        #expect(exercises[1].supersetID == group)
        #expect(exercises[1].orderedSets.map(\.targetRepsLower) == [6, 6])
        #expect(exercises[1].orderedSets.allSatisfy { $0.weightKilograms == nil && !$0.isCompleted })
        #expect(try context.fetchCount(FetchDescriptor<WorkoutSet>()) == 4)
    }

    @Test func swappingAFinishedExerciseChangesNothing() throws {
        let workout = try store.start(plan()[0], at: now)
        let exercise = workout.orderedExercises[0]
        for set in exercise.orderedSets { try store.setCompleted(true, set) }
        try store.replaceExercise(exercise, with: pullups)
        #expect(workout.orderedExercises.map(\.exerciseID) == [squat.id])
        #expect(exercise.orderedSets.count == 3)
    }
}
