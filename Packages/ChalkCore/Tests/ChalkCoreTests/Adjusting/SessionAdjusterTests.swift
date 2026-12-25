import Foundation
import Testing
@testable import ChalkCore

private typealias Planned = SessionAdjuster.PlannedExercise

/// `touched` sets come first, as they would in a workout.
private func exercise(
    _ id: String, _ count: Int = 3, touched: Int = 0, warmUps: Int = 0, superset: UUID? = nil
) -> Planned {
    Planned(
        exerciseID: id, supersetID: superset,
        sets: (0..<warmUps).map { _ in .init(kind: .warmUp) }
            + (0..<count).map { .init(isTouched: $0 < touched) })
}

/// The working sets each exercise is left with.
private func left(
    _ exercises: [Planned], lighter: Bool = false, minutes: Int? = nil, focus: Set<PlanMuscle> = []
) -> [Int] {
    let cut = SessionAdjuster.cut(exercises, isLighter: lighter, minutes: minutes, focus: focus)
    for exercise in exercises {
        for set in exercise.sets where set.isTouched {
            #expect(!cut.setIDs.contains(set.id) && !cut.exerciseIDs.contains(exercise.id))
        }
    }
    return exercises.map { exercise in
        cut.exerciseIDs.contains(exercise.id)
            ? 0 : exercise.sets.count { $0.kind != .warmUp && !cut.setIDs.contains($0.id) }
    }
}

@Suite struct SessionAdjusterTests {
    let squat = "Barbell_Squat"
    let curl = "Barbell_Curl"

    @Test func nothingChosenTakesNothing() {
        #expect(left([exercise(squat, 5), exercise("custom.1", 4)]) == [5, 4])
    }

    @Test func lighterTakesOneSetFromThreeOrMore() {
        #expect(left([exercise(squat, 5), exercise(curl, 3), exercise("a", 2), exercise("b", 1)], lighter: true) == [4, 2, 2, 1])
        #expect(left([exercise(squat, 3, warmUps: 2)], lighter: true) == [2])
        // Everything done already.
        #expect(left([exercise(squat, 3, touched: 3)], lighter: true) == [3])
        #expect(left([exercise(squat, 3, touched: 1)], lighter: true) == [2])
    }

    @Test(arguments: [(15, [3, 2, 0, 0]), (20, [2, 2, 2, 0]), (30, [3, 3, 2, 2]), (45, [4, 4, 4, 3]), (60, [4, 4, 4, 4])])
    func timeKeepsMainLiftsFirst(minutes: Int, expected: [Int]) {
        let workout = [exercise(squat, 4, warmUps: 2), exercise("x", 4), exercise("y", 4), exercise("z", 4)]
        let result = left(workout, minutes: minutes)
        #expect(result.reduce(0, +) == min(16, minutes / 3))
        if minutes != 15 { #expect(result == expected) }
    }

    @Test func mainLiftsAndFocusWorkComeBeforeTheRestInTheirOrder() {
        // Two main lifts and nothing else fits in 15 minutes.
        let workout = [exercise(curl), exercise(squat), exercise("Barbell_Deadlift")]
        #expect(left(workout, minutes: 15) == [0, 3, 2])
        #expect(left(workout, minutes: 15, focus: [.biceps]) == [2, 2, 1])
    }

    @Test func somethingIsAlwaysLeft() {
        for minutes in [0, 1, 2, -5] {
            #expect(left([exercise("a"), exercise(squat)], minutes: minutes) == [0, 1], "\(minutes)")
        }
        let group = UUID()
        let giant = (0..<7).map { exercise("e\($0)", superset: group) }
        #expect(left(giant, minutes: 15) == [1, 1, 1, 1, 1, 1, 1])
        let empty = SessionAdjuster.cut([], isLighter: true, minutes: 15)
        #expect(empty == SessionAdjuster.Cut())
    }

    @Test func doneSetsCountTowardsTheLimit() {
        #expect(left([exercise("a", touched: 3), exercise("b"), exercise("c")], minutes: 15) == [3, 2, 0])
        // Past the limit already: only what is done stays.
        #expect(left([exercise("a", 6, touched: 6), exercise("b")], minutes: 15) == [6, 0])
    }

    @Test func warmUpsDoNotCountAndGoWithTheirExercise() {
        let workout = [exercise(squat, 5, warmUps: 4), exercise("b", 3, warmUps: 1)]
        let cut = SessionAdjuster.cut(workout, isLighter: false, minutes: 15)
        #expect(left(workout, minutes: 15) == [3, 2])
        #expect(workout[0].sets.prefix(4).allSatisfy { !cut.setIDs.contains($0.id) })
        #expect(cut.isShortened)
    }

    @Test func supersetPartnersStayOrGoTogether() {
        let group = UUID()
        let pair = [exercise(squat), exercise("a", superset: group), exercise("b", superset: group)]
        #expect(left(pair, minutes: 15) == [3, 0, 0])
        #expect(left(pair, minutes: 30) == [3, 3, 3])
        #expect(left(pair, minutes: 20) == [2, 2, 2])
        // A started partner keeps the other one.
        let started = [exercise("x", 6, touched: 6), exercise("a", touched: 1, superset: group), exercise("b", superset: group)]
        #expect(left(started, minutes: 15) == [6, 1, 1])
    }

    @Test func bothCombine() {
        let workout = [exercise(squat, 4), exercise("b", 4)]
        #expect(left(workout, lighter: true, minutes: 45) == [3, 3])
        #expect(left(workout, lighter: true, minutes: 15) == [3, 2])
        #expect(!SessionAdjuster.cut(workout, isLighter: true, minutes: 45).isShortened)
        #expect(SessionAdjuster.cut(workout, isLighter: true, minutes: 15).isShortened)
    }

    @Test func neverMoreThanFitsOrNothing() {
        for minutes in SessionAdjuster.minuteChoices {
            for sets in 1...6 {
                let workout = (0..<6).map { exercise("e\($0)", sets) }
                let total = left(workout, minutes: minutes).reduce(0, +)
                // A set may be left over that is not worth starting another exercise for.
                #expect(total <= minutes / 3 && total >= min(6 * sets, minutes / 3 - 1), "\(minutes) \(sets)")
            }
        }
    }
}
