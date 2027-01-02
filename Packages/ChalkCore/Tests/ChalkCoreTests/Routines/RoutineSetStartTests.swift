import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// The reps and weight of each set in the routine editor, and what becomes of them in workouts.
@MainActor @Suite struct RoutineSetStartTests {
    let container: ModelContainer
    let session: WorkoutSessionStore
    let routines: RoutineStore
    let bench = ExerciseCatalog.bundled["Barbell_Bench_Press_-_Medium_Grip"]!
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    init() throws {
        container = try ChalkStore.inMemory()
        session = try WorkoutSessionStore(context: container.mainContext)
        routines = RoutineStore(context: container.mainContext)
    }

    private var context: ModelContext { container.mainContext }
    private func day(_ day: Double) -> Date { start.addingTimeInterval(day * 86_400) }
    private func pounds(_ value: Double) -> Double { WeightUnit.pounds.kilograms(from: value) }
    private func reader(raises: Bool = true) -> ProgressionReader {
        ProgressionReader(context: context, steps: WeightSteps(unit: .pounds), raisesTargets: raises)
    }

    /// Opens the editor, makes a change and saves.
    @discardableResult
    private func edit(
        _ routine: Routine?, on date: Date, raises: Bool = true, _ change: (inout RoutineDraft.Exercise) -> Void = { _ in }
    ) throws -> Routine {
        var draft = routine.map { RoutineDraft($0) } ?? RoutineDraft()
        if routine == nil {
            draft.name = "Mine"
            draft.add(bench, reps: 8...12)
            var exercise = draft.exercises[0]
            exercise.addSet()
            exercise.addSet()
            draft.update(exercise)
        }
        try reader(raises: raises).fillIn(&draft, from: routine, now: date) { _ in bench }
        var exercise = draft.exercises[0]
        change(&exercise)
        draft.update(exercise)
        return try routines.save(draft, to: routine, reader: reader(raises: raises), at: date) { _ in bench }
    }

    private func type(_ numbers: [(pounds: Double, reps: Int)], in exercise: inout RoutineDraft.Exercise) {
        for (index, number) in numbers.enumerated() {
            exercise.sets[index].startWeightKilograms = pounds(number.pounds)
            exercise.start(exercise.sets[index].id, withReps: number.reps)
        }
    }

    private func text(_ numbers: [(Double?, Int?)]) -> [String] {
        numbers.map { weight, reps in
            "\(weight.map { String(Int(WeightUnit.pounds.value(fromKilograms: $0).rounded())) } ?? "-")x\(reps.map(String.init) ?? "-")"
        }
    }

    private func shown(_ routine: Routine, on date: Date, raises: Bool = true) throws -> [String] {
        var draft = RoutineDraft(routine)
        try reader(raises: raises).fillIn(&draft, from: routine, now: date) { _ in bench }
        return text(draft.exercises[0].sets.map { ($0.startWeightKilograms, $0.startReps) })
    }

    /// Does the routine as the workout screen fills it in.
    @discardableResult
    private func perform(_ routine: Routine, on date: Date, raises: Bool = true) throws -> [String] {
        let expected = try shown(routine, on: date, raises: raises)
        let workout = try session.start(routine, at: date)
        let exercise = workout.orderedExercises[0]
        let reading = try reader(raises: raises).reading(for: exercise, definition: bench, now: date)
        let previous = try WorkoutHistory(context: context).previousSets(for: bench.id)
        // Read before anything is ticked.
        let numbers = exercise.orderedSets.enumerated().map { index, set in
            let advice = reading?.values(for: set, in: exercise)
            let last = previous.indices.contains(index) ? previous[index] : nil
            return (set.weightKilograms ?? advice?.weightKilograms ?? last?.weightKilograms, set.reps ?? advice?.reps ?? last?.reps)
        }
        #expect(text(numbers) == expected, "the editor shows what the workout starts with")
        for (set, (weight, reps)) in zip(exercise.orderedSets, numbers) {
            try session.edit(workout) { _ in (set.weightKilograms, set.reps) = (weight, reps) }
            try session.setCompleted(true, set)
        }
        try session.finish(at: date.addingTimeInterval(3600))
        return text(numbers)
    }

    /// The stored numbers by the ID of the set.
    private func stored() throws -> [UUID: SetStart] {
        let sets = try ModelContext(container).fetch(FetchDescriptor<RoutineSet>())
        return Dictionary(uniqueKeysWithValues: sets.compactMap { set in set.start.map { (set.id, $0) } })
    }

    @Test(arguments: [(3, 6), (5, 8), (6, 10), (8, 8), (10, 15), (12, 20)])
    func aNewRangeLeavesTheSetsAlone(lower: Int, upper: Int) throws {
        let routine = try edit(nil, on: day(0)) { type([(190, 8), (190, 8), (190, 8)], in: &$0) }
        try perform(routine, on: day(1))
        // The numbers that come next are on the screen.
        #expect(try shown(routine, on: day(2)) == ["190x9", "190x9", "190x9"])
        try edit(routine, on: day(2)) { $0.repRange = .init(lower: lower, upper: upper) }
        #expect(try shown(routine, on: day(3)) == ["190x9", "190x9", "190x9"])
        #expect(try perform(routine, on: day(4)) == ["190x9", "190x9", "190x9"])
        let sets = routine.orderedExercises[0].orderedSets
        #expect(sets.allSatisfy { $0.targetRepsLower == lower && $0.targetRepsUpper == upper })
        // From then on the new range decides.
        let next = try shown(routine, on: day(5))
        #expect(next == Array(repeating: upper <= 9 ? "195x\(lower)" : "190x10", count: 3))
    }

    @Test func aRangeFurtherUpIsReachedOneRepAtATime() throws {
        let routine = try edit(nil, on: day(0)) { type([(190, 8), (190, 8), (190, 8)], in: &$0) }
        try edit(routine, on: day(0)) { $0.repRange = .init(lower: 12, upper: 15) }
        let workouts = try (1...9).map { try perform(routine, on: day(Double($0)))[0] }
        #expect(workouts == ["190x8", "190x9", "190x10", "190x11", "190x12", "190x13", "190x14", "190x15", "195x12"])
    }

    @Test func typedNumbersStartTheNextWorkoutAndThenMoveOn() throws {
        let routine = try edit(nil, on: day(0)) { type([(190, 8), (190, 8), (190, 8)], in: &$0) }
        #expect(try stored().count == 3)
        #expect(try perform(routine, on: day(1)) == ["190x8", "190x8", "190x8"])
        #expect(try perform(routine, on: day(2)) == ["190x9", "190x9", "190x9"])
        try edit(routine, on: day(3)) { $0.sets[1].startWeightKilograms = pounds(185) }
        #expect(try stored().count == 3, "the used up ones are replaced")
        #expect(try perform(routine, on: day(4)) == ["190x10", "185x10", "190x10"])
    }

    @Test(arguments: [true, false])
    func savingWithoutAChangeStoresNothing(raises: Bool) throws {
        let routine = try edit(nil, on: day(0))
        #expect(try stored().isEmpty)
        let workout = try session.start(routine, at: day(1))
        for set in workout.orderedExercises[0].orderedSets {
            try session.edit(workout) { _ in (set.weightKilograms, set.reps) = (100, 9) }
            try session.setCompleted(true, set)
        }
        try session.finish(at: day(1))
        try edit(routine, on: day(2), raises: raises) { $0.notes = "Slow" }
        #expect(try stored().isEmpty)
        #expect(routine.orderedExercises[0].orderedSets.allSatisfy { $0.weightKilograms == nil && $0.targetRepsLower == 8 })
    }

    @Test func anotherSaveKeepsThemAndPuttingThemBackRemovesThem() throws {
        let routine = try edit(nil, on: day(0)) { type([(190, 8), (190, 8), (190, 8)], in: &$0) }
        try perform(routine, on: day(1))
        try edit(routine, on: day(2)) { type([(200, 6), (200, 6), (200, 6)], in: &$0) }
        let before = try stored()
        try edit(routine, on: day(3)) { $0.notes = "Slow" }
        #expect(try stored() == before)
        try edit(routine, on: day(3)) { type([(190, 9), (190, 9), (190, 9)], in: &$0) }
        #expect(try stored().isEmpty)
    }

    /// Without this, 180, 190 and 200 would all become 190.
    @Test func setsWithDifferentWeightsKeepThem() throws {
        let routine = try edit(nil, on: day(0)) { type([(180, 11), (190, 9), (200, 8)], in: &$0) }
        #expect(try perform(routine, on: day(1)) == ["180x11", "190x9", "200x8"])
        #expect(try perform(routine, on: day(2)) == ["180x12", "190x10", "200x9"])
        #expect(try perform(routine, on: day(3)) == ["185x8", "190x11", "200x10"])
        try edit(routine, on: day(4)) { $0.repRange = .init(lower: 6, upper: 15) }
        #expect(try perform(routine, on: day(5)) == ["185x9", "190x12", "200x11"])
    }

    @Test func theyCountWhenTheSwitchIsOff() throws {
        let routine = try edit(nil, on: day(0), raises: false) { type([(190, 8), (190, 7), (190, 6)], in: &$0) }
        for date in 1...2 {
            #expect(try perform(routine, on: day(Double(date)), raises: false) == ["190x8", "190x7", "190x6"])
        }
    }

    @Test func aLighterDayIsLighterThanTheTypedNumbers() throws {
        let routine = try edit(nil, on: day(0)) { type([(200, 8), (200, 8), (200, 8)], in: &$0) }
        let workout = try session.start(routine, at: day(1))
        try session.adjust(isLighter: true, minutes: nil)
        let exercise = workout.orderedExercises[0]
        let reading = try #require(try reader().reading(for: exercise, definition: bench, now: day(1)))
        #expect(reading.values(for: exercise.orderedSets[0], in: exercise).weightKilograms == pounds(180))
    }

    @Test func fixedRepsCanStartLower() throws {
        let routine = try edit(nil, on: day(0)) {
            $0.repRange = .init(lower: 10, upper: 10)
            type([(190, 8), (190, 8), (190, 8)], in: &$0)
        }
        let workouts = try (1...4).map { try perform(routine, on: day(Double($0)))[0] }
        #expect(workouts == ["190x8", "190x10", "195x10", "200x10"])
    }

    @Test func aWarmUpKeepsItsTypedWeight() throws {
        let routine = try edit(nil, on: day(0)) {
            type([(95, 5), (190, 8), (190, 8)], in: &$0)
            $0.sets[0].kind = .warmUp
            ($0.sets[0].repsLower, $0.sets[0].repsUpper) = (5, 5)
        }
        let workout = try session.start(routine, at: day(1))
        #expect(workout.orderedExercises[0].orderedSets.map(\.weightKilograms) == [pounds(95), nil, nil])
    }

    @Test func theyAreCopiedAndGoWithTheRoutine() throws {
        let routine = try edit(nil, on: day(0)) { type([(190, 8), (190, 8), (190, 8)], in: &$0) }
        let copy = try routines.duplicate(routine)
        #expect(try stored().count == 6)
        #expect(try shown(copy, on: day(1)) == ["190x8", "190x8", "190x8"])
        try edit(copy, on: day(1)) { $0.sets.removeLast() }
        #expect(try stored().count == 5)
        try routines.delete(copy)
        #expect(try stored().count == 3)
        try routines.delete(routine)
        #expect(try stored().isEmpty)
    }

    @Test func aFailedNewRoutineLeavesNone() throws {
        struct Full: Error {}
        var draft = RoutineDraft()
        draft.name = "Mine"
        draft.add(bench, reps: 8...12)
        var exercise = draft.exercises[0]
        type([(190, 8)], in: &exercise)
        draft.update(exercise)
        let failing = RoutineStore(context: context) { _ in throw Full() }
        #expect(throws: SaveError.self) { try failing.save(draft, reader: reader()) { _ in bench } }
        try context.save()
        #expect(try stored().isEmpty)
    }
}
