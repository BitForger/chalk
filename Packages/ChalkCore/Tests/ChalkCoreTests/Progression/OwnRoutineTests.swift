import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// Routines the user made, without a plan: weeks of starting them and doing what is suggested.
@MainActor @Suite struct OwnRoutineTests {
    let container: ModelContainer
    let store: WorkoutSessionStore
    let routines: RoutineStore
    let bench = ExerciseCatalog.bundled["Barbell_Bench_Press_-_Medium_Grip"]!
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    init() throws {
        container = try ChalkStore.inMemory()
        store = try WorkoutSessionStore(context: container.mainContext)
        routines = RoutineStore(context: container.mainContext)
    }

    private var context: ModelContext { container.mainContext }
    private func day(_ week: Int) -> Date { start.addingTimeInterval(Double(week) * 7 * 86_400) }
    private func pounds(_ value: Double) -> Double { WeightUnit.pounds.kilograms(from: value) }
    private func reader(raises: Bool = true) -> ProgressionReader {
        ProgressionReader(context: context, steps: WeightSteps(unit: .pounds), raisesTargets: raises)
    }

    /// The first weight and all reps the editor shows for the working sets.
    private func next(
        _ routine: Routine, raises: Bool = true, now: Date
    ) throws -> (weightKilograms: Double?, reps: [Int?]) {
        var draft = RoutineDraft(routine)
        try reader(raises: raises).fillIn(&draft, from: routine, now: now) { _ in bench }
        let sets = draft.exercises[0].sets.filter { AdvisedWeight.isWorking($0.kind) }
        return (sets.first?.startWeightKilograms, sets.map(\.startReps))
    }

    private func routine(
        _ name: String = "Mine", reps: ClosedRange<Int> = 8...12, saved: Double? = nil, warmUp: Double? = nil
    ) throws -> Routine {
        var draft = RoutineDraft()
        draft.name = name
        draft.add(bench, reps: reps)
        var exercise = draft.exercises[0]
        exercise.addSet()
        exercise.addSet()
        for index in exercise.sets.indices { exercise.sets[index].weightKilograms = saved.map(pounds) }
        if let warmUp {
            var set = RoutineDraft.ExerciseSet()
            set.kind = .warmUp
            set.weightKilograms = pounds(warmUp)
            exercise.sets.insert(set, at: 0)
        }
        draft.update(exercise)
        return try routines.save(draft)
    }

    /// Does a workout as the app fills it in, and returns the pounds and reps of each working set.
    @discardableResult
    private func perform(
        week: Int, raises: Bool = true, first: Double = 135, did: [Int]? = nil, start: () throws -> Workout
    ) throws -> [String] {
        let workout = try start()
        let exercise = workout.orderedExercises[0]
        let reading = try reader(raises: raises).reading(for: exercise, definition: bench, now: day(week))
        let previous = try WorkoutHistory(context: context).previousSets(for: bench.id).filter { $0.kind != .warmUp }
        let working = exercise.orderedSets.filter(ProgressionReader.isWorking)
        var shown: [String] = []
        for (index, set) in working.enumerated() {
            let advice = reading?.values(for: set, in: exercise)
            let last = previous.indices.contains(index) ? previous[index] : nil
            let weight = set.weightKilograms ?? advice?.weightKilograms ?? last?.weightKilograms ?? pounds(first)
            let reps = set.reps ?? advice?.reps ?? last?.reps ?? 8
            shown.append("\(Int(WeightUnit.pounds.value(fromKilograms: weight).rounded()))x\(reps)")
            try store.edit(workout) { _ in (set.weightKilograms, set.reps) = (weight, did?[index] ?? reps) }
            try store.setCompleted(true, set)
        }
        for set in exercise.orderedSets where set.kind == .warmUp { try store.setCompleted(true, set) }
        try store.finish(at: day(week))
        return shown
    }

    @Test(arguments: [nil, 135.0])
    func repsThenWeightGoUpWeekByWeek(saved: Double?) throws {
        let routine = try routine(saved: saved)
        let weeks = try (0..<9).map { week in
            try perform(week: week) { try store.start(routine, at: day(week)) }[0]
        }
        #expect(weeks == ["135x8", "135x9", "135x10", "135x11", "135x12", "140x8", "140x9", "140x10", "140x11"])
        #expect(routine.orderedExercises[0].orderedSets.allSatisfy { $0.weightKilograms == saved.map(pounds) })
    }

    @Test func fixedRepsAddWeightEachTime() throws {
        let routine = try routine(reps: 10...10)
        let weeks = try (0..<3).map { week in
            try perform(week: week, first: 135) { try store.start(routine, at: day(week)) }[0]
        }
        #expect(weeks == ["135x10", "140x10", "145x10"])
    }

    @Test func unevenSetsAreFilledInOneByOne() throws {
        let routine = try routine()
        try perform(week: 0, did: [12, 10, 8]) { try store.start(routine, at: day(0)) }
        let next = try next(routine, now: day(1))
        #expect(next.reps == [12, 11, 9])
        #expect(next.weightKilograms == pounds(135))
        #expect(try perform(week: 1) { try store.start(routine, at: day(1)) } == ["135x12", "135x11", "135x9"])
    }

    @Test func offShowsLastTime() throws {
        let routine = try routine(saved: 95)
        try perform(week: 0) { try store.start(routine, at: day(0)) }
        for week in 1...2 {
            #expect(try perform(week: week, raises: false) { try store.start(routine, at: day(week)) }[0] == "95x8")
        }
        #expect(try next(routine, raises: false, now: day(3)).reps == [8, 8, 8])
        // A day the user asked to take easier still is.
        let workout = try store.start(routine, at: day(3))
        try store.adjust(isLighter: true, minutes: nil)
        #expect(try reader(raises: false).reading(for: workout.orderedExercises[0], definition: bench)?.isLighter == true)
    }

    /// Done again from History or Home, a routine's workout goes up like the routine.
    @Test func repeatingMovesOn() throws {
        let routine = try routine()
        try perform(week: 0) { try store.start(routine, at: day(0)) }
        for (week, expected) in [(1, "135x9"), (2, "135x10")] {
            let last = try #require(try WorkoutHistory(context: context).finished(limit: 1).first)
            #expect(try perform(week: week) { try store.startRepeat(of: last, at: day(week)) }[0] == expected)
        }
    }

    @Test func repeatingAWorkoutWithoutARoutineKeepsItsNumbers() throws {
        let workout = try store.startEmpty(at: day(0))
        let exercise = try store.addExercise(bench, to: workout)
        try store.edit(workout) { _ in
            (exercise.orderedSets[0].weightKilograms, exercise.orderedSets[0].reps) = (60, 7)
        }
        try store.setCompleted(true, exercise.orderedSets[0])
        try store.finish(at: day(0))
        let again = try store.startRepeat(of: workout, at: day(1)).orderedExercises[0].orderedSets[0]
        #expect((again.weightKilograms, again.reps) == (60, 7))
    }

    @Test func savedWeightsAreOnlyAStart() throws {
        let routine = try routine(saved: 100, warmUp: 45)
        let first = try store.start(routine, at: day(0))
        #expect(first.orderedExercises[0].orderedSets.map(\.weightKilograms) == [45, 100, 100, 100].map(pounds))
        #expect(try reader().reading(for: first.orderedExercises[0], definition: bench)?.suggestion.reason == .startWithSavedWeight)
        #expect(try next(routine, now: day(0)).weightKilograms == pounds(100))
        try store.discard()

        try perform(week: 0) { try store.start(routine, at: day(0)) }
        let second = try store.start(routine, at: day(1))
        #expect(second.orderedExercises[0].orderedSets.allSatisfy { $0.weightKilograms == nil })
    }

    @Test func aHeavyAndALightRoutineAreJudgedApart() throws {
        let heavy = try routine("Heavy", reps: 3...6), light = try routine("Light", reps: 10...15)
        try perform(week: 0, first: 200, did: [6, 6, 6]) { try store.start(heavy, at: day(0)) }
        try perform(week: 1, did: [11, 11, 11]) { try store.start(light, at: day(1)) }
        let next = try next(heavy, now: day(2))
        #expect(next.weightKilograms == pounds(205))
    }

    @Test func theLockScreenShowsTheSuggestion() throws {
        let routine = try routine()
        try perform(week: 0) { try store.start(routine, at: day(0)) }
        let workout = try store.start(routine, at: day(1))
        let exercise = workout.orderedExercises[0]
        let reading = try #require(try reader().reading(for: exercise, definition: bench, now: day(1)))
        let next = workout.nextSet(unit: .pounds) { reading.values(for: $0, in: exercise) }
        #expect(next?.detail == "135 lb × 9")
    }
}
