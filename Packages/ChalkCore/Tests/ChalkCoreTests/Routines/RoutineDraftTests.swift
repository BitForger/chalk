import Foundation
import Testing
@testable import ChalkCore

@Suite struct RoutineDraftTests {
    private func draft(_ count: Int) -> RoutineDraft {
        var draft = RoutineDraft()
        for index in 0..<count { draft.add(ExerciseDefinition(id: "\(index)", name: "\(index)")) }
        return draft
    }

    @Test func needsNameAndExercise() {
        var draft = RoutineDraft()
        draft.name = "Legs"
        #expect(!draft.canSave)
        draft.add(ExerciseDefinition(id: "a", name: "A"))
        #expect(draft.canSave)
        draft.name = "  "
        #expect(!draft.canSave)
    }

    @Test func newSetCopiesTheLastOne() {
        var exercise = draft(1).exercises[0]
        exercise.sets[0].weightKilograms = 50
        exercise.sets[0].kind = .drop
        exercise.addSet()
        #expect(exercise.sets.map(\.weightKilograms) == [50, 50])
        #expect(exercise.sets[1].kind == .working)
        #expect(exercise.sets[0].id != exercise.sets[1].id)
    }

    @Test func aRepRangeIsTheExercisesAndLeavesTheSetsAlone() {
        var exercise = draft(1).exercises[0]
        (exercise.sets[0].startReps, exercise.sets[0].startWeightKilograms) = (8, 86)
        exercise.addSet()
        var warmUp = RoutineDraft.ExerciseSet()
        (warmUp.kind, warmUp.repsLower, warmUp.repsUpper, warmUp.startReps) = (.warmUp, 5, 5, 5)
        exercise.sets.insert(warmUp, at: 0)
        exercise.repRange = .init(lower: 6, upper: 10)
        #expect(exercise.repRange == .init(lower: 6, upper: 10))
        #expect(exercise.sets.map(\.repsLower) == [5, 6, 6] && exercise.sets.map(\.repsUpper) == [5, 10, 10])
        #expect(exercise.sets.map(\.startReps) == [5, 8, 8] && exercise.sets.map(\.startWeightKilograms) == [nil, 86, 86])
        // And the other way round.
        exercise.start(exercise.sets[1].id, withReps: 9)
        #expect(exercise.sets.map(\.startReps) == [5, 9, 8] && exercise.repRange == .init(lower: 6, upper: 10))
    }

    @Test func repsWithoutARangeAreTheTarget() {
        var exercise = draft(1).exercises[0]
        exercise.addSet()
        exercise.start(exercise.sets[0].id, withReps: 12)
        exercise.start(exercise.sets[1].id, withReps: 10)
        #expect(exercise.sets.map(\.repsLower) == [12, 10] && exercise.sets.map(\.repsUpper) == [12, 10])
        #expect(exercise.repRange == .init())
    }

    @Test func supersetsJoinAndNumberFromTheTop() {
        var draft = draft(5)
        let ids = draft.exercises.map(\.id)
        draft.supersetWithNext(ids[0])
        draft.supersetWithNext(ids[3])
        #expect(draft.exercises.map(draft.supersetNumber) == [1, 1, nil, 2, 2])
        draft.supersetWithNext(ids[1])
        draft.supersetWithNext(ids[2])
        #expect(draft.exercises.map(draft.supersetNumber) == [1, 1, 1, 1, 1])
        draft.supersetWithNext(ids[4])
        #expect(Set(draft.exercises.map(\.supersetID)).count == 1)
    }

    @Test func splittingASupersetMakesSeparateGroups() {
        var draft = draft(5)
        let ids = draft.exercises.map(\.id)
        for id in ids.dropLast() { draft.supersetWithNext(id) }
        draft.removeFromSuperset(ids[2])
        #expect(draft.exercises.map(draft.supersetNumber) == [1, 1, nil, 2, 2])
        draft.remove(ids[0])
        #expect(draft.exercises.map(draft.supersetNumber) == [nil, nil, 1, 1])
    }

    @Test func movingBetweenPartnersEndsTheSuperset() {
        var draft = draft(3)
        let ids = draft.exercises.map(\.id)
        draft.supersetWithNext(ids[0])
        draft.reorder([ids[0], ids[2], ids[1]])
        #expect(draft.exercises.allSatisfy { $0.supersetID == nil })
        draft.reorder([ids[0]])
        #expect(draft.exercises.count == 3)
    }
}

@Suite struct RoutineInputTests {
    @Test(arguments: [
        ("102.5", "en_US", 102.5), ("102,5", "de_DE", 102.5), ("102.5", "de_DE", 102.5), ("102,5", "en_US", 102.5),
        ("1.234,5", "de_DE", 1234.5), ("80", "de_DE", 80), (",5", "de_DE", 0.5), ("7.", "en_US", 7), ("٨٠٫٥", "ar_EG", 80.5),
    ])
    func readsDecimals(text: String, locale: String, expected: Double) {
        #expect(RoutineInput.decimal(text, locale: Locale(identifier: locale)) == expected)
    }

    @Test(arguments: ["", ",", "kg"])
    func nothingTypedIsNil(text: String) {
        #expect(RoutineInput.decimal(text) == nil)
        #expect(RoutineInput.count(text) == nil)
    }

    @Test(arguments: ["en_US", "de_DE", "fr_FR", "ar_EG", "de_CH"])
    func textReadsBack(locale: String) {
        let locale = Locale(identifier: locale)
        #expect(RoutineInput.decimal(RoutineInput.text(1234.25, locale: locale), locale: locale) == 1234.25)
    }

    @Test(arguments: [("5", "0:05"), ("0:130", "1:30"), ("90", "0:90"), ("10203", "1:02:03"), ("0:0", ""), ("1:3", "0:13")])
    func clockFillsFromTheRight(typed: String, expected: String) {
        #expect(RoutineInput.clock(typed: typed) == expected)
    }

    @Test func clockReadsAsSeconds() {
        #expect(RoutineInput.seconds(clock: "0:90") == 90)
        #expect(RoutineInput.seconds(clock: "1:02:03") == 3723)
        #expect(RoutineInput.seconds(clock: "") == nil)
    }
}
