import ChalkCore
import Foundation
import SwiftData
import Testing
@testable import Chalk

@MainActor @Suite struct WorkoutDraftTests {
    let store: HistoryTestStore

    init() throws { store = try HistoryTestStore() }

    private func squats(_ sets: [WorkoutSet]) throws -> Workout {
        try store.log("Legs", exercises: [(HistoryTestStore.squat, sets)])
    }

    @Test func editingADraftDoesNotTouchTheWorkout() throws {
        let workout = try squats([store.lift(100, 5)])
        var draft = store.draft(workout)
        draft.title = "Changed"
        draft.exercises[0].sets[0].weight.text = "1"
        draft.addSet(to: draft.exercises[0].id)
        #expect(!store.container.mainContext.hasChanges)
        #expect(workout.title == "Legs")
        #expect(workout.completedSets.map(\.weightKilograms) == [100])
    }

    @Test func savesEveryKindOfChangeAtOnce() throws {
        let workout = try store.log("Legs", exercises: [
            (HistoryTestStore.squat, [store.lift(100, 5), store.lift(100, 4), store.lift(100, 3)]),
            (HistoryTestStore.bench, [store.lift(60, 5)]),
        ])
        var draft = store.draft(workout)
        draft.title = " Heavy Legs "
        draft.notes = "Good"
        draft.exercises[0].sets[0].weight.text = "102,5"
        draft.exercises[0].sets[0].kind = .drop
        draft.exercises[0].sets[0].rpe = 9
        draft.removeSet(draft.exercises[0].sets[1].id, from: draft.exercises[0].id)
        draft.addSet(to: draft.exercises[0].id)
        draft.removeExercise(draft.exercises[1].id)
        draft.add([try #require(store.library.definition(for: "Plank"))])
        draft.exercises[1].sets[0].minutes.text = "1"
        draft.exercises[1].sets[0].seconds.text = "30"
        try store.save(draft, to: workout)

        let saved = try #require(try store.stored(workout))
        #expect(saved.title == "Heavy Legs")
        #expect(saved.notes == "Good")
        #expect(saved.orderedExercises.map(\.exerciseID) == [HistoryTestStore.squat, "Plank"])
        let sets = saved.orderedExercises[0].orderedSets
        #expect(sets.map(\.weightKilograms) == [102.5, 100, 100])
        #expect(sets.map(\.reps) == [5, 3, 3])
        #expect(sets.map(\.sortIndex) == [0, 1, 2])
        #expect(sets[0].kind == .drop)
        #expect(sets[0].rpe == 9)
        #expect(saved.orderedExercises[1].orderedSets.map(\.durationSeconds) == [90])
        #expect(saved.completedSets.count == 4)
        #expect(try ModelContext(store.container).fetchCount(FetchDescriptor<WorkoutSet>()) == 4)
        #expect(try ModelContext(store.container).fetchCount(FetchDescriptor<WorkoutExercise>()) == 2)
    }

    @Test func weightsLeftAloneAreNotRewritten() throws {
        let odd = 61.23496995 // shown as 135 lb
        let workout = try squats([store.lift(odd, 5), store.lift(odd, 5)])
        var draft = store.draft(workout, unit: .pounds)
        #expect(draft.exercises[0].sets[0].weight.text == "135")
        draft.exercises[0].sets[0].reps.text = "6"
        draft.exercises[0].sets[1].weight.text = "225"
        try store.save(draft, to: workout)
        let sets = try #require(try store.stored(workout)).completedSets
        #expect(sets[0].weightKilograms == odd)
        #expect(sets[0].reps == 6)
        #expect(sets[1].weightKilograms == 225 * WeightUnit.kilogramsPerPound)
    }

    @Test(arguments: [("102,5", 102.5), ("102.5", 102.5), ("٥٫٥", 5.5), ("7", 7), (",5", 0.5), ("5.", 5)])
    func numbersParseInAnyLocale(text: String, expected: Double) {
        #expect(NumberDraft.parse(text) == expected)
    }

    @Test(arguments: ["1.2.3", "1,000.5", "abc", "-5", "1e5", "."])
    func nonsenseIsRejected(text: String) {
        #expect(NumberDraft.parse(text) == nil)
    }

    @Test func groupedThousandsAreRefusedInsteadOfGuessed() {
        let (us, german) = (Locale(identifier: "en_US"), Locale(identifier: "de_DE"))
        #expect(NumberDraft.parse("1,000", locale: us) == nil)
        #expect(NumberDraft.parse("1.000", locale: german) == nil)
        #expect(NumberDraft.parse("1,125", locale: german) == 1.125)
        #expect(NumberDraft.parse("102,5", locale: us) == 102.5)
    }

    @Test func clearingAShortTimeLeavesNoTime() throws {
        let workout = try store.log(exercises: [("Plank", [WorkoutSet(durationSeconds: 45)])])
        var draft = store.draft(workout)
        draft.exercises[0].sets[0].seconds.text = ""
        #expect(throws: WorkoutDraftError.emptySet(exercise: "Plank")) { try store.save(draft, to: workout) }
    }

    @Test func supersetEndsWhenThePartnerIsRemoved() throws {
        let workout = try store.log(exercises: [
            (HistoryTestStore.squat, [store.lift(100, 5)]), (HistoryTestStore.bench, [store.lift(60, 5)]),
        ])
        let superset = UUID()
        try store.session.edit(workout) { $0.orderedExercises.forEach { $0.supersetID = superset } }
        var draft = store.draft(workout)
        #expect(draft.isInSuperset(draft.exercises[0]))
        draft.removeExercise(draft.exercises[1].id)
        #expect(!draft.isInSuperset(draft.exercises[0]))
    }

    @Test func numbersAreShownWithTheLocalesDecimalMark() throws {
        var number = NumberDraft(stored: 1234.5, shown: 1234.5, locale: Locale(identifier: "de_DE"))
        #expect(number.text == "1234,5")
        #expect(try number.value() == 1234.5)
        number.text = "1235,5"
        #expect(try number.value() == 1235.5)
        number.text = " "
        #expect(try number.value() == nil)
    }

    @Test func badInputSavesNothing() throws {
        let workout = try squats([store.lift(100, 5)])
        var draft = store.draft(workout)
        draft.title = "Changed"
        draft.exercises[0].sets[0].reps.text = "5.5"
        #expect(throws: WorkoutDraftError.notWholeReps("5.5")) { try store.save(draft, to: workout) }
        draft.exercises[0].sets[0].reps.text = "5"
        draft.add([try #require(store.library.definition(for: "Plank"))])
        #expect(throws: WorkoutDraftError.emptySet(exercise: "Plank")) { try store.save(draft, to: workout) }
        draft.exercises = []
        #expect(throws: WorkoutDraftError.noExercises) { try store.save(draft, to: workout) }
        #expect(workout.title == "Legs")
        #expect(try store.stored(workout)?.completedSets.count == 1)
    }

    @Test func removingTheLastSetRemovesTheExercise() throws {
        let workout = try squats([store.lift(100, 5)])
        var draft = store.draft(workout)
        draft.removeSet(draft.exercises[0].sets[0].id, from: draft.exercises[0].id)
        #expect(draft.exercises.isEmpty)
    }

    @Test func endNeverComesBeforeStart() throws {
        let workout = try squats([store.lift(100, 5)])
        var draft = store.draft(workout)
        draft.endedAt = draft.startedAt.addingTimeInterval(-60)
        #expect(draft.endedAt == draft.startedAt)
    }

    @Test func movingTheDayMovesTheSetsToo() throws {
        let workout = try squats([store.lift(100, 5), store.lift(100, 5)])
        let before = workout.completedSets.map { $0.completedAt! }
        var draft = store.draft(workout)
        draft.startedAt -= 86_400
        #expect(draft.endedAt == workout.endedAt!.addingTimeInterval(-86_400))
        try store.save(draft, to: workout)
        #expect(workout.completedSets.map { $0.completedAt! } == before.map { $0.addingTimeInterval(-86_400) })
        #expect(workout.duration == 3600)
    }

    @Test func startingEarlierKeepsSetTimes() throws {
        let workout = try squats([store.lift(100, 5)])
        let (before, end) = (workout.completedSets[0].completedAt, workout.endedAt!)
        var draft = store.draft(workout)
        draft.startedAt -= 600
        draft.endedAt = end
        try store.save(draft, to: workout)
        #expect(workout.duration == 4200)
        #expect(workout.completedSets[0].completedAt == before)
    }

    @Test func fractionalSecondsSurviveOtherEdits() throws {
        let workout = try store.log(exercises: [("Plank", [WorkoutSet(durationSeconds: 90.4)])])
        var draft = store.draft(workout)
        #expect(draft.exercises[0].sets[0].minutes.text == "1")
        #expect(draft.exercises[0].sets[0].seconds.text == "30")
        draft.notes = "x"
        try store.save(draft, to: workout)
        #expect(workout.completedSets[0].durationSeconds == 90.4)
    }
}
