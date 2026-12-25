@testable import ChalkCore
import Foundation
import SwiftData
import Testing
@testable import Chalk

@MainActor @Suite struct AdjustTodayTests {
    let app: AppModel
    let reader = FakeCycleReader()
    let routine: Routine
    let restTimer = RestTimer(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())"))

    private let squat = "Barbell_Squat"

    /// A plan day of exact and ranged rep targets, with a period logged today and cycle suggestions on.
    init() throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())"))
        settings.weightUnit = .kilograms
        settings.usesCycleData = true
        app = try AppModel(
            container: ChalkStore.inMemory(), settings: settings, cycleReader: reader, showsLiveActivity: false)
        reader.data.flow = [CycleData.Flow(start: .now, end: .now + 60, isCycleStart: true)]
        let plans = PlanStore(context: app.container.mainContext)
        let day = PlanProposal.Day(name: "A", exercises: [
            .init(exerciseID: "Barbell_Squat", sets: 3, repsLower: 6, repsUpper: 10),
            .init(exerciseID: "Pullups", sets: 3, repsLower: 8, repsUpper: 8),
        ])
        let plan = try plans.create(PlanProposal(name: "Plan", request: PlanRequest(), days: [day])) { $0 }
        routine = try plans.routines(of: plan)[0]
    }

    /// An earlier workout of the day, so there is advice to make lighter.
    private func logEarlier() throws {
        let context = app.container.mainContext
        let earlier = Workout(title: "A", startedAt: .now - 86_400, endedAt: .now - 80_000)
        earlier.routineID = routine.id
        context.insert(earlier)
        for (position, id) in [squat, "Pullups"].enumerated() {
            let exercise = WorkoutExercise(exerciseID: id, exerciseName: id, sortIndex: position)
            earlier.append(exercise)
            for index in 0..<3 {
                let set = WorkoutSet(
                    sortIndex: index, weightKilograms: id == squat ? 60 : nil, reps: 8, completedAt: .now - 82_000)
                (set.targetRepsLower, set.targetRepsUpper) = id == squat ? (6, 10) : (8, 8)
                exercise.append(set)
            }
        }
        try context.save()
    }

    private func editor(for workout: Workout) -> WorkoutEditor {
        let editor = WorkoutEditor(
            workout: workout, session: app.session, library: app.library, settings: app.settings, restTimer: restTimer)
        editor.loadHistory()
        return editor
    }

    private func start() throws -> WorkoutEditor { editor(for: try app.session.start(routine)) }

    private func ask(_ editor: WorkoutEditor) async {
        await app.cyclePrompt.ask(about: editor.workout.id) { editor.isFromPlan && editor.isUntouched }
    }

    private func setCounts(_ editor: WorkoutEditor) -> [Int] {
        editor.workout.orderedExercises.map(\.orderedSets.count)
    }

    @Test func aLighterDayBeatsAnExactRepTargetAndUndoPutsItBack() throws {
        try logEarlier()
        let editor = try start()
        let pullups = editor.workout.orderedExercises[1]
        #expect(editor.suggestion(for: .reps, in: pullups.orderedSets[0]) == 8)
        editor.adjust(isLighter: true, minutes: nil)
        #expect(setCounts(editor) == [2, 2])
        #expect(editor.setsTakenOut == 2)
        #expect(try #require(editor.suggestion(for: .reps, in: pullups.orderedSets[0])) < 8)
        let set = editor.workout.orderedExercises[0].orderedSets[0]
        #expect(try #require(editor.suggestion(for: .weight, in: set)) < 60)
        editor.adjust(isLighter: false, minutes: nil)
        #expect(setCounts(editor) == [3, 3])
        #expect(editor.adjustment == nil)
        #expect(editor.suggestion(for: .reps, in: pullups.orderedSets[0]) == 8)
    }

    @Test func theScreensOwnChangesKeepTheSetCount() throws {
        let editor = try start()
        editor.adjust(isLighter: true, minutes: nil)
        editor.showPlanChanges()
        #expect(editor.setsTakenOut == 2)
    }

    @Test func aWarmUpKeepsItsExactTargetOnALighterDay() throws {
        try logEarlier()
        let editor = try start()
        let pullups = editor.workout.orderedExercises[1]
        let set = pullups.orderedSets[0]
        editor.setKind(.warmUp, of: set)
        editor.adjust(isLighter: true, minutes: nil)
        #expect(editor.suggestion(for: .reps, in: set) == 8)
    }

    @Test func aTimeLimitCountsSetsDoneAndRemovedSetsAreNotUnfinished() throws {
        let editor = try start()
        let exercise = editor.workout.orderedExercises[0]
        editor.type("8", in: .set(exercise.orderedSets[0].id, .reps))
        _ = editor.toggle(exercise.orderedSets[0], in: exercise)
        editor.adjust(isLighter: false, minutes: 15)
        #expect(setCounts(editor).reduce(0, +) == 5)
        #expect(editor.setsTakenOut == 1)
        #expect(editor.unfinishedSetCount == 4)
        #expect(editor.finish() != nil)
    }

    @Test func noSteadyQuestionOnALighterDay() throws {
        try logEarlier()
        let editor = try start()
        editor.adjust(isLighter: true, minutes: nil)
        let exercise = editor.workout.orderedExercises[0]
        for set in exercise.orderedSets {
            editor.type("10", in: .set(set.id, .reps))
            _ = editor.toggle(set, in: exercise)
        }
        #expect(!editor.asksIfSteady(exercise))
    }

    @Test func onlyPlanWorkoutsCanBeAdjustedOrAsked() async throws {
        let editor = editor(for: try app.session.startEmpty())
        #expect(!editor.isFromPlan)
        await ask(editor)
        #expect(!app.cyclePrompt.isAsking)
        #expect(reader.reads.isEmpty)
    }

    @Test func asksOncePerStartedWorkout() async throws {
        let editor = try start()
        await ask(editor)
        #expect(app.cyclePrompt.isAsking && app.cyclePrompt.estimate == .onPeriod)
        await ask(editor)
        #expect(reader.reads.count == 1)
        app.cyclePrompt.answer(.asPlanned)
        #expect(!app.cyclePrompt.isAsking && app.cyclePrompt.estimate == .unknown)
        await ask(editor)
        #expect(!app.cyclePrompt.isAsking)
    }

    @Test func aRestoredWorkoutIsNotAskedAbout() async throws {
        try app.session.start(routine)
        let relaunched = try AppModel(
            container: app.container, settings: app.settings, cycleReader: reader, showsLiveActivity: false)
        let workout = try #require(relaunched.session.active)
        await relaunched.cyclePrompt.ask(about: workout.id) { true }
        #expect(!relaunched.cyclePrompt.isAsking)
        #expect(reader.reads.isEmpty)
    }

    @Test func neverAsksWhenOff() async throws {
        app.settings.usesCycleData = false
        await ask(try start())
        #expect(!app.cyclePrompt.isAsking)
        #expect(reader.reads.isEmpty)
    }

    @Test func loggingASetDismissesTheQuestionWithoutAnswering() async throws {
        let editor = try start()
        await ask(editor)
        let exercise = editor.workout.orderedExercises[0]
        editor.type("8", in: .set(exercise.orderedSets[0].id, .reps))
        _ = editor.toggle(exercise.orderedSets[0], in: exercise)
        #expect(!app.cyclePrompt.isAsking)
        // Its room stays, so nothing moves under the finger.
        #expect(app.cyclePrompt.estimate == .onPeriod)
        _ = editor.toggle(exercise.orderedSets[0], in: exercise)
        #expect(!app.cyclePrompt.isAsking)
    }

    @Test func nothingComesInOnceTheUserHasStarted() async throws {
        let editor = try start()
        reader.duringRead = { editor.focusChanged(to: .title) }
        await ask(editor)
        #expect(!app.cyclePrompt.isAsking && app.cyclePrompt.estimate == .unknown)
    }

    @Test func aLateAnswerFromHealthIsDropped() async throws {
        let prompt = CyclePrompt(cycle: app.cycle, patience: .zero)
        app.session.add(observer: prompt)
        let workout = try app.session.start(routine)
        await prompt.ask(about: workout.id) { true }
        #expect(!prompt.isAsking)
    }
}
