import Foundation
import SwiftData
import Testing
@testable import ChalkCore

private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
private let day: TimeInterval = 86_400

@Suite struct LighterAdviceTests {
    let advisor = ProgressionAdvisor(unit: .kilograms, step: 2.5)
    let range = ProgressionAdvisor.Target(repsLower: 8, repsUpper: 12, usesWeight: true)

    private func session(_ weight: Double?, _ reps: [Int]) -> ProgressionAdvisor.Session {
        .init(date: now - day, sets: reps.map { .init(weightKilograms: weight, reps: $0) })
    }

    @Test(arguments: [(100.0, 10, 90.0), (100, 12, 90), (60, 9, 52.5), (10, 9, 7.5), (2.5, 9, 2.5)])
    func aboutTenPercentLessWithoutAnIncrease(last: Double, reps: Int, expected: Double) throws {
        let result = try #require(advisor.lighterSuggestion(for: range, sessions: [session(last, [reps, reps])], now: now))
        #expect(result.weightKilograms == expected)
        #expect(result.reps == 8)
        #expect(result.reason == .lighterDay)
        #expect(result.message(unit: .kilograms) == "Lighter today. This won’t count against your progress.")
    }

    @Test(arguments: [(12, 8), (8, 6), (5, 4), (1, 1)])
    func bodyweightGetsFewerReps(last: Int, expected: Int) throws {
        let target = ProgressionAdvisor.Target(repsLower: 8, repsUpper: 12, usesWeight: false)
        let result = try #require(advisor.lighterSuggestion(for: target, sessions: [session(nil, [last])], now: now))
        #expect(result.reps == expected && result.weightKilograms == nil && result.reason == .lighterDay)
    }

    @Test func noHistoryStillAsksForAStartingWeight() {
        #expect(advisor.lighterSuggestion(for: range, sessions: [], now: now)?.reason == .findStartingWeight)
    }
}

@MainActor @Suite struct AdjustedProgressionTests {
    let fixture: AdjustFixture
    var store: WorkoutSessionStore { fixture.store }
    let squat = ExerciseCatalog.bundled["Barbell_Squat"]!
    var reader: ProgressionReader { ProgressionReader(context: fixture.context, steps: WeightSteps(unit: .kilograms)) }

    init() throws { fixture = try AdjustFixture() }

    private func routine(sets: Int = 4) throws -> Routine {
        try fixture.routine(sets: sets, exercises: ["Barbell_Squat"])
    }

    private func reading(_ workout: Workout, at date: Date = now) throws -> ProgressionReader.Reading {
        try #require(try reader.reading(for: workout.orderedExercises[0], definition: squat, now: date))
    }

    /// Does the workout, ticking every set left in it with the advice, or the given weight and reps.
    @discardableResult
    private func perform(
        _ routine: Routine, at date: Date, lighter: Bool = false, minutes: Int? = nil,
        weight: Double? = nil, reps: Int? = nil, leaving: Int = 0
    ) throws -> (weight: Double, reps: Int, reason: ProgressionAdvisor.Reason) {
        let workout = try store.start(routine, at: date)
        if lighter || minutes != nil { try store.adjust(isLighter: lighter, minutes: minutes) }
        let advice = try reading(workout, at: date)
        let exercise = workout.orderedExercises[0]
        let load = weight ?? advice.suggestion.weightKilograms ?? 60
        let count = reps ?? advice.suggestion.reps
        try fixture.tick(exercise, exercise.orderedSets.count - leaving, weight: load, reps: count)
        try store.finish(at: date)
        return (load, count, advice.suggestion.reason)
    }

    private func next(_ routine: Routine, at date: Date = now) throws -> ProgressionAdvisor.Suggestion {
        let workout = try store.start(routine, at: date)
        defer { try? store.discard() }
        return try reading(workout, at: date).suggestion
    }

    @Test func theCurrentLighterWorkoutIsAdvisedDownAndNeverAsksIfSteady() throws {
        let routine = try routine()
        try perform(routine, at: now - 3 * day, weight: 100, reps: 10)
        let workout = try store.start(routine, at: now)
        #expect(try reading(workout).suggestion.weightKilograms == 102.5)
        try store.adjust(isLighter: true, minutes: nil)
        let light = try reading(workout)
        #expect(light.isLighter)
        #expect(light.suggestion.weightKilograms == 90 && light.suggestion.reps == 6)
        let exercise = workout.orderedExercises[0]
        try fixture.tick(exercise, 3, weight: 100, reps: 10)
        #expect(!light.asksIfSteady(exercise))
    }

    @Test func aLighterSessionIsNotJudged() throws {
        let routine = try routine()
        try perform(routine, at: now - 7 * day, weight: 100, reps: 8)
        try perform(routine, at: now - 3 * day, lighter: true)
        let suggestion = try next(routine)
        #expect(suggestion.weightKilograms == 100 && suggestion.reps == 9)
    }

    @Test func aShortDayNeverSaysToFinishEverySet() throws {
        let routine = try fixture.routine(exercises: ["Barbell_Squat", "Barbell_Curl", "a", "b", "c"])
        try perform(routine, at: now - 3 * day, minutes: 15, weight: 60, reps: 8)
        let suggestion = try next(routine)
        #expect(suggestion.reason == .addRep)
    }

    @Test func aShortDayAsksIfSteadyByItsOwnSetCount() throws {
        let routine = try fixture.routine(exercises: ["Barbell_Squat", "Barbell_Deadlift", "a", "b"])
        let workout = try store.start(routine, at: now)
        try store.adjust(isLighter: false, minutes: 15)
        let exercise = workout.orderedExercises[0]
        #expect(exercise.orderedSets.count == 3)
        try fixture.tick(exercise, 3, weight: 60, reps: 10)
        #expect(try reading(workout).asksIfSteady(exercise))
        #expect(try reading(workout).plannedSets == nil)
    }

    @Test func aTimeLimitThatTakesNothingStillExpectsEverySet() throws {
        let routine = try routine()
        try perform(routine, at: now - 3 * day, minutes: 45, weight: 60, reps: 10, leaving: 1)
        #expect(try next(routine).reason == .finishAllSets)
    }

    @Test func valuesPreferAWeightAlreadyLogged() throws {
        let routine = try routine()
        try perform(routine, at: now - 3 * day, weight: 60, reps: 8)
        let workout = try store.start(routine, at: now)
        let exercise = workout.orderedExercises[0]
        let reading = try reading(workout)
        var values = reading.values(for: exercise.orderedSets[1], in: exercise)
        #expect(values.weightKilograms == 60 && values.reps == 9)
        try fixture.tick(exercise, 1, weight: 65, reps: 8)
        values = reading.values(for: exercise.orderedSets[1], in: exercise)
        #expect(values.weightKilograms == 65)
        try store.edit(workout) { _ in exercise.orderedSets[3].kind = .warmUp }
        values = reading.values(for: exercise.orderedSets[3], in: exercise)
        #expect(values.weightKilograms == nil && values.reps == nil)
    }

    @Test func eightWeeksWithLightAndShortDaysKeepProgressing() throws {
        let routine = try fixture.routine(exercises: ["Barbell_Squat", "Barbell_Curl", "Barbell_Deadlift"])
        var weights: [Double] = []
        for index in 0..<16 {
            let date = now - Double(16 - index) * 3.5 * day
            let lighter = index % 5 == 3
            let minutes = index % 4 == 1 ? 15 : nil
            // Two more reps than last time on ordinary days, so the top of the range comes round.
            let result = try perform(routine, at: date, lighter: lighter, minutes: minutes, weight: index == 0 ? 60 : nil,
                                     reps: index == 0 ? 8 : nil)
            #expect(result.reason != .finishAllSets && result.reason != .reduceWeight, "\(index)")
            if lighter {
                #expect(result.weight < weights.last!)
            } else {
                if let last = weights.last { #expect(result.weight >= last && result.weight - last <= 2.5, "\(index)") }
                weights.append(result.weight)
            }
        }
        #expect(weights.last! >= 62.5)
    }
}
