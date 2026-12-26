import Testing
@testable import ChalkCore

private let kits: [Set<Equipment>] = [
    [.barbell, .dumbbell, .machine, .cable, .kettlebell, .ezBar, .bands],  // everything
    [.dumbbell],
    [.machine, .cable],
    [.barbell],
    [.bands],
    [],  // bodyweight only
    [.kettlebell],
]
private let builder = PlanBuilder()
private let known = Dictionary(uniqueKeysWithValues: PlanExercise.bundled.map { ($0.id, $0) })

private func request(
    goal: PlanGoal = .buildMuscle, focus: PlanFocus = .balanced, days: Int = 3, minutes: Int = 45,
    experience: PlanExperience = .beginner, equipment: Set<Equipment> = kits[0]
) -> PlanRequest {
    var request = PlanRequest()
    request.goal = goal
    request.focus = focus
    request.daysPerWeek = days
    request.minutesPerWorkout = minutes
    request.experience = experience
    request.equipment = equipment
    return request
}

/// Whether to try this one of many combinations of answers. All of them on a Mac, where that takes seconds.
/// Only every seventh on the simulator, which is what Xcode Cloud pays for by the minute. Seven shares no factor
/// with the number of answers to any question, so each of them still comes up.
func isTried(_ index: Int) -> Bool {
    #if os(macOS)
    true
    #else
    index.isMultiple(of: 7)
    #endif
}

/// Everything about a plan except the identifiers, which are new each time.
private func content(of proposal: PlanProposal) -> [String] {
    [proposal.name, "\(proposal.reducedMuscles)"] + proposal.days.map { day in
        day.name + ": " + day.exercises
            .map { "\($0.exerciseID) \($0.sets)x\($0.repsLower)-\($0.repsUpper)" }
            .joined(separator: ", ")
    }
}

private func patterns(_ exercises: [PlanProposal.Exercise]) -> [PlanExercise.Pattern] {
    exercises.compactMap { known[$0.exerciseID]?.pattern }
}

struct PlanExerciseTests {
    @Test func everyExerciseIsInTheCatalogAndCountsReps() throws {
        for exercise in PlanExercise.bundled {
            let entry = try #require(ExerciseCatalog.bundled[exercise.id], "\(exercise.id) is not in the catalog")
            #expect(entry.tracking == .weightAndReps || entry.tracking == .bodyweightReps, "\(exercise.id) is timed")
            #expect(!exercise.direct.isEmpty && !exercise.equipment.isEmpty)
            #expect(exercise.direct.isDisjoint(with: exercise.secondary), "\(exercise.id) counts a muscle twice")
        }
        #expect((80...100).contains(PlanExercise.bundled.count))
        #expect(known.count == PlanExercise.bundled.count)
    }

    @Test(arguments: [
        ("Barbell_Squat", "Barbell Squat"), ("Leg_Press", "Leg Press"), ("Goblet_Squat", "Goblet Squat"),
        ("Romanian_Deadlift", "Romanian Deadlift"), ("Barbell_Hip_Thrust", "Barbell Hip Thrust"),
        ("Butt_Lift_Bridge", "Butt Lift (Bridge)"), ("Pushups", "Pushups"), ("Inverted_Row", "Inverted Row"),
        ("Wide-Grip_Lat_Pulldown", "Wide-Grip Lat Pulldown"), ("Side_Lateral_Raise", "Side Lateral Raise"),
        ("Face_Pull", "Face Pull"), ("Thigh_Abductor", "Thigh Abductor"), ("Dead_Bug", "Dead Bug"),
        ("Platform_Hamstring_Slides", "Platform Hamstring Slides"),
    ])
    func namesAreWhatTheyAreTakenFor(id: String, name: String) {
        #expect(ExerciseCatalog.bundled[id]?.name == name)
    }

    /// Someone who avoids a leg press should not be sent to a front squat first.
    @Test func stableExercisesGetStableAlternativesFirst() throws {
        let original = try #require(known["Leg_Press"])
        #expect(original.isStable)
        let same = builder.alternatives(for: original.id, equipment: kits[0], avoiding: [])
            .compactMap { known[$0] }
            .filter { $0.pattern == original.pattern && $0.direct == original.direct }
        #expect(same.first?.isStable == true)
        let firstUnstable = same.firstIndex { !$0.isStable } ?? same.endIndex
        #expect(same[firstUnstable...].allSatisfy { !$0.isStable })
    }

    @Test func alternativesComeSameMovementFirst() {
        let all = builder.alternatives(for: "Barbell_Bench_Press_-_Medium_Grip", equipment: kits[0], avoiding: [])
        #expect(all.first == "Dumbbell_Bench_Press")
        #expect(!all.contains("Barbell_Bench_Press_-_Medium_Grip"))
        let flys = all.firstIndex { known[$0]?.pattern != .horizontalPush } ?? all.endIndex
        #expect(all[flys...].allSatisfy { known[$0]?.pattern != .horizontalPush })

        let limited = builder.alternatives(
            for: "Barbell_Bench_Press_-_Medium_Grip", equipment: [.dumbbell], avoiding: ["Dumbbell_Bench_Press"]
        )
        #expect(limited.first == "Incline_Dumbbell_Press")
        #expect(limited.allSatisfy { known[$0]?.isPossible(with: [.dumbbell]) == true })
        #expect(builder.alternatives(for: "Not_An_Exercise", equipment: kits[0], avoiding: []).isEmpty)
    }
}

struct PlanBuilderTests {
    /// Every answer to every question, for one set of equipment and number of days per case.
    @Test(arguments: kits, 2...6)
    func everyPlanHoldsUp(equipment: Set<Equipment>, days: Int) {
        // Starts somewhere else for each number of days.
        var index = days
        for goal in PlanGoal.allCases {
            for focus in PlanFocus.allCases {
                for minutes in [30, 45, 60] {
                    for experience in PlanExperience.allCases {
                        index += 1
                        guard isTried(index) else { continue }
                        check(request(
                            goal: goal, focus: focus, days: days, minutes: minutes,
                            experience: experience, equipment: equipment
                        ))
                    }
                }
            }
        }
    }

    private func check(_ request: PlanRequest) {
        let plan = builder.proposal(for: request, avoiding: [])
        let label: Comment = """
            \(request.goal) \(request.focus) \(request.daysPerWeek)d \(request.minutesPerWorkout)m \
            \(request.experience) \(request.equipment.map(\.rawValue).sorted())
            """
        let cap = request.minutesPerWorkout / 3
        #expect(plan.days.count == request.daysPerWeek, label)
        #expect(Set(plan.days.map(\.name)).count == plan.days.count, label)

        for day in plan.days {
            #expect(!day.exercises.isEmpty, label)
            #expect(day.exercises.reduce(0) { $0 + $1.sets } <= cap, label)
            #expect(Set(day.exercises.map(\.exerciseID)).count == day.exercises.count, label)
            for planned in day.exercises {
                guard let exercise = known[planned.exerciseID] else {
                    Issue.record(label)
                    continue
                }
                #expect(exercise.isPossible(with: request.equipment), label)
                #expect((2...4).contains(planned.sets), label)
                #expect(expectedReps(exercise, request).contains(planned.repsLower...planned.repsUpper), label)
            }
            let ranks = day.exercises.compactMap { known[$0.exerciseID] }.map(rank)
            #expect(ranks == ranks.sorted(), label)
        }

        // The whole body, whatever the focus.
        let week = patterns(plan.days.flatMap(\.exercises))
        #expect(week.contains(.squat) || week.contains(.singleLeg), label)
        #expect(week.contains(.singleLeg), label)
        #expect(week.contains(.horizontalPush), label)
        #expect(week.contains(.horizontalPull) || week.contains(.verticalPull), label)
        #expect(week.contains(.hinge) || week.contains(.hipThrust) || week.contains(.kneeFlexion), label)
        #expect(week.contains(.core), label)

        // A muscle left untrained is always owned up to.
        let sets = PlanBuilder.weeklySets(in: plan)
        for muscle in PlanMuscle.allCases where muscle != .frontShoulders && sets[muscle, default: 0] == 0 {
            #expect(plan.reducedMuscles.contains(muscle), label)
        }
        // With time to spare, big muscles are trained on two days or more.
        if request.minutesPerWorkout == 60 {
            for muscle: PlanMuscle in [.quads, .hamstrings, .glutes, .chest, .upperBack, .lats]
            where !plan.reducedMuscles.contains(muscle) {
                let daysTrained = plan.days.count { day in
                    day.exercises.contains {
                        known[$0.exerciseID].map { $0.direct.union($0.secondary).contains(muscle) } == true
                    }
                }
                #expect(daysTrained >= 2, "\(muscle) \(label.rawValue)")
            }
        }
    }

    private func expectedReps(_ exercise: PlanExercise, _ request: PlanRequest) -> [ClosedRange<Int>] {
        if exercise.isDemanding { return [5...10] }
        if request.equipment.isSubset(of: [.bands]) { return [12...20] }
        return switch request.goal {
        case .buildMuscle: [8...12, 10...15]
        case .getStronger where exercise.isMainLift:
            [request.experience == .beginner ? 5...8 : 3...6, 8...12]
        case .getStronger, .generalFitness: [8...12]
        }
    }

    /// Where an exercise belongs in a workout.
    private func rank(_ exercise: PlanExercise) -> Int {
        if exercise.isMainLift && exercise.equipment == [.barbell] { return 0 }
        if exercise.pattern == .core { return 4 }
        if exercise.pattern == .calfRaise { return 3 }
        switch exercise.pattern {
        case .squat, .hinge, .hipThrust, .singleLeg, .horizontalPush, .verticalPush, .horizontalPull, .verticalPull:
            return 1
        default:
            return 2
        }
    }

    @Test(arguments: PlanExperience.allCases, [2, 4, 6])
    func avoidedExercisesNeverAppear(experience: PlanExperience, days: Int) {
        let avoided: Set<String> = [
            "Barbell_Squat", "Leg_Press", "Dumbbell_Bench_Press", "Inverted_Row", "Dead_Bug", "Side_Lateral_Raise",
            "Romanian_Deadlift", "Wide-Grip_Lat_Pulldown",
        ]
        for equipment in kits {
            let plan = builder.proposal(
                for: request(days: days, experience: experience, equipment: equipment), avoiding: avoided
            )
            #expect(avoided.isDisjoint(with: plan.days.flatMap(\.exercises).map(\.exerciseID)))
            #expect(plan.days.filter { $0.exercises.isEmpty }.isEmpty)
        }
    }

    @Test(arguments: PlanFocus.allCases.filter { $0 != .balanced }, 2...6)
    func aFocusGetsMoreWork(focus: PlanFocus, days: Int) {
        for experience in PlanExperience.allCases {
            for minutes in [45, 60] {
                func focusSets(_ chosen: PlanFocus) -> Double {
                    let plan = builder.proposal(
                        for: request(focus: chosen, days: days, minutes: minutes, experience: experience),
                        avoiding: []
                    )
                    let sets = PlanBuilder.weeklySets(in: plan)
                    return focus.muscles.reduce(0) { $0 + sets[$1, default: 0] }
                }
                #expect(focusSets(focus) > focusSets(.balanced), "\(focus) \(days)d \(minutes)m \(experience)")
            }
        }
    }

    @Test func theSameAnswersGiveTheSamePlan() {
        for equipment in kits {
            let answers = request(focus: .hourglass, days: 5, experience: .experienced, equipment: equipment)
            #expect(content(of: builder.proposal(for: answers, avoiding: []))
                == content(of: PlanBuilder().proposal(for: answers, avoiding: [])))
        }
    }

    @Test func answersOutOfRangeAreBroughtIn() {
        let small = builder.proposal(for: request(days: 0, minutes: 5), avoiding: [])
        #expect(small.days.count == 2 && small.request.daysPerWeek == 2 && small.request.minutesPerWorkout == 30)
        let large = builder.proposal(for: request(days: 9, minutes: 240), avoiding: [])
        #expect(large.days.count == 6 && large.request.minutesPerWorkout == 60)
    }

    @Test func daysAndPlansAreNamedForWhatTheyAre() {
        func names(_ days: Int, _ focus: PlanFocus = .balanced) -> [String] {
            builder.proposal(for: request(focus: focus, days: days), avoiding: []).days.map(\.name)
        }
        #expect(names(3) == ["Full Body A", "Full Body B", "Full Body C"])
        #expect(names(4) == ["Upper A", "Lower A", "Upper B", "Lower B"])
        #expect(names(5, .glutesAndLegs).last == "Glutes & Legs")
        #expect(names(5).last == "Full Body")
        #expect(names(6) == ["Push A", "Pull A", "Legs A", "Push B", "Pull B", "Legs B"])
        #expect(builder.proposal(for: request(focus: .hourglass), avoiding: []).name == "Build Muscle: Hourglass")
        #expect(builder.proposal(for: request(goal: .getStronger), avoiding: []).name == "Get Stronger")
    }

    @Test func aBeginnerStartsOnSteadyExercises() {
        let plan = builder.proposal(for: request(), avoiding: [])
        let chosen = plan.days.flatMap(\.exercises).compactMap { known[$0.exerciseID] }
        #expect(chosen.filter { !$0.isStable }.isEmpty)
        #expect(patterns(plan.days[0].exercises).starts(with: [.squat, .horizontalPush, .horizontalPull]))
    }

    @Test func aStrongerPlanLiftsHeavyWithABarbell() throws {
        let plan = builder.proposal(
            for: request(goal: .getStronger, days: 5, minutes: 60, experience: .experienced), avoiding: []
        )
        let first = try #require(plan.days[0].exercises.first)
        #expect(first.exerciseID == "Barbell_Bench_Press_-_Medium_Grip")
        #expect(first.repsLower == 3 && first.repsUpper == 6)
        for day in plan.days {
            let heavy = day.exercises.compactMap { known[$0.exerciseID] }.filter { $0.isMainLift }
            #expect(!(heavy.contains { $0.pattern == .squat } && heavy.contains { $0.pattern == .hinge }))
        }
    }

    @Test func bodyweightAloneSaysWhatItCannotTrain() {
        let plan = builder.proposal(for: request(days: 2, minutes: 30, equipment: []), avoiding: [])
        #expect(plan.reducedMuscles.contains(.calves))
        #expect(plan.reducedMuscles.contains(.sideShoulders))
    }

    @Test func setsCountHalfForHelpingMuscles() {
        let day = PlanProposal.Day(name: "A", exercises: [
            .init(exerciseID: "Barbell_Bench_Press_-_Medium_Grip", sets: 4, repsLower: 8, repsUpper: 12),
            .init(exerciseID: "Unknown", sets: 4, repsLower: 8, repsUpper: 12),
        ])
        let sets = PlanBuilder.weeklySets(in: PlanProposal(name: "", request: PlanRequest(), days: [day]))
        #expect(sets == [.chest: 4, .frontShoulders: 2, .triceps: 2])
    }
}
