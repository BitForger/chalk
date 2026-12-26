import Foundation
import Testing
@testable import ChalkCore

private let kits: [Set<Equipment>] = [
    [.barbell, .dumbbell, .machine, .cable, .kettlebell, .ezBar, .bands],
    [.barbell, .dumbbell, .machine, .cable],
    [.dumbbell],
    [.machine, .cable],
    [.barbell],
    [.bands],
    [.kettlebell],
    [],
]
private let builder = PlanBuilder()
private let refresher = PlanRefresher()
private let known = Dictionary(uniqueKeysWithValues: PlanExercise.bundled.map { ($0.id, $0) })

private func lookup(_ id: String) -> ExerciseDefinition? { ExerciseCatalog.bundled[id] }

private func drafts(_ proposal: PlanProposal) -> [RoutineDraft] {
    proposal.days.map { day in
        var draft = RoutineDraft()
        draft.name = day.name
        for planned in day.exercises {
            draft.add(lookup(planned.exerciseID)!)
            var exercise = draft.exercises.last!
            exercise.sets = (0..<planned.sets).map { _ in
                var set = RoutineDraft.ExerciseSet()
                set.weightKilograms = 20
                set.repsLower = planned.repsLower
                set.repsUpper = planned.repsUpper
                return set
            }
            exercise.usesRepRange = true
            exercise.notes = "Seat 4"
            draft.update(exercise)
        }
        return draft
    }
}

private func day(_ ids: [String]) -> RoutineDraft {
    var draft = RoutineDraft()
    draft.name = "Day"
    for id in ids { draft.add(lookup(id) ?? ExerciseDefinition(id: id, name: id, isCustom: true)) }
    return draft
}

private func sets(_ days: [RoutineDraft]) -> [PlanMuscle: Double] {
    PlanBuilder.weeklySets(in: PlanProposal(name: "", request: PlanRequest(), days: days.map { day in
        PlanProposal.Day(name: day.name, exercises: day.exercises.map {
            PlanProposal.Exercise(exerciseID: $0.exerciseID, sets: $0.sets.count, repsLower: 0, repsUpper: 0)
        })
    }))
}

/// Everything except the identifiers of new exercises.
private func content(_ days: [RoutineDraft]) -> [[String]] {
    days.map { day in day.exercises.map { "\($0.exerciseID) \($0.sets.map { "\($0.repsLower ?? 0)-\($0.repsUpper ?? 0)" })" } }
}

/// What is wrong with a refresh, if anything.
private func problems(
    _ before: [RoutineDraft], _ result: PlanRefresher.Result, request: PlanRequest, avoiding: Set<String>
) -> [String] {
    var found: [String] = []
    let swapped = Dictionary(result.swaps.map { ($0.oldID, $0.newID) }, uniquingKeysWith: { first, _ in first })
    for (index, (old, new)) in zip(before, result.days).enumerated() {
        if old.name != new.name || old.exercises.count != new.exercises.count { found.append("shape") }
        if Set(new.exercises.map(\.exerciseID)).count != new.exercises.count { found.append("duplicate") }
        for (was, now) in zip(old.exercises, new.exercises) {
            let expected = swapped[was.exerciseID] ?? was.exerciseID
            if now.exerciseID != expected { found.append("inconsistent \(was.exerciseID) on \(index)") }
            if swapped[was.exerciseID] == nil {
                if was != now { found.append("changed \(was.exerciseID)") }
                continue
            }
            if known[was.exerciseID]!.isMainLift { found.append("main lift \(was.exerciseID)") }
            if before.contains(where: { $0.exercises.contains { $0.exerciseID == now.exerciseID } }) { found.append("not new") }
            if known[now.exerciseID]!.isMainLift { found.append("new main lift \(now.exerciseID)") }
            if avoiding.contains(now.exerciseID) { found.append("avoided") }
            if !known[now.exerciseID]!.isPossible(with: request.equipment) { found.append("equipment \(now.exerciseID)") }
            if now.sets.count != was.sets.count || now.supersetID != was.supersetID { found.append("sets") }
            if now.sets.contains(where: { $0.weightKilograms != nil }) || !now.notes.isEmpty { found.append("kept weight or note") }
            if known[now.exerciseID]!.isDemanding == known[was.exerciseID]!.isDemanding,
               !known[was.exerciseID]!.isMainLift, now.sets.map(\.repsUpper) != was.sets.map(\.repsUpper) { found.append("reps") }
        }
    }
    let (old, new) = (sets(before), sets(result.days))
    for muscle in PlanMuscle.allCases {
        let was = old[muscle, default: 0]
        let now = new[muscle, default: 0]
        if abs(now - was) > max(2, was / 5) || (was > 0 && now == 0) { found.append("\(muscle) \(was) to \(now)") }
    }
    return found
}

struct PlanRefresherTests {
    @Test(arguments: kits)
    func refreshingAnyBuiltPlanKeepsItSound(kit: Set<Equipment>) {
        var failures: [String] = []
        var shares: [Double] = []
        var index = 0
        for goal in PlanGoal.allCases {
            for focus in PlanFocus.allCases {
                for days in 2...6 {
                    for experience in PlanExperience.allCases {
                        index += 1
                        guard isTried(index) else { continue }
                        var request = PlanRequest()
                        (request.goal, request.focus, request.daysPerWeek) = (goal, focus, days)
                        (request.experience, request.equipment) = (experience, kit)
                        let avoiding: Set<String> = days == 4 ? ["Hack_Squat", "Seated_Leg_Curl", "Dumbbell_Incline_Row"] : []
                        let plan = drafts(builder.proposal(for: request, avoiding: avoiding))
                        let result = refresher.refreshed(plan, request: request, avoiding: avoiding, definition: lookup)
                        failures += problems(plan, result, request: request, avoiding: avoiding)

                        let smaller = Set(plan.flatMap(\.exercises).map(\.exerciseID)).filter { !known[$0]!.isMainLift }
                        let swapped = Set(result.swaps.map(\.oldID)).count
                        if swapped > (smaller.count + 1) / 2 { failures.append("too many swaps") }
                        if !smaller.isEmpty { shares.append(Double(swapped) / Double(smaller.count)) }
                    }
                }
            }
        }
        #expect(failures.isEmpty, "\(Set(failures).sorted().prefix(20))")
        // Little equipment leaves little to swap to.
        let average = shares.reduce(0, +) / Double(shares.count)
        #expect(average > (kit.count > 1 ? 0.3 : 0.03), "average share swapped \(average)")
    }

    @Test func sameInputSameSwaps() {
        let request = PlanRequest()
        let plan = drafts(builder.proposal(for: request, avoiding: []))
        let first = refresher.refreshed(plan, request: request, avoiding: [], definition: lookup)
        let second = refresher.refreshed(plan, request: request, avoiding: [], definition: lookup)
        #expect(first.swaps == second.swaps && content(first.days) == content(second.days))
        #expect(!first.swaps.isEmpty)
    }

    @Test func refreshingAgainMovesOn() {
        var request = PlanRequest()
        request.equipment = kits[0]
        var plan = [day(["Dumbbell_Bicep_Curl"])]
        var used = ["Dumbbell_Bicep_Curl"]
        for _ in 0..<3 {
            plan = refresher.refreshed(plan, request: request, avoiding: [], definition: lookup).days
            used.append(plan[0].exercises[0].exerciseID)
        }
        #expect(Set(used).count == 4)
    }

    @Test func prefersWhatWasDoneLongestAgo() {
        var request = PlanRequest()
        request.equipment = [.dumbbell, .cable, .machine]
        let recent = ["Standing_Biceps_Cable_Curl", "Hammer_Curls", "Machine_Preacher_Curls"]
        let plan = [day(["Dumbbell_Bicep_Curl"])]
        let result = refresher.refreshed(plan, request: request, avoiding: [], recent: recent, definition: lookup)
        #expect(result.swaps.map(\.newID) == ["Machine_Preacher_Curls"])
    }

    @Test func stalledMainLiftIsSwappedForASimilarOne() {
        var request = PlanRequest()
        request.experience = .experienced
        let bench = "Barbell_Bench_Press_-_Medium_Grip"
        let plan = [day([bench, "Side_Lateral_Raise"]), day([bench])]
        let result = refresher.refreshed(plan, request: request, avoiding: [], stalled: [bench], definition: lookup)
        let new = "Barbell_Incline_Bench_Press_-_Medium_Grip"
        #expect(result.swaps == [
            .init(oldID: bench, newID: new, day: 0), .init(oldID: bench, newID: new, day: 1),
        ])
    }

    @Test func leavesCustomUnknownAndAvoidedAlone() {
        let plan = [day(["custom-1", "Some_Catalog_Thing", "Dumbbell_Bicep_Curl"])]
        let avoiding = Set(PlanExercise.bundled.map(\.id))
        let result = refresher.refreshed(plan, request: PlanRequest(), avoiding: avoiding, definition: lookup)
        #expect(result.swaps.isEmpty && result.days == plan)
    }

    @Test func supersetSurvivesASwap() {
        var draft = day(["Dumbbell_Bicep_Curl", "Triceps_Pushdown_-_Rope_Attachment"])
        draft.supersetWithNext(draft.exercises[0].id)
        let result = refresher.refreshed([draft], request: PlanRequest(), avoiding: [], definition: lookup)
        #expect(result.swaps.count == 1)
        #expect(result.days[0].exercises.map(\.supersetID) == draft.exercises.map(\.supersetID))
    }

    @Test func importedPlanStaysWithItsEquipment() {
        let plan = [day(["Dumbbell_Bench_Press", "One-Arm_Dumbbell_Row", "Dumbbell_Bicep_Curl", "Standing_Dumbbell_Calf_Raise"])]
        let result = refresher.refreshed(plan, request: nil, avoiding: [], definition: lookup)
        #expect(!result.swaps.isEmpty)
        #expect(result.swaps.allSatisfy { known[$0.newID]!.isPossible(with: [.dumbbell]) })
    }
}
