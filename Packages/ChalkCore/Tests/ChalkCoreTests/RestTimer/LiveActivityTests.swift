import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct NextSetTests {
    let context: ModelContext
    let workout = Workout(title: "Push", startedAt: Date(timeIntervalSince1970: 1_000))

    init() throws {
        context = ModelContext(try ChalkStore.inMemory())
        context.insert(workout)
    }

    @discardableResult
    func add(_ name: String, done: [Double?], superset: UUID? = nil) -> WorkoutExercise {
        let exercise = WorkoutExercise(exerciseID: name, exerciseName: name, sortIndex: workout.orderedExercises.count)
        exercise.supersetID = superset
        exercise.workout = workout
        for (index, time) in done.enumerated() {
            WorkoutSet(sortIndex: index, weightKilograms: 60, reps: 5, completedAt: time.map(Date.init(timeIntervalSince1970:)))
                .exercise = exercise
        }
        return exercise
    }

    @Test func emptyWorkoutHasNone() {
        #expect(workout.nextSet(unit: .kilograms) == nil)
    }

    @Test func staysOnTheExerciseDoneLast() {
        add("Bench", done: [nil, nil])
        add("Press", done: [1, nil, nil])
        #expect(workout.nextSet(unit: .kilograms)
            == NextSet(exerciseName: "Press", number: 2, count: 3, detail: "60 kg × 5"))
    }

    @Test func movesOnThenWrapsAround() {
        add("Bench", done: [nil])
        add("Press", done: [1])
        let last = add("Fly", done: [nil])
        #expect(workout.nextSet(unit: .kilograms)?.exerciseName == "Fly")
        last.orderedSets[0].completedAt = Date(timeIntervalSince1970: 2)
        #expect(workout.nextSet(unit: .kilograms)?.exerciseName == "Bench")
    }

    @Test func supersetsAlternate() {
        let id = UUID()
        add("Curl", done: [1, nil], superset: id)
        let second = add("Dip", done: [nil, nil], superset: id)
        #expect(workout.nextSet(unit: .kilograms)?.exerciseName == "Dip")
        second.orderedSets[0].completedAt = Date(timeIntervalSince1970: 2)
        #expect(workout.nextSet(unit: .kilograms)?.exerciseName == "Curl")
    }

    @Test func allDoneHasNone() {
        add("Bench", done: [1, 2])
        #expect(workout.nextSet(unit: .kilograms) == nil)
        let state = WorkoutActivityState(workout: workout, unit: .kilograms, rest: nil)
        #expect(state.completedSets == 2 && state.totalSets == 2)
    }

    @Test func summaryUsesTargetsUntilRepsAreEntered() {
        let set = WorkoutSet(weightKilograms: 20)
        set.targetRepsLower = 5
        set.targetRepsUpper = 8
        #expect(set.summary(unit: .kilograms) == "20 kg × 5–8")
        set.reps = 6
        #expect(set.summary(unit: .kilograms) == "20 kg × 6")
        #expect(WorkoutSet().summary(unit: .kilograms) == nil)
        #expect(WorkoutSet(reps: 12).summary(unit: .kilograms) == "12 reps")
        #expect(WorkoutSet(reps: 1).summary(unit: .kilograms) == "1 rep")
        #expect(WorkoutSet(durationSeconds: 90).summary(unit: .kilograms) == "1:30")
    }

    @Test func longNamesStayUnderTheSystemLimit() throws {
        workout.title = String(repeating: "é", count: 5_000)
        add(String(repeating: "é", count: 5_000), done: [nil])
        let state = WorkoutActivityState(workout: workout, unit: .kilograms, rest: Date.now...Date.now)
        #expect(try JSONEncoder().encode(state).count < 4_000)
    }
}

@Suite struct LiveActivityPlanTests {
    let workout = UUID()
    let now = Date(timeIntervalSince1970: 1_000_000)

    func plan(
        active: Bool = true, _ existing: [LiveActivityPlan.Existing] = [], startedHoursAgo: Double? = nil
    ) -> LiveActivityPlan {
        LiveActivityPlan(
            activeWorkoutID: active ? workout : nil, existing: existing,
            lastStarted: startedHoursAgo.map { .init(workoutID: workout, date: now.addingTimeInterval(-$0 * 3_600)) },
            now: now)
    }

    @Test func startsWhenThereIsNone() {
        #expect(plan().needsNew)
        let other = LiveActivityPlan.Started(workoutID: UUID(), date: now)
        #expect(LiveActivityPlan(activeWorkoutID: workout, existing: [], lastStarted: other, now: now).needsNew)
    }

    @Test func adoptsOneAndEndsTheRest() {
        let plan = plan([
            .init(id: "old", workoutID: UUID(), state: .running),
            .init(id: "mine", workoutID: workout, state: .running),
            .init(id: "copy", workoutID: workout, state: .running),
        ], startedHoursAgo: 1)
        #expect(plan.keep == "mine" && plan.end == ["old", "copy"] && !plan.needsNew)
    }

    @Test func replacesOneTheSystemEnded() {
        let ended = plan([.init(id: "expired", workoutID: workout, state: .ended)], startedHoursAgo: 8)
        #expect(ended.needsNew && ended.end == ["expired"])
        // Also after it has left the Lock Screen by itself.
        #expect(plan(startedHoursAgo: 12).needsNew)
    }

    @Test func doesNotBringBackOneTheUserRemoved() {
        #expect(!plan(startedHoursAgo: 1).needsNew)
        #expect(!plan([.init(id: "swiped", workoutID: workout, state: .dismissed)], startedHoursAgo: 1).needsNew)
    }

    @Test func clearsLeftoversWithoutAWorkout() {
        let plan = plan(active: false, [.init(id: "old", workoutID: workout, state: .running)], startedHoursAgo: 1)
        #expect(!plan.needsNew && plan.keep == nil && plan.end == ["old"])
    }
}

@MainActor @Suite struct WidgetSnapshotTests {
    let context: ModelContext
    let calendar: Calendar
    let now: Date

    init() throws {
        context = ModelContext(try ChalkStore.inMemory())
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        calendar.firstWeekday = 2
        self.calendar = calendar
        // A Wednesday.
        now = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12)))
    }

    func add(daysAgo: Double, routine: Routine? = nil, finished: Bool = true) {
        let start = now.addingTimeInterval(-daysAgo * 86_400)
        let workout = Workout(title: "W\(daysAgo)", startedAt: start, endedAt: finished ? start.addingTimeInterval(60) : nil)
        workout.routineID = routine?.id
        context.insert(workout)
    }

    @Test func emptyStore() throws {
        let snapshot = try WidgetSnapshot(context: context, now: now, calendar: calendar)
        #expect(snapshot.days.count == 7)
        #expect(snapshot.workoutsThisWeek == 0 && snapshot.lastWorkout == nil && snapshot.nextRoutine == nil)
    }

    @Test func countsOnlyFinishedWorkoutsOfThisWeek() throws {
        add(daysAgo: 0, finished: false)
        add(daysAgo: 1)
        add(daysAgo: 1.1)
        add(daysAgo: 3) // Sunday, last week.
        try context.save()
        let snapshot = try WidgetSnapshot(context: context, now: now, calendar: calendar)
        #expect(snapshot.workoutsThisWeek == 2)
        #expect(snapshot.days.map(\.isTrained) == [false, true, false, false, false, false, false])
        #expect(snapshot.lastWorkout?.title == "W1.0")
        #expect(!context.hasChanges)
    }

    @Test func nextRoutineFollowsTheLastUsed() throws {
        let routines = (0..<3).map { Routine(name: "R\($0)", sortIndex: $0) }
        routines.forEach(context.insert)
        try context.save()
        func next() throws -> String? { try WidgetSnapshot(context: context, now: now, calendar: calendar).nextRoutine?.name }
        #expect(try next() == "R0")
        add(daysAgo: 5, routine: routines[0])
        #expect(try next() == "R1")
        add(daysAgo: 4, routine: routines[2])
        add(daysAgo: 1) // Not from a routine, so it does not count.
        #expect(try next() == "R0")
    }
}
