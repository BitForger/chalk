import Foundation
import Testing
@testable import ChalkCore

private typealias Advisor = ProgressionAdvisor

private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
private let day: TimeInterval = 86_400
private let kg = Advisor(unit: .kilograms, step: 2.5)
private let lb = Advisor(unit: .pounds, step: 5)
private let range = Advisor.Target(repsLower: 8, repsUpper: 12, usesWeight: true)
private let bodyweight = Advisor.Target(repsLower: 8, repsUpper: 12, usesWeight: false)

private func session(
    _ weight: Double?, _ reps: [Int], unit: WeightUnit = .kilograms, ago: Double = 3, planned: Int? = nil,
    steady: Bool? = nil, lighter: Bool = false, target: ClosedRange<Int>? = nil
) -> Advisor.Session {
    Advisor.Session(
        date: now - ago * day,
        sets: reps.map { .init(weightKilograms: weight.map { unit.kilograms(from: $0) }, reps: $0) },
        plannedSets: planned, isSteady: steady, isLighter: lighter, targetReps: target)
}

private func mixed(_ sets: [(Double, Int)]) -> Advisor.Session {
    Advisor.Session(date: now - day, sets: sets.map { .init(weightKilograms: $0.0, reps: $0.1) })
}

private func suggest(
    _ sessions: [Advisor.Session], _ target: Advisor.Target = range, _ advisor: Advisor = kg
) throws -> Advisor.Suggestion {
    try #require(advisor.suggestion(for: target, sessions: sessions, now: now))
}

private func expect(
    _ suggestion: Advisor.Suggestion, _ weight: Double?, _ reps: Int, unit: WeightUnit = .kilograms,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let actual = suggestion.weightKilograms.map { unit.value(fromKilograms: $0) }
    if let weight {
        #expect(abs((actual ?? -1) - weight) < 0.0001, "\(suggestion)", sourceLocation: sourceLocation)
    } else {
        #expect(actual == nil, "\(suggestion)", sourceLocation: sourceLocation)
    }
    #expect(suggestion.reps == reps, "\(suggestion)", sourceLocation: sourceLocation)
}

struct ProgressionRuleTests {
    @Test func noHistory() throws {
        let weighted = try suggest([])
        expect(weighted, nil, 8)
        #expect(weighted.reason == .findStartingWeight)
        #expect(try suggest([], bodyweight).reason == .findStartingReps)
    }

    @Test func topOfRangeGoesUp() throws {
        let result = try suggest([session(60, [12, 12, 13], planned: 3)])
        expect(result, 62.5, 8)
        #expect(result.reason == .increaseWeight(reached: 12, addedKilograms: 2.5))
    }

    @Test func unsteadyRepeats() throws {
        let result = try suggest([session(60, [12, 12, 12], steady: false)])
        expect(result, 60, 12)
        #expect(result.reason == .repeatUntilSteady)
        expect(try suggest([session(60, [12, 12], steady: true)]), 62.5, 8)
    }

    @Test func exactlyTenPercentIsNotABigJump() throws {
        expect(try suggest([session(25, [12, 12])]), 27.5, 8)
        expect(try suggest([session(50, [12, 12], unit: .pounds)], range, lb), 55, 8, unit: .pounds)
        expect(try suggest([session(45, [12, 12], unit: .pounds)], range, lb), 45, 13, unit: .pounds)
    }

    @Test func lightWeightsAddRepsFirst() throws {
        for (reps, aim) in [(12, 13), (13, 14), (14, 15)] {
            let result = try suggest([session(10, [reps, reps, reps], unit: .pounds, target: 8...12)], range, lb)
            expect(result, 10, aim, unit: .pounds)
            #expect(result.reason == .addRepsBeforeWeight(goal: 15))
        }
        expect(try suggest([session(10, [15, 15, 15], unit: .pounds)], range, lb), 15, 8, unit: .pounds)
    }

    @Test func highRangesStretchByAFifth() throws {
        let high = Advisor.Target(repsLower: 15, repsUpper: 25, usesWeight: true)
        #expect(try suggest([session(5, [25, 25])], high).reason == .addRepsBeforeWeight(goal: 30))
        expect(try suggest([session(5, [30, 30])], high), 7.5, 15)
    }

    @Test func withinRangeAddsARep() throws {
        let result = try suggest([session(60, [11, 10, 9])])
        expect(result, 60, 10)
        #expect(result.reason == .addRep)
        expect(try suggest([session(60, [12, 12, 11])]), 60, 12)
    }

    /// Uneven sets each go up by one and wait at the top, so 12, 10, 8 takes four workouts to add weight.
    @Test(arguments: [true, false])
    func eachSetMovesOnByItself(usesWeight: Bool) throws {
        let target = usesWeight ? range : bodyweight
        let weeks = [[12, 10, 8], [12, 11, 9], [12, 12, 10], [12, 12, 11], [12, 12, 12]]
        for (done, next) in zip(weeks, weeks.dropFirst()) {
            let result = try suggest([session(usesWeight ? 60 : nil, done, planned: 3)], target)
            #expect((0..<3).map(result.reps) == next)
            #expect(result.weightKilograms == (usesWeight ? 60 : nil))
            #expect(result.reason == .addRepBelowTop(top: 12))
        }
        if usesWeight {
            let up = try suggest([session(60, [12, 12, 12], planned: 3)])
            #expect((0..<3).map(up.reps) == [8, 8, 8] && up.weightKilograms == 62.5)
        }
    }

    @Test func fewerRepsWithoutAKnownAimAreNotCalledTough() throws {
        let fives = [session(100, [5, 5, 5], ago: 3), session(100, [5, 5, 5], ago: 6)]
        #expect(try suggest(fives).reason == .matchRepRange(lower: 8, upper: 12))
        let missed = [
            session(100, [5, 5, 5], ago: 3, target: 8...12), session(100, [5, 5, 5], ago: 6, target: 8...12)
        ]
        #expect(try suggest(missed).reason == .reduceWeight)
        #expect(try suggest(fives).weightKilograms == suggest(missed).weightKilograms)
    }

    @Test func setsWithoutAnEarlierOneAimForTheLowest() throws {
        let result = try suggest([session(60, [11, 9], planned: 3)])
        #expect((0..<3).map(result.reps) == [12, 10, 10])
        // The heavy single says nothing about 60 kg.
        let single = try suggest([mixed([(70, 3), (60, 10), (60, 9)])])
        #expect((0..<3).map(single.reps) == [10, 11, 10])
        // Also below the range, every set goes up by one.
        #expect((0..<3).map(try suggest([session(60, [10, 9, 5])]).reps) == [11, 10, 6])
        #expect((0..<2).map(try suggest([session(10, [14, 12], unit: .pounds)], range, lb).reps) == [15, 13])
    }

    @Test func oneMissRepeats() throws {
        let result = try suggest([session(60, [8, 7, 6])])
        expect(result, 60, 7)
        #expect(result.reason == .addRep && (0..<3).map(result.reps) == [9, 8, 7])
        #expect(try suggest([session(60, [7, 7, 7])]).reason == .aimForBottom(reps: 8))
        // Only one of two short is not most.
        expect(try suggest([session(60, [8, 7])]), 60, 8)
    }

    @Test(arguments: [(100.0, 95.0), (60, 55), (20, 17.5)])
    func twoMissesDrop(weight: Double, expected: Double) throws {
        let misses = [session(weight, [6, 6], ago: 2), session(weight, [7, 6], ago: 5)]
        expect(try suggest(misses), expected, 8)
    }

    @Test func missesWithNothingLighterRepeat() throws {
        expect(try suggest([session(2.5, [6, 6], ago: 2), session(2.5, [7, 6], ago: 5)]), 2.5, 7)
    }

    /// Someone who picks a range above what they do now is on the way, not failing.
    @Test func climbingToTheRangeIsNotAMiss() throws {
        let climbing = [
            session(60, [6, 6], ago: 2, target: 8...12), session(60, [5, 5], ago: 5, target: 8...12)
        ]
        let result = try suggest(climbing)
        expect(result, 60, 7)
        #expect(result.reason == .addRep)
    }

    @Test func missAtALowerWeightDoesNotDropAgain() throws {
        expect(try suggest([session(55, [7, 7], ago: 2), session(60, [6, 6], ago: 5)]), 55, 8)
        expect(try suggest([session(62.5, [7, 7], ago: 2), session(60, [6, 6], ago: 5)]), 57.5, 8)
    }

    @Test func offGridDropsAtLeastOneStep() throws {
        let advisor = Advisor(unit: .kilograms, step: 5)
        let misses = [session(47.5, [6, 6], ago: 2), session(47.5, [6, 6], ago: 5)]
        expect(try suggest(misses, range, advisor), 42.5, 8)
        expect(try suggest([session(47.5, [12, 12])], range, advisor), 47.5, 13)
        expect(try suggest([session(57.5, [12, 12])], range, advisor), 62.5, 8)
    }

    @Test func breaks() throws {
        expect(try suggest([session(100, [10, 10], ago: 21)]), 100, 11)
        let short = try suggest([session(100, [10, 10], ago: 21.01)])
        expect(short, 90, 8)
        #expect(short.reason == .welcomeBack(weeks: 3))
        expect(try suggest([session(100, [10, 10], ago: 56)]), 90, 8)
        expect(try suggest([session(100, [10, 10], ago: 56.01)]), 80, 8)
        expect(try suggest([session(47.5, [10], ago: 30)]), 42.5, 8)
        expect(try suggest([session(2.5, [10], ago: 90)]), 2.5, 8)
        expect(try suggest([session(nil, [10], ago: 30)], bodyweight), nil, 8)
    }

    @Test func missingSetsAreNotSuccessOrFailure() throws {
        let top = try suggest([session(60, [12, 12], planned: 3)])
        expect(top, 60, 12)
        #expect(top.reason == .finishAllSets)
        let misses = [session(60, [6], ago: 2, planned: 3), session(60, [6, 6, 6], ago: 5, planned: 3)]
        expect(try suggest(misses), 60, 7)
        expect(try suggest([session(60, [6, 6], ago: 2), session(60, [6], ago: 5, planned: 3)]), 60, 7)
    }

    @Test func mixedWeights() throws {
        // A heavy single and a lighter last set leave the working weight alone.
        expect(try suggest([mixed([(70, 3), (60, 12), (60, 12)])]), 62.5, 8)
        expect(try suggest([mixed([(60, 12), (60, 12), (50, 9)])]), 62.5, 8)
        // A ramp up is judged by the middle weight and everything above it.
        expect(try suggest([mixed([(40, 12), (50, 12), (60, 9)])]), 50, 10)
    }

    @Test func lighterDaysAreIgnored() throws {
        let light = session(40, [12, 12], ago: 1, lighter: true)
        expect(try suggest([light, session(60, [9, 9], ago: 4)]), 60, 10)
        let lightMiss = session(60, [3, 3], ago: 3, lighter: true)
        expect(try suggest([session(60, [7, 7], ago: 1), lightMiss, session(60, [9, 9], ago: 5)]), 60, 8)
        #expect(try suggest([light]).reason == .findStartingWeight)
        // It still counts as not having been away.
        expect(try suggest([light, session(60, [9, 9], ago: 40)]), 60, 10)
    }

    @Test func bodyweightGoesByReps() throws {
        expect(try suggest([session(nil, [4, 3])], bodyweight), nil, 4)
        expect(try suggest([session(nil, [10, 9])], bodyweight), nil, 10)
        let top = try suggest([session(nil, [12, 12])], bodyweight)
        expect(top, nil, 12)
        #expect(top.reason == .tryHarderVariation(reached: 12))
        #expect(try suggest([session(nil, [12], steady: false)], bodyweight).reason == .repeatUntilSteady)
        // Added weight is followed like any other weight.
        expect(try suggest([session(30, [12, 12])], bodyweight), 32.5, 8)
    }

    @Test func editedRangeUsesStrength() throws {
        let heavy = Advisor.Target(repsLower: 3, repsUpper: 6, usesWeight: true)
        let result = try suggest([session(100, [10, 10, 10], target: 8...12)], heavy)
        expect(result, 112.5, 3)
        #expect(result.reason == .matchRepRange(lower: 3, upper: 6))
        expect(try suggest([session(100, [3, 3, 3], target: 3...6)]), 82.5, 8)
        // Without the old range, reps far outside say the same.
        expect(try suggest([session(100, [3, 3])]), 82.5, 8)
        // Far above the range.
        expect(try suggest([session(100, [12, 12])], heavy), 120, 3)
    }

    @Test func unreasonableEstimatesKeepTheWeight() throws {
        let light = Advisor.Target(repsLower: 3, repsUpper: 6, usesWeight: true)
        // Above 12 reps the formula says nothing.
        expect(try suggest([session(100, [15, 15], target: 12...15)], light), 102.5, 3)
        // A miss under an old range is not held against the new one.
        let high = Advisor.Target(repsLower: 20, repsUpper: 25, usesWeight: true)
        let edited = [session(100, [5, 5], ago: 2, target: 3...6), session(100, [5, 5], ago: 5, target: 3...6)]
        expect(try suggest(edited, high), 100, 6)
    }

    @Test func poundsKeepExactValues() throws {
        let stored = WeightUnit.pounds.kilograms(from: 45)
        let repeated = try suggest([session(45, [9, 9], unit: .pounds)], range, lb)
        #expect(repeated.weightKilograms == stored)
        #expect(WeightUnit.pounds.value(fromKilograms: stored) == 45)
        // Stored with noise: kept as it is, and the next weight is clean.
        let noisy = 20.41166
        let kept = try suggest([Advisor.Session(date: now, sets: [.init(weightKilograms: noisy, reps: 9)])], range, lb)
        #expect(kept.weightKilograms == noisy)
        let up = try suggest([Advisor.Session(date: now, sets: [.init(weightKilograms: 61.23, reps: 12)])], range, lb)
        #expect(up.weightKilograms == WeightUnit.pounds.kilograms(from: 140))
    }

    @Test func steadyQuestion() {
        func ask(_ sets: [(Double?, Int)], planned: Int? = 3, target: Advisor.Target = range) -> Bool {
            kg.shouldAskIfSteady(target: target, sets: sets.map { .init(weightKilograms: $0.0, reps: $0.1) }, plannedSets: planned)
        }
        #expect(ask([(60, 12), (60, 13), (60, 12)]))
        #expect(!ask([(60, 12), (60, 12)]))
        #expect(ask([(60, 12), (60, 12)], planned: nil))
        #expect(!ask([(60, 12), (60, 11), (60, 12)]))
        #expect(!ask([(60, 12), (55, 12), (60, 12)]))
        #expect(!ask([(nil, 12), (nil, 12), (nil, 12)]))
        #expect(ask([(nil, 12), (nil, 12), (nil, 12)], target: bodyweight))
        #expect(!ask([], planned: nil))
    }

    @Test func garbage() throws {
        for target in [(0, 5), (8, 7), (-3, -1), (1, Int.max)] {
            let bad = Advisor.Target(repsLower: target.0, repsUpper: target.1, usesWeight: true)
            #expect(kg.suggestion(for: bad, sessions: [], now: now) == nil)
            #expect(!kg.shouldAskIfSteady(target: bad, sets: [.init(weightKilograms: 1, reps: 99)]))
        }
        for weight in [Double.nan, .infinity, -.infinity, -20, 0, 1e300] {
            expect(try suggest([session(weight, [12, 12])]), nil, 8)
        }
        for reps in [0, -5, Int.max, Int.min] {
            expect(try suggest([session(60, [reps])]), nil, 8)
        }
        for step in [Double.nan, 0, -5, .infinity] {
            let advisor = Advisor(unit: .kilograms, step: step)
            expect(try suggest([session(60, [12])], range, advisor), 62.5, 8)
        }
        // Never past what can be stored.
        expect(try suggest([session(2000, [12])]), 2000, 12)
        _ = try suggest([session(60, [10], ago: 1e12, planned: -1)])
        _ = try suggest([session(60, [10], ago: -500)])
    }

    @Test func messages() throws {
        let up = try suggest([session(100, [12, 12], unit: .pounds)], range, lb)
        #expect(up.message(unit: .pounds) == "You hit 12 reps on every set. Try 5 lb more.")
        #expect(try suggest([]).message(unit: .kilograms).hasPrefix("Pick a weight"))
    }
}

/// Weeks of training, feeding each suggestion back in as what happened.
struct ProgressionSequenceTests {
    /// Twice a week for 12 weeks. Reps come from the lifter's strength, losing one on the last set.
    private func train(
        start: Double, strength: Double, weeklyGain: Double, target: Advisor.Target = range, advisor: Advisor = kg
    ) throws -> [(suggestion: Advisor.Suggestion, weight: Double, reps: [Int])] {
        var history: [Advisor.Session] = []
        var log: [(Advisor.Suggestion, Double, [Int])] = []
        var weight = start
        for index in 0..<24 {
            let date = now + Double(index) * 3.5 * day
            let suggestion = try #require(advisor.suggestion(for: target, sessions: history, now: date))
            weight = suggestion.weightKilograms ?? weight
            let oneRepMax = strength * (1 + weeklyGain * Double(index) / 2)
            let most = Int(((oneRepMax / weight - 1) * 30).rounded(.down))
            let reps = [most, most, most - 1].map { max(1, min($0, suggestion.reps)) }
            history.insert(
                .init(date: date, sets: reps.map { .init(weightKilograms: weight, reps: $0) },
                      plannedSets: 3, targetReps: target.repsLower...target.repsUpper),
                at: 0)
            log.append((suggestion, weight, reps))
        }
        return log
    }

    @Test func improvingLifter() throws {
        let log = try train(start: 60, strength: 90, weeklyGain: 0.02)
        let weights = log.map(\.weight)
        #expect(zip(weights, weights.dropFirst()).allSatisfy { $1 >= $0 && $1 - $0 <= 2.5 })
        #expect(weights.last! >= 70)
        #expect(weights.last! <= 90)
        #expect(!log.contains { $0.suggestion.reason == .reduceWeight })
    }

    @Test func stallingLifter() throws {
        let log = try train(start: 70, strength: 90, weeklyGain: 0)
        #expect(log.map(\.weight).allSatisfy { (65...72.5).contains($0) })
        let reasons = log.map(\.suggestion.reason)
        #expect(zip(reasons, reasons.dropFirst()).allSatisfy { !($0 == .reduceWeight && $1 == .reduceWeight) })
    }

    @Test func tooHeavyIsBroughtDownAndSettles() throws {
        let log = try train(start: 100, strength: 90, weeklyGain: 0)
        let weights = log.map(\.weight)
        #expect(weights.last! <= 72.5)
        #expect(weights.min()! >= 60)
        // No miss is repeated more than twice at the same weight.
        for index in 2..<log.count where log[(index - 2)...index].allSatisfy({ $0.reps.allSatisfy { $0 < 8 } }) {
            #expect(Set(weights[(index - 2)...index]).count > 1)
        }
    }

    @Test func lightDumbbellsProgressWithoutRunningAway() throws {
        let log = try train(start: WeightUnit.pounds.kilograms(from: 10), strength: 7, weeklyGain: 0.03, advisor: lb)
        let pounds = log.map { WeightUnit.pounds.value(fromKilograms: $0.weight).rounded() }
        #expect(pounds.first == 10)
        #expect(pounds.allSatisfy { $0 == 10 || $0 == 15 })
        #expect(zip(pounds, pounds.dropFirst()).count { $0 != $1 } <= 3)
    }
}
