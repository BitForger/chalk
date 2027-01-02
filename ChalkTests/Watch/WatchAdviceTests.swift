import Foundation
import SwiftData
import Testing
@testable import Chalk
@testable import ChalkCore

@MainActor @Suite struct WatchPlanTests {
    let container: ModelContainer
    let session: WorkoutSessionStore
    let library: ExerciseLibrary
    let settings: AppSettings
    let restTimer: RestTimer
    let service: WatchService
    let defaults = UserDefaults(suiteName: "chalk.tests.\(UUID())")!
    var watch = WatchOutbox()

    init() throws {
        container = try ChalkStore.inMemory()
        session = try WorkoutSessionStore(context: container.mainContext)
        library = try ExerciseLibrary(context: container.mainContext)
        settings = AppSettings(defaults: defaults)
        settings.weightUnit = .kilograms
        settings.usesWatch = true
        restTimer = RestTimer(defaults: defaults)
        service = WatchService(
            session: session, library: library, restTimer: restTimer, settings: settings,
            health: HealthService(session: session, settings: settings), defaults: defaults)
        session.add(observer: restTimer)
        session.add(observer: service)
    }

    /// A plan's routine that was done once, with every set at the top of its range.
    private func plan(reps: ClosedRange<Int> = 6...10) throws -> Routine {
        let plans = PlanStore(context: container.mainContext)
        let day = PlanProposal.Day(name: "Day", exercises: ["Barbell_Squat", "Pullups", "Plank"].map {
            .init(exerciseID: $0, sets: 3, repsLower: reps.lowerBound, repsUpper: reps.upperBound)
        })
        let plan = try plans.create(PlanProposal(name: "Plan", request: PlanRequest(), days: [day])) { $0 }
        let routine = try plans.routines(of: plan)[0]
        let earlier = try session.start(routine, at: .now.addingTimeInterval(-86_400))
        for exercise in earlier.orderedExercises {
            for set in exercise.orderedSets {
                try session.edit(earlier) { _ in (set.weightKilograms, set.reps) = (100, reps.upperBound) }
                try session.setCompleted(true, set, at: .now.addingTimeInterval(-86_000))
            }
        }
        try session.finish(at: .now.addingTimeInterval(-85_000))
        return routine
    }

    private func start(_ routine: Routine) throws -> Workout {
        try session.start(routine, at: .now.addingTimeInterval(-600))
    }

    private func snapshot() throws -> WorkoutSnapshot { try #require(try service.currentState().workout) }

    private func failure() throws -> String? { try service.currentState().failures.last?.message }

    private func number(_ value: SetEntryValue, _ values: WatchSetValues) -> Double? {
        switch value {
        case .weight: values.weightKilograms
        case .reps: values.reps.map(Double.init)
        case .duration: values.durationSeconds
        case .distance: values.distanceMeters
        }
    }

    /// Every number the watch shows for an open set is the one the phone's workout screen shows.
    private func expectSameNumbers(
        _ shown: WorkoutSnapshot, _ workout: Workout, _ comment: Comment, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let editor = WorkoutEditor(
            workout: workout, session: session, library: library, settings: settings, restTimer: restTimer)
        editor.loadHistory()
        for exercise in workout.orderedExercises {
            for set in exercise.orderedSets where !set.isCompleted {
                for value in SetEntryValue.shown(for: library.definition(for: exercise).tracking) {
                    let phone = value.stored(in: set) ?? editor.suggestion(for: value, in: set)
                    let watch = shown.set(set.id).flatMap { number(value, $0.suggested) }
                    #expect(phone == watch, comment, sourceLocation: sourceLocation)
                }
            }
        }
    }

    private mutating func tickOnWatch(_ id: UUID, weight: Double?, in workout: Workout) throws -> WorkoutSnapshot {
        let before = try snapshot()
        let set = try #require(before.set(id))
        var values = set.suggested
        if let weight { values.weightKilograms = weight }
        watch.add(.completeSet(id, SetChange(from: set.values, to: values), isCompleted: true), workoutID: workout.id)
        return before.applying(watch.pending)
    }

    @Test(arguments: [(6, 10, false), (8, 8, false), (8, 8, true)])
    mutating func phoneAndWatchSuggestTheSame(lower: Int, upper: Int, isLighter: Bool) throws {
        let workout = try start(plan(reps: lower...upper))
        if isLighter { try session.adjust(isLighter: true, minutes: nil) }
        var shown = try snapshot()
        #expect(shown.isLighter == isLighter)
        #expect(shown.exercises[0].advice?.message?.isEmpty == false)
        expectSameNumbers(shown, workout, "at the start")

        // Out of reach of the phone, with another weight than advised.
        let first = try #require(workout.orderedExercises[0].orderedSets.first)
        shown = try tickOnWatch(first.id, weight: 70, in: workout)
        #expect(shown.exercises[0].sets[1].suggested.weightKilograms == 70)
        service.receive(watch.pending)
        expectSameNumbers(shown, workout, "as predicted by the watch")
        expectSameNumbers(try snapshot(), workout, "as sent by the phone")
    }

    /// A routine of the user's own with a rep range, done once with fewer reps from set to set.
    private func ownRoutine(done reps: [Int]) throws -> Routine {
        var draft = RoutineDraft()
        draft.name = "Own"
        draft.add(library.definition(for: "Barbell_Squat")!, reps: 8...12)
        var exercise = draft.exercises[0]
        while exercise.sets.count < reps.count { exercise.addSet() }
        draft.update(exercise)
        let routine = try RoutineStore(context: container.mainContext).save(draft)
        let earlier = try session.start(routine, at: .now.addingTimeInterval(-86_400))
        for (set, count) in zip(earlier.orderedExercises[0].orderedSets, reps) {
            try session.edit(earlier) { _ in (set.weightKilograms, set.reps) = (100, count) }
            try session.setCompleted(true, set, at: .now.addingTimeInterval(-86_000))
        }
        try session.finish(at: .now.addingTimeInterval(-85_000))
        return routine
    }

    @Test(arguments: [([12, 10, 8], [12, 11, 9], 100), ([12, 12, 12], [8, 8, 8], 102.5)] as [([Int], [Int], Double)])
    func ownRoutinesMoveOnTheSameOnPhoneAndWatch(done: [Int], next: [Int], weight: Double) throws {
        let workout = try start(ownRoutine(done: done))
        let shown = try snapshot()
        #expect(shown.exercises[0].sets.map(\.suggested.reps) == next)
        #expect(shown.exercises[0].sets.map(\.suggested.weightKilograms) == next.map { _ in weight })
        #expect(shown.isLighter == nil, "only a plan's workout can be made lighter")
        expectSameNumbers(shown, workout, "an own routine")

        settings.raisesTargets = false
        let still = try snapshot()
        #expect(still.exercises[0].sets.map(\.suggested.reps) == done)
        #expect(still.exercises[0].sets.map(\.suggested.weightKilograms) == done.map { _ in 100 })
        expectSameNumbers(still, workout, "switched off")
    }

    /// Opens the routine editor, types these numbers and saves. Returns what the editor shows when opened again.
    private func type(_ numbers: [(weight: Double, reps: Int)], in routine: Routine) throws -> [RoutineDraft.ExerciseSet] {
        let reader = ProgressionReader(context: container.mainContext, settings: settings)
        var draft = RoutineDraft(routine)
        try reader.fillIn(&draft, from: routine, definition: library.definition)
        var exercise = draft.exercises[0]
        for (index, number) in numbers.enumerated() {
            exercise.sets[index].startWeightKilograms = number.weight
            exercise.start(exercise.sets[index].id, withReps: number.reps)
        }
        draft.update(exercise)
        try RoutineStore(context: container.mainContext)
            .save(draft, to: routine, reader: reader, at: .now.addingTimeInterval(-3600), definition: library.definition)
        var saved = RoutineDraft(routine)
        try reader.fillIn(&saved, from: routine, definition: library.definition)
        return saved.exercises[0].sets
    }

    @Test(arguments: [[(90, 8), (90, 8), (90, 7)], [(80, 12), (90, 10), (100, 6)]] as [[(Double, Int)]])
    mutating func numbersTypedInTheRoutineShowEverywhere(typed: [(Double, Int)]) throws {
        let routine = try ownRoutine(done: [12, 10, 8])
        let editor = try type(typed, in: routine)
        let workout = try start(routine)
        var shown = try snapshot()
        #expect(shown.exercises[0].sets.map(\.suggested.weightKilograms) == typed.map(\.0))
        #expect(shown.exercises[0].sets.map(\.suggested.reps) == typed.map(\.1))
        #expect(shown.exercises[0].sets.map(\.suggested.reps) == editor.map(\.startReps))
        #expect(shown.exercises[0].sets.map(\.suggested.weightKilograms) == editor.map(\.startWeightKilograms))
        expectSameNumbers(shown, workout, "typed in the routine")

        shown = try tickOnWatch(try #require(shown.exercises[0].sets.first).id, weight: 70, in: workout)
        service.receive(watch.pending)
        expectSameNumbers(shown, workout, "after another weight, as predicted by the watch")
        expectSameNumbers(try snapshot(), workout, "after another weight, as sent by the phone")
    }

    @Test mutating func otherWorkoutsSuggestTheSameAndCannotGoLighter() throws {
        let routine = Routine(name: "Own")
        container.mainContext.insert(routine)
        let item = RoutineExercise(exerciseID: "Barbell_Squat", exerciseName: "Squat")
        routine.append(item)
        item.append(RoutineSet(sortIndex: 0))
        item.append(RoutineSet(sortIndex: 1))
        try container.mainContext.save()
        let workout = try start(routine)
        #expect(try snapshot().isLighter == nil)
        let first = try #require(workout.orderedExercises[0].orderedSets.first)
        let before = try snapshot()
        var values = before.set(first.id)!.suggested
        (values.weightKilograms, values.reps) = (50, 5)
        watch.add(.completeSet(first.id, SetChange(from: .init(), to: values), isCompleted: true), workoutID: workout.id)
        let shown = before.applying(watch.pending)
        #expect(shown.exercises[0].sets[1].suggested == values)
        service.receive(watch.pending)
        expectSameNumbers(shown, workout, "carried from the set above")
    }

    @Test mutating func goesLighterAndBackKeepingTheTimeLimit() throws {
        let workout = try start(plan())
        try session.adjust(isLighter: false, minutes: 45)
        let usual = try snapshot()
        let advised = try #require(usual.exercises[0].advice?.weightKilograms)

        watch.add(.setLighter(true), workoutID: workout.id)
        service.receive(watch.pending)
        #expect(try session.adjustment(of: workout)?.isLighter == true)
        #expect(try session.adjustment(of: workout)?.minutes == 45)
        let lighter = try snapshot()
        #expect(lighter.isLighter == true)
        #expect(try #require(lighter.exercises[0].advice?.weightKilograms) < advised)
        #expect(lighter.exercises[0].sets.count < usual.exercises[0].sets.count)

        // Asked again by another command, and the same command delivered again.
        watch.add(.setLighter(true), workoutID: workout.id)
        service.receive(watch.pending)
        #expect(try snapshot().exercises == lighter.exercises)

        watch.add(.setLighter(false), workoutID: workout.id)
        service.receive(watch.pending)
        #expect(try snapshot().exercises == usual.exercises)
        #expect(try session.adjustment(of: workout)?.minutes == 45)
        #expect(try failure() == nil)
    }

    @Test mutating func goingLighterMidwayOnTheWatchShowsOnTheOpenPhoneScreen() throws {
        let workout = try start(plan())
        let editor = WorkoutEditor(
            workout: workout, session: session, library: library, settings: settings, restTimer: restTimer)
        editor.loadHistory()
        let squat = workout.orderedExercises[0]
        let usual = try #require(editor.suggestion(for: .weight, in: squat.orderedSets[0]))
        _ = editor.toggle(squat.orderedSets[0], in: squat)

        watch.add(.setLighter(true), workoutID: workout.id)
        service.receive(watch.pending)
        editor.showPlanChanges()
        #expect(editor.adjustment?.isLighter == true)
        #expect(editor.setsTakenOut == nil)
        let next = try #require(squat.orderedSets.first { !$0.isCompleted })
        #expect(try #require(editor.suggestion(for: .weight, in: next)) < usual, "not the weight logged before")
        expectSameNumbers(try snapshot(), workout, "lighter midway")

        watch.add(.setLighter(false), workoutID: workout.id)
        service.receive(watch.pending)
        editor.showPlanChanges()
        #expect(editor.adjustment == nil)
        #expect(editor.suggestion(for: .weight, in: next) == usual)
    }

    @Test mutating func aLateRequestToGoLighterDoesNothing() throws {
        let workout = try start(plan())
        watch.add(.setLighter(true), workoutID: workout.id)
        try session.setCompleted(true, try #require(workout.orderedExercises[0].orderedSets.first))
        try session.finish()
        let count = workout.completedSets.count
        service.receive(watch.pending)
        #expect(workout.completedSets.count == count)
        #expect(try session.adjustment(of: workout) == nil)
        #expect(try failure() == WatchCommandError.workoutEnded.errorDescription)
    }

    @Test(arguments: [true, false])
    mutating func aSetLoggedOnTheWatchSurvivesGoingLighter(onPhone: Bool) throws {
        let workout = try start(plan())
        let before = try snapshot()
        let last = try #require(before.exercises[0].sets.last)
        // The watch has not heard yet that the set was taken out.
        if onPhone {
            try session.adjust(isLighter: true, minutes: nil)
        } else {
            watch.add(.setLighter(true), workoutID: workout.id)
            service.receive(watch.pending)
        }
        #expect(try snapshot().set(last.id) == nil)
        var values = last.suggested
        values.weightKilograms = 77.5
        watch.add(.completeSet(last.id, SetChange(from: last.values, to: values), isCompleted: true), workoutID: workout.id)
        service.receive(watch.pending)
        #expect(try failure() == nil)
        let restored = try #require(workout.orderedExercises[0].orderedSets.last)
        #expect(restored.id == last.id && restored.isCompleted && restored.weightKilograms == 77.5)

        // Going back does not add it a second time.
        try session.adjust(isLighter: false, minutes: nil)
        #expect(workout.orderedExercises[0].orderedSets.map(\.id) == before.exercises[0].sets.map(\.id))
        #expect(workout.orderedExercises[0].orderedSets.last?.weightKilograms == 77.5)
    }

    @Test mutating func aSetTheUserDeletedStaysDeleted() throws {
        let workout = try start(plan())
        try session.adjust(isLighter: true, minutes: nil)
        let set = try #require(workout.orderedExercises[0].orderedSets.first)
        let id = set.id
        try session.remove(set)
        watch.add(.completeSet(id, SetChange(from: .init(), to: .init(reps: 5)), isCompleted: true), workoutID: workout.id)
        service.receive(watch.pending)
        #expect(try failure() == WatchCommandError.setMissing.errorDescription)
    }

    @Test(arguments: [true, false])
    mutating func changingASetOnTheWatchForgetsAnOutdatedSteadyAnswer(byUnticking: Bool) throws {
        let workout = try start(plan())
        let exercise = workout.orderedExercises[0]
        for set in exercise.orderedSets {
            try session.edit(workout) { _ in (set.weightKilograms, set.reps) = (100, 10) }
            try session.setCompleted(true, set)
        }
        _ = try snapshot()
        try session.setSteady(true, for: exercise)
        let history = WorkoutHistory(context: container.mainContext)

        // A rest or a change that keeps every set at the top leaves the answer.
        let set = exercise.orderedSets[0]
        let values = set.watchValues
        var heavier = values
        heavier.reps = 11
        watch.add(.changeSet(set.id, SetChange(from: values, to: heavier)), workoutID: workout.id)
        service.receive(watch.pending)
        #expect(try history.steadiness(for: [exercise.id]) == [exercise.id: true])

        if byUnticking {
            watch.add(.completeSet(set.id, SetChange(from: heavier, to: heavier), isCompleted: false), workoutID: workout.id)
        } else {
            var fewer = heavier
            fewer.reps = 7
            watch.add(.changeSet(set.id, SetChange(from: heavier, to: fewer)), workoutID: workout.id)
        }
        service.receive(watch.pending)
        #expect(try history.steadiness(for: [exercise.id]).isEmpty)
    }
}
