@testable import ChalkCore
import Foundation
import Observation
import SwiftData
import Testing
@testable import Chalk

@MainActor @Suite struct WorkoutEditorTests {
    let app: AppModel
    let workout: Workout
    let editor: WorkoutEditor
    let restTimer = RestTimer(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())"))

    init() throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())"))
        settings.weightUnit = .pounds
        app = try AppModel(container: ChalkStore.inMemory(), settings: settings)
        workout = try app.session.startEmpty(title: "Test")
        editor = WorkoutEditor(
            workout: workout, session: app.session, library: app.library, settings: settings, restTimer: restTimer)
    }

    @discardableResult
    private func add(_ id: String) throws -> WorkoutExercise {
        editor.add([try #require(app.library.definition(for: id))])
        return try #require(workout.orderedExercises.last)
    }

    private func savedSets() throws -> [WorkoutSet] {
        try ModelContext(app.container).fetch(FetchDescriptor<WorkoutSet>(sortBy: [SortDescriptor(\.sortIndex)]))
    }

    private func logEarlier(_ id: String, weight: Double, reps: Int) throws {
        let context = app.container.mainContext
        let earlier = Workout(title: "Earlier", startedAt: .now - 86_400, endedAt: .now - 80_000)
        context.insert(earlier)
        let exercise = WorkoutExercise(exerciseID: id, exerciseName: id)
        exercise.workout = earlier
        WorkoutSet(weightKilograms: weight, reps: reps, completedAt: .now - 82_000).exercise = exercise
        try context.save()
        editor.loadHistory()
    }

    @Test func typedValuesAreSavedWhenFocusMoves() throws {
        let set = try add("Barbell_Squat").orderedSets[0]
        editor.type("135", in: .set(set.id, .weight))
        editor.type("5", in: .set(set.id, .reps))
        #expect(abs(try #require(savedSets()[0].weightKilograms) - 61.2349) < 0.001)
        #expect(try savedSets()[0].reps == nil)
        editor.flush()
        #expect(try savedSets()[0].reps == 5)
    }

    @Test func typedValuesAreSavedAfterAPause() async throws {
        let set = try add("Barbell_Squat").orderedSets[0]
        editor.type("8", in: .set(set.id, .reps))
        // Usually one second. Other tests share the main thread and can delay it.
        let deadline = ContinuousClock.now + .seconds(20)
        while try savedSets()[0].reps == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(try savedSets()[0].reps == 8)
    }

    @Test func typingOnlyUpdatesTheFocusedField() throws {
        let set = try add("Barbell_Squat").orderedSets[0]
        let (weight, reps) = (WorkoutEntryField.set(set.id, .weight), WorkoutEntryField.set(set.id, .reps))
        editor.type("1", in: weight)
        nonisolated(unsafe) var updates: [String] = []
        withObservationTracking { _ = editor.text(for: weight, stored: "") } onChange: { updates.append("weight") }
        withObservationTracking { _ = editor.text(for: reps, stored: "") } onChange: { updates.append("reps") }
        editor.type("10", in: weight)
        #expect(updates == ["weight"])
    }

    @Test func visitingAFieldNeverRewritesItsValue() throws {
        let set = try add("Barbell_Squat").orderedSets[0]
        try app.session.edit(workout) { _ in set.weightKilograms = 60 }
        editor.focusChanged(to: .set(set.id, .weight))
        #expect(editor.draft == "132.28")
        editor.type("132.28", in: .set(set.id, .weight))
        editor.focusChanged(to: nil)
        #expect(set.weightKilograms == 60)
    }

    @Test func tickingFillsSuggestionsAndStartsTheRest() throws {
        try logEarlier("Barbell_Squat", weight: 80, reps: 5)
        let exercise = try add("Barbell_Squat")
        editor.setRestSeconds(75, for: exercise)
        let set = exercise.orderedSets[0]
        #expect(editor.toggle(set, in: exercise) == nil)
        #expect(set.isCompleted && set.weightKilograms == 80 && set.reps == 5)
        #expect(restTimer.duration == 75)
        restTimer.stop()
        _ = editor.toggle(set, in: exercise)
        #expect(!set.isCompleted)
        #expect(!restTimer.isRunning())
    }

    @Test func tickingAnEmptySetAsksForItsNumbers() throws {
        let exercise = try add("Barbell_Squat")
        let set = exercise.orderedSets[0]
        #expect(editor.toggle(set, in: exercise) == .set(set.id, .reps))
        #expect(!set.isCompleted)
        #expect(!restTimer.isRunning())
    }

    @Test func setsWithoutHistorySuggestTheSetAbove() throws {
        let exercise = try add("Barbell_Squat")
        editor.addSet(to: exercise)
        let sets = exercise.orderedSets
        #expect(editor.suggestion(for: .reps, in: sets[1]) == nil)
        editor.type("6", in: .set(sets[0].id, .reps))
        editor.flush()
        #expect(editor.suggestion(for: .reps, in: sets[1]) == 6)
        try app.session.edit(workout) { _ in (sets[1].targetRepsLower, sets[1].targetRepsUpper) = (8, 8) }
        #expect(editor.suggestion(for: .reps, in: sets[1]) == 8)
    }

    @Test func automaticRestCanBeOff() throws {
        app.settings.startsRestAutomatically = false
        let exercise = try add("Pullups")
        editor.type("8", in: .set(exercise.orderedSets[0].id, .reps))
        _ = editor.toggle(exercise.orderedSets[0], in: exercise)
        #expect(exercise.orderedSets[0].isCompleted)
        #expect(!restTimer.isRunning())
    }

    @Test func recordsCountEarlierSetsOfTheSameWorkout() throws {
        try logEarlier("Barbell_Squat", weight: 80, reps: 5)
        let exercise = try add("Barbell_Squat")
        for (index, pounds) in ["200", "190"].enumerated() {
            if index > 0 { editor.addSet(to: exercise) }
            let set = exercise.orderedSets[index]
            editor.type(pounds, in: .set(set.id, .weight))
            editor.type("1", in: .set(set.id, .reps))
            _ = editor.toggle(set, in: exercise)
        }
        let sets = exercise.orderedSets
        // 200 lb beats the earlier 80 kg. 190 lb would too, but not the 200 lb just done.
        #expect(editor.records[sets[0].id] == [.heaviestWeight])
        #expect(editor.records[sets[1].id] == nil)
        let summary = try #require(editor.finish())
        #expect(summary.setCount == 2)
        #expect(summary.records.map(\.kinds) == [[.heaviestWeight]])
        #expect(app.session.active == nil)
    }

    @Test func copyingPreviousReplacesTheDraft() throws {
        try logEarlier("Barbell_Squat", weight: 80, reps: 5)
        let exercise = try add("Barbell_Squat")
        let set = exercise.orderedSets[0]
        editor.type("9", in: .set(set.id, .reps))
        editor.copyPrevious(try #require(editor.previousSet(for: set, in: exercise)), to: set, style: .weightAndReps)
        #expect(editor.draft == "5")
        editor.focusChanged(to: nil)
        #expect(set.reps == 5 && set.weightKilograms == 80)
    }

    @Test func warmUpsAreNotOfferedForWorkingSets() throws {
        try logEarlier("Barbell_Squat", weight: 80, reps: 5)
        let earlier = try #require(try WorkoutHistory(context: app.container.mainContext).finished().first)
        try app.session.edit(earlier) { workout in
            WorkoutSet(sortIndex: -1, kind: .warmUp, weightKilograms: 40, reps: 10, completedAt: .now)
                .exercise = workout.orderedExercises[0]
        }
        editor.loadHistory()
        let exercise = try add("Barbell_Squat")
        let set = exercise.orderedSets[0]
        #expect(editor.suggestion(for: .weight, in: set) == 80)
        editor.setKind(.warmUp, of: set)
        #expect(editor.suggestion(for: .weight, in: set) == 40)
    }

    @Test func charactersThatDoNotBelongAreTakenBack() throws {
        let set = try add("Barbell_Squat").orderedSets[0]
        editor.type("8", in: .set(set.id, .reps))
        editor.type("8.", in: .set(set.id, .reps))
        editor.type("8.x", in: .set(set.id, .reps))
        editor.tidyDraft()
        #expect(editor.draft == "8.")
        editor.type("-", in: .set(set.id, .weight))
        editor.tidyDraft()
        #expect(editor.draft == "")
    }

    @Test func steppingATimeStopsAtZero() throws {
        try logEarlier("Plank", weight: 0, reps: 0)
        let exercise = try add("Plank")
        let set = exercise.orderedSets[0]
        editor.type("7", in: .set(set.id, .duration))
        editor.tidyDraft()
        for _ in 0..<3 {
            editor.step(up: false)
            editor.tidyDraft()
        }
        #expect(editor.draft == "0:00")
        editor.flush()
        #expect(set.durationSeconds == 0)
    }

    /// Only one set is on screen, so there is nothing to go to after its last number.
    @Test func nextStaysInTheSet() throws {
        let squat = try add("Barbell_Squat")
        editor.addSet(to: squat)
        let plank = try add("Plank")
        let set = squat.orderedSets[0]
        editor.focusChanged(to: .set(set.id, .weight))
        #expect(editor.nextField == .set(set.id, .reps))
        editor.focusChanged(to: .set(set.id, .reps))
        #expect(editor.nextField == nil)
        editor.focusChanged(to: .set(plank.orderedSets[0].id, .duration))
        #expect(editor.nextField == nil)
    }

    // MARK: The set on screen

    /// A bench press with three sets that take 60 kg, then a plank.
    private func addTwoExercises() throws -> (bench: WorkoutExercise, plank: WorkoutExercise) {
        let bench = try add("Barbell_Bench_Press_-_Medium_Grip")
        for _ in 0..<2 { editor.addSet(to: bench) }
        let plank = try add("Plank")
        try app.session.edit(workout) { _ in
            for set in bench.orderedSets { (set.weightKilograms, set.reps) = (60, 5) }
            plank.orderedSets[0].durationSeconds = 60
        }
        editor.followWorkout()
        return (bench, plank)
    }

    @Test func theScreenFollowsTheWorkoutUntilTheUserGoesElsewhere() throws {
        let (bench, plank) = try addTwoExercises()
        #expect(editor.currentSet === bench.orderedSets[0])
        _ = editor.toggle(bench.orderedSets[0], in: bench)
        #expect(editor.currentSet === bench.orderedSets[1])
        #expect(editor.lastCompletedSet === bench.orderedSets[0])

        editor.show(plank)
        #expect(editor.currentSet === plank.orderedSets[0])
        // Sets ticked on the watch do not take the user away from what they are looking at.
        try app.session.setCompleted(true, bench.orderedSets[1])
        #expect(editor.currentSet === plank.orderedSets[0])
        // Ticking the chosen set goes on with what is left.
        _ = editor.toggle(plank.orderedSets[0], in: plank)
        #expect(editor.currentSet === bench.orderedSets[2])
        _ = editor.toggle(bench.orderedSets[2], in: bench)
        #expect(editor.currentSet == nil)
    }

    @Test func untickingAndRemovingStayWithTheExercise() throws {
        let (bench, _) = try addTwoExercises()
        let sets = bench.orderedSets
        for set in sets { _ = editor.toggle(set, in: bench) }
        _ = editor.toggle(sets[0], in: bench)
        #expect(!sets[0].isCompleted)
        #expect(editor.currentSet === sets[0])
        editor.remove(sets[0])
        #expect(editor.currentSet?.exercise === bench)
        editor.remove(bench)
        #expect(editor.currentSet?.exercise?.exerciseID == "Plank")
    }

    @Test func theButtonsBesideANumberSaveItOnce() throws {
        app.settings.weightUnit = .kilograms
        let (bench, _) = try addTwoExercises()
        let set = bench.orderedSets[0]
        editor.step(.weight, of: set, up: true)
        editor.step(.weight, of: set, up: true)
        editor.step(.reps, of: set, up: false)
        #expect(editor.number(.weight, of: set) == 65)
        #expect(editor.number(.reps, of: set) == 4)
        #expect(set.weightKilograms == 60)
        editor.flush()
        #expect(set.weightKilograms == 65)
        #expect(set.reps == 4)
        #expect(try savedSets().contains { $0.weightKilograms == 65 && $0.reps == 4 })
    }

    @Test func tickingLogsNumbersThatWereJustStepped() throws {
        app.settings.weightUnit = .kilograms
        let (bench, _) = try addTwoExercises()
        let set = bench.orderedSets[0]
        editor.step(.weight, of: set, up: true)
        _ = editor.toggle(set, in: bench)
        #expect(set.isCompleted)
        #expect(set.weightKilograms == 62.5)
    }

    /// A superset rests after each round, not in the middle of one.
    @Test func aSupersetGoesStraightOnToItsPartner() throws {
        let squat = try add("Barbell_Squat")
        let pullups = try add("Pullups")
        for exercise in [squat, pullups] { editor.addSet(to: exercise) }
        try app.session.edit(workout) { _ in
            for set in squat.orderedSets + pullups.orderedSets { set.reps = 5 }
        }
        editor.joinWithNext(squat)
        editor.followWorkout()

        #expect(editor.partnerWithoutRest(after: squat.orderedSets[0]) === pullups)
        _ = editor.toggle(squat.orderedSets[0], in: squat)
        #expect(!restTimer.isRunning())
        #expect(editor.currentSet === pullups.orderedSets[0])
        #expect(editor.partnerWithoutRest(after: pullups.orderedSets[0]) == nil)
        _ = editor.toggle(pullups.orderedSets[0], in: pullups)
        #expect(restTimer.isRunning())
        #expect(editor.currentSet === squat.orderedSets[1])
    }

    @Test func finishingWithNothingLoggedReportsIt() throws {
        try add("Barbell_Squat")
        #expect(editor.finish() == nil)
        #expect(editor.error as? SessionError == .nothingLogged)
        #expect(app.session.active === workout)
    }

    @Test func typingAfterDiscardIsIgnored() throws {
        let set = try add("Barbell_Squat").orderedSets[0]
        editor.type("5", in: .set(set.id, .reps))
        #expect(editor.discard() == nil)
        editor.flush()
        #expect(editor.error == nil)
        #expect(app.session.active == nil)
    }

    @Test func aFailedSaveKeepsEverythingAndStillFinishes() throws {
        var isFull = false
        let session = try WorkoutSessionStore(context: app.container.mainContext) { context in
            if isFull { throw CocoaError(.fileWriteOutOfSpace) }
            try context.save()
        }
        let workout = try #require(session.active)
        let editor = WorkoutEditor(
            workout: workout, session: session, library: app.library, settings: app.settings, restTimer: restTimer)
        editor.add([try #require(app.library.definition(for: "Pullups"))])
        let exercise = workout.orderedExercises[0]
        let set = exercise.orderedSets[0]
        isFull = true
        editor.type("8", in: .set(set.id, .reps))
        _ = editor.toggle(set, in: exercise)
        #expect(editor.error is SaveError)
        #expect(set.reps == 8 && set.isCompleted)
        #expect(restTimer.isRunning())
        let summary = try #require(editor.finish())
        #expect(summary.setCount == 1 && summary.saveError != nil)
        #expect(session.active == nil)
        isFull = false
        try session.saveIfNeeded()
        #expect(try savedSets().map(\.reps) == [8])
    }

    @Test func supersetsJoinMoveAndSplit() throws {
        for id in ["Barbell_Squat", "Pullups", "Plank"] { try add(id) }
        func positions() -> [Int] {
            let all = WorkoutSupersets.positions(workout.orderedExercises)
            return workout.orderedExercises.map { all[$0.id]?.index ?? -1 }
        }
        editor.joinWithNext(workout.orderedExercises[0])
        #expect(positions() == [0, 1, -1])
        editor.joinWithNext(workout.orderedExercises[1])
        #expect(positions() == [0, 1, 2])
        editor.leaveSuperset(workout.orderedExercises[1])
        #expect(positions() == [-1, -1, -1])
        #expect(workout.orderedExercises.allSatisfy { $0.supersetID == nil })
        editor.joinWithNext(workout.orderedExercises[0])
        let ids = workout.orderedExercises.map(\.id)
        editor.reorder([ids[0], ids[2], ids[1]])
        #expect(positions() == [-1, -1, -1])
        #expect(workout.orderedExercises.allSatisfy { $0.supersetID == nil })
    }

    // MARK: Plans

    private let squatID = "Barbell_Squat"

    /// Starts a day of a plan whose squat was last done for `reps` at `weight`, and an editor for it.
    private func planEditor(
        weight: Double = 60, reps: Int = 10, routineWeight: Double? = nil
    ) throws -> (WorkoutEditor, WorkoutExercise) {
        _ = editor.discard()
        app.settings.weightUnit = .kilograms
        let context = app.container.mainContext
        let plans = PlanStore(context: context)
        let day = PlanProposal.Day(
            name: "A", exercises: [.init(exerciseID: squatID, sets: 3, repsLower: 6, repsUpper: 10)])
        let plan = try plans.create(PlanProposal(name: "Plan", request: PlanRequest(), days: [day])) { $0 }
        let routine = try plans.routines(of: plan)[0]
        for set in routine.orderedExercises[0].orderedSets { set.weightKilograms = routineWeight }
        let earlier = Workout(title: "A", startedAt: .now - 86_400, endedAt: .now - 80_000)
        earlier.routineID = routine.id
        context.insert(earlier)
        let done = WorkoutExercise(exerciseID: squatID, exerciseName: "Squat")
        earlier.append(done)
        for index in 0..<3 {
            let set = WorkoutSet(sortIndex: index, weightKilograms: weight, reps: reps, completedAt: .now - 82_000)
            (set.targetRepsLower, set.targetRepsUpper) = (6, 10)
            done.append(set)
        }
        try context.save()
        let workout = try app.session.start(routine)
        let editor = WorkoutEditor(
            workout: workout, session: app.session, library: app.library, settings: app.settings, restTimer: restTimer)
        editor.loadHistory()
        return (editor, workout.orderedExercises[0])
    }

    @Test func thePlanSuggestsWithoutWritingAnything() throws {
        let (editor, exercise) = try planEditor()
        let set = exercise.orderedSets[0]
        #expect(editor.suggestion(for: .weight, in: set) == 62.5)
        #expect(editor.suggestion(for: .reps, in: set) == 6)
        #expect(editor.previousSet(for: set, in: exercise)?[.weight] == 60)
        #expect(set.weightKilograms == nil && set.reps == nil)
        _ = editor.toggle(set, in: exercise)
        #expect(set.weightKilograms == 62.5 && set.reps == 6)
        let routine = try #require(try RoutineStore(context: app.container.mainContext).all().first)
        #expect(routine.orderedExercises[0].orderedSets.allSatisfy { $0.weightKilograms == nil })
    }

    @Test func aLoggedWeightCarriesToTheFollowingSets() throws {
        let (editor, exercise) = try planEditor()
        let sets = exercise.orderedSets
        editor.type("55", in: .set(sets[0].id, .weight))
        _ = editor.toggle(sets[0], in: exercise)
        #expect(editor.suggestion(for: .weight, in: sets[1]) == 55)
        #expect(editor.suggestion(for: .weight, in: sets[2]) == 55)
    }

    @Test func warmUpsGetNoPlanAdvice() throws {
        let (editor, exercise) = try planEditor()
        let set = exercise.orderedSets[0]
        editor.setKind(.warmUp, of: set)
        #expect(editor.suggestion(for: .weight, in: set) == nil)
        #expect(editor.suggestion(for: .reps, in: set) == 6)
    }

    @Test func aWeightStoredInTheRoutineGivesWayToHistory() throws {
        let (editor, exercise) = try planEditor(routineWeight: 40)
        let set = exercise.orderedSets[0]
        _ = editor.toggle(set, in: exercise)
        #expect(set.weightKilograms == 62.5)
    }

    @Test func otherWorkoutsSuggestLastTime() throws {
        try logEarlier(squatID, weight: 80, reps: 10)
        let exercise = try add(squatID)
        try app.session.edit(workout) { _ in
            (exercise.orderedSets[0].targetRepsLower, exercise.orderedSets[0].targetRepsUpper) = (6, 10)
        }
        editor.loadHistory()
        #expect(editor.readings.isEmpty)
        #expect(editor.suggestion(for: .weight, in: exercise.orderedSets[0]) == 80)
        #expect(editor.suggestion(for: .reps, in: exercise.orderedSets[0]) == 10)
    }

    @Test func theSteadyAnswerIsSavedChangedAndForgottenWithAnUntickedSet() throws {
        let (editor, exercise) = try planEditor()
        for set in exercise.orderedSets {
            #expect(!editor.asksIfSteady(exercise))
            editor.type("10", in: .set(set.id, .reps))
            _ = editor.toggle(set, in: exercise)
        }
        #expect(editor.asksIfSteady(exercise))
        let history = WorkoutHistory(context: ModelContext(app.container))
        editor.setSteady(true, for: exercise)
        editor.setSteady(false, for: exercise)
        #expect(editor.steady[exercise.id] == false)
        #expect(try history.steadiness(for: [exercise.id]) == [exercise.id: false])
        _ = editor.toggle(exercise.orderedSets[2], in: exercise)
        #expect(!editor.asksIfSteady(exercise))
        #expect(editor.steady.isEmpty)
        #expect(try WorkoutHistory(context: ModelContext(app.container)).steadiness(for: [exercise.id]).isEmpty)
    }

    @Test func swappingRefreshesHistoryAndAdvice() throws {
        let (editor, exercise) = try planEditor()
        let curl = try #require(app.library.definition(for: "Barbell_Curl"))
        editor.replaceExercise(exercise.id, with: curl)
        #expect(exercise.exerciseID == curl.id)
        #expect(editor.readings[exercise.id]?.suggestion.reason == .findStartingWeight)
        #expect(editor.previousSet(for: exercise.orderedSets[0], in: exercise) == nil)
    }
}
