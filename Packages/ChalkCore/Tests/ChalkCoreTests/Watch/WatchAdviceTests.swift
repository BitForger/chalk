import Foundation
import SwiftData
import Testing
@testable import ChalkCore

private let kilograms = DisplayUnits(weight: .kilograms, usesMiles: false)
private let time = Date(timeIntervalSinceReferenceDate: 800_000_000)

private typealias Set_ = WorkoutSnapshot.Set

private func values(_ weight: Double? = nil, _ reps: Int? = nil) -> WatchSetValues {
    WatchSetValues(weightKilograms: weight, reps: reps)
}

private func exercise(
    advice: WorkoutSnapshot.Advice?, tracking: TrackingStyle = .weightAndReps, _ sets: [WorkoutSnapshot.Set]
) -> WorkoutSnapshot.Exercise {
    .init(id: UUID(), name: "Squat", tracking: tracking, advice: advice, sets: sets)
}

private func workout(_ exercise: WorkoutSnapshot.Exercise, isLighter: Bool? = false) -> WorkoutSnapshot {
    WorkoutSnapshot(
        id: UUID(), title: "Day", startedAt: time, units: kilograms, isLighter: isLighter, exercises: [exercise])
}

private func advisedSets(_ count: Int, weight: Double? = 80, previous: WatchSetValues? = values(70, 9)) -> [WorkoutSnapshot.Set] {
    (0..<count).map { _ in
        Set_(id: UUID(), previous: previous, advised: values(weight, 6), targetRepsLower: 6, targetRepsUpper: 10)
    }
}

private func complete(_ set: WorkoutSnapshot.Set, weight: Double? = nil, _ isCompleted: Bool = true) -> WatchCommand.Action {
    var to = set.suggested
    if let weight { to.weightKilograms = weight }
    return .completeSet(set.id, SetChange(from: set.values, to: to), isCompleted: isCompleted)
}

@Suite struct WatchAdviceTests {
    @Test func adviceComesBeforeLastTimeAndAfterAnExactTarget() {
        func suggested(_ set: WorkoutSnapshot.Set, lighter: Bool = false) -> WatchSetValues {
            exercise(advice: .init(weightKilograms: 80, isLighter: lighter), [set]).sets[0].suggested
        }
        var set = advisedSets(1)[0]
        #expect(suggested(set) == values(80, 6))
        set.values = values(90)
        #expect(suggested(set) == values(90, 6), "what was typed wins")
        set = advisedSets(1)[0]
        (set.targetRepsLower, set.targetRepsUpper) = (8, 8)
        #expect(suggested(set).reps == 8)
        #expect(suggested(set, lighter: true).reps == 6)
        set.advised = nil
        #expect(suggested(set, lighter: true) == values(70, 8), "a warm-up has no advice")
    }

    @Test func withoutALastTimeTheSetAboveIsCarriedDown() {
        let sets = [
            Set_(id: UUID(), kind: .warmUp, values: values(20, 10)),
            Set_(id: UUID(), values: values(50, 8)),
            Set_(id: UUID(), targetRepsLower: 5, targetRepsUpper: 8),
            Set_(id: UUID(), previous: values(40), targetRepsLower: 5, targetRepsUpper: 8),
        ]
        let shown = exercise(advice: nil, sets).sets.map(\.suggested)
        #expect(shown[2] == values(50, 8))
        #expect(shown[3] == values(40, nil), "a last time is taken as it was, like on the phone")
        #expect(exercise(advice: nil, [sets[0], sets[2]]).sets[1].suggested == values(nil, 5))
    }

    @Test func aChangedWeightCarriesDownAtOnceAndUntickingTakesItBack() {
        let snapshot = workout(exercise(advice: .init(weightKilograms: 80), advisedSets(3)))
        let first = snapshot.exercises[0].sets[0]
        var outbox = WatchOutbox()
        outbox.add(complete(first, weight: 85), workoutID: snapshot.id)
        var shown = snapshot.applying(outbox.pending).exercises[0].sets
        #expect(shown[1].suggested == values(85, 6))
        #expect(shown[2].suggested == values(85, 6))

        outbox.add(complete(shown[0], false), workoutID: snapshot.id)
        shown = snapshot.applying(outbox.pending).exercises[0].sets
        #expect(shown[1].suggested == values(80, 6))
    }

    @Test func onALighterDayOnlyALowerWeightCarriesDown() {
        func next(after weight: Double, advice: Double? = 70) -> Double? {
            var sets = advisedSets(2, weight: advice)
            (sets[0].values, sets[0].isCompleted) = (values(weight, 8), true)
            return exercise(advice: .init(weightKilograms: advice, isLighter: true), sets).sets[1].suggested.weightKilograms
        }
        #expect(next(after: 80) == 70, "logged before going lighter")
        #expect(next(after: 60) == 60)
        #expect(next(after: 40, advice: nil) == 40)
    }

    @Test func aStartingWeightChosenOnTheWatchCarriesDown() {
        let snapshot = workout(exercise(advice: .init(), advisedSets(2, weight: nil, previous: nil)))
        var outbox = WatchOutbox()
        outbox.add(complete(snapshot.exercises[0].sets[0], weight: 40), workoutID: snapshot.id)
        #expect(snapshot.applying(outbox.pending).exercises[0].sets[1].suggested == values(40, 6))
    }

    @Test func bodyweightTimedAndDistanceSetsStillSuggest() {
        let bodyweight = exercise(advice: .init(), tracking: .bodyweightReps, [
            Set_(id: UUID(), advised: values(nil, 9), targetRepsLower: 8, targetRepsUpper: 12)
        ])
        #expect(bodyweight.sets[0].suggested == values(nil, 9))
        let plank = exercise(advice: nil, tracking: .duration, [
            Set_(id: UUID(), previous: .init(durationSeconds: 60))
        ])
        #expect(plank.sets[0].suggested == .init(durationSeconds: 60))
        let run = exercise(advice: nil, tracking: .distanceAndDuration, [
            Set_(id: UUID(), values: .init(durationSeconds: 600, distanceMeters: 2_000)), Set_(id: UUID()),
        ])
        #expect(run.sets[1].suggested == .init(durationSeconds: 600, distanceMeters: 2_000))
    }

    @Test func goingLighterShowsAtOnceOnlyWhereItIsOffered() {
        let offered = workout(exercise(advice: nil, advisedSets(3)))
        var outbox = WatchOutbox()
        outbox.add(.setLighter(true), workoutID: offered.id)
        let shown = offered.applying(outbox.pending)
        #expect(shown.isLighter == true)
        #expect(shown.exercises == offered.exercises, "the phone decides what changes")

        let notOffered = workout(exercise(advice: nil, advisedSets(1)), isLighter: nil)
        outbox.add(.setLighter(true), workoutID: notOffered.id)
        #expect(notOffered.applying(outbox.pending).isLighter == nil)
    }
}

/// A phone and a watch can have different versions for a while.
@Suite struct WatchCompatibilityTests {
    /// Encoded by the version before the advice.
    static let oldState = #"{"version":1,"message":{"state":{"_0":{"applied":[],"failures":[],"endings":[],"revision":5,"corrections":[],"workout":{"savesToHealth":false,"startedAt":800000000,"exercises":[{"restSeconds":90,"sets":[{"values":{},"previous":{"weightKilograms":60,"reps":5},"targetRepsUpper":8,"id":"00000000-0000-0000-0000-000000000001","isCompleted":false,"kind":"working","targetRepsLower":5}],"id":"00000000-0000-0000-0000-000000000001","name":"Squat","tracking":"weightAndReps"}],"title":"Day A","units":{"usesMiles":false,"weight":"kilograms"},"recorder":"phone","id":"00000000-0000-0000-0000-000000000001","startsRest":true}}}}}"#
    static let oldCommands = #"{"version":1,"message":{"commands":{"_0":[{"createdAt":800000000,"workoutID":"00000000-0000-0000-0000-000000000001","action":{"skipRest":{}},"id":{"source":"00000000-0000-0000-0000-000000000001","sequence":1}}]}}}"#

    @Test func aNewWatchReadsAnOldPhone() throws {
        guard case .state(let state) = WatchMessage(data: Data(Self.oldState.utf8)) else {
            Issue.record("not read")
            return
        }
        let snapshot = try #require(state.workout)
        #expect(snapshot.isLighter == nil, "so the command is never sent")
        #expect(snapshot.exercises[0].advice == nil)
        #expect(snapshot.exercises[0].sets[0].advised == nil)
        #expect(snapshot.exercises[0].sets[0].suggested == values(60, 5))
    }

    @Test func aNewPhoneReadsAnOldWatch() {
        guard case .commands(let commands) = WatchMessage(data: Data(Self.oldCommands.utf8)) else {
            Issue.record("not read")
            return
        }
        #expect(commands.map(\.action) == [.skipRest])
    }

    /// The fields an older watch knows. It ignores the others.
    @Test func anOldWatchReadsANewPhone() throws {
        struct OldSet: Decodable { var id: UUID; var values: WatchSetValues; var isCompleted: Bool }
        struct OldExercise: Decodable { var name: String; var restSeconds: Double; var sets: [OldSet] }
        struct OldWorkout: Decodable { var title: String; var exercises: [OldExercise] }
        struct OldState: Decodable { var revision: Int; var workout: OldWorkout? }
        struct Wrapped: Decodable { var _0: OldState }
        struct Message: Decodable { var state: Wrapped }
        struct Envelope: Decodable { var version: Int; var message: Message }

        let snapshot = workout(exercise(advice: .init(weightKilograms: 80, message: "Why"), advisedSets(2)))
        let data = try WatchMessage.state(WatchState(revision: 9, workout: snapshot)).encoded()
        let old = try JSONDecoder().decode(Envelope.self, from: data)
        #expect(old.version == 1)
        #expect(old.message.state._0.workout?.exercises.first?.sets.count == 2)

        guard case .state(let state) = WatchMessage(data: data) else {
            Issue.record("not read")
            return
        }
        #expect(state.workout == snapshot, "what is not sent is worked out again")
    }
}

/// What the watch is sent gives the same numbers as what the phone reads.
@MainActor @Suite struct WatchAdviceBuildingTests {
    @Test func theSnapshotCarriesTheReadersAdvice() throws {
        let fixture = try AdjustFixture()
        let routine = try fixture.routine(exercises: ["Barbell_Squat"])
        let earlier = try fixture.store.start(routine, at: time.addingTimeInterval(-86_400))
        try fixture.tick(earlier.orderedExercises[0], 4, weight: 100, reps: 10)
        try fixture.store.finish(at: time.addingTimeInterval(-86_400))
        let current = try fixture.store.start(routine, at: time)
        let item = current.orderedExercises[0]
        try fixture.tick(item, 1, weight: 95, reps: 6)
        let reading = try #require(try ProgressionReader(context: fixture.context, steps: WeightSteps(unit: .kilograms))
            .reading(for: item, definition: ExerciseCatalog.bundled["Barbell_Squat"]!, now: time))
        let snapshot = WorkoutSnapshot(
            current, units: kilograms, savesToHealth: false, startsRest: false, rest: nil,
            definition: { _ in ExerciseCatalog.bundled["Barbell_Squat"]! }, previous: { _ in [] },
            restSeconds: { _ in 0 }, isLighter: false, advice: { _ in reading })

        let sent = snapshot.exercises[0]
        #expect(sent.advice?.weightKilograms == reading.suggestion.weightKilograms)
        #expect(sent.advice?.message == reading.suggestion.message(unit: .kilograms))
        for (set, shown) in zip(item.orderedSets, sent.sets) where !set.isCompleted {
            let advice = reading.values(for: set, in: item)
            #expect(shown.suggested.weightKilograms == advice.weightKilograms && advice.weightKilograms == 95)
            #expect(shown.suggested.reps == advice.reps)
        }
    }
}
