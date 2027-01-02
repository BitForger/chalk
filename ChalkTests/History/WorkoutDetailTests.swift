import ChalkCore
import Foundation
import SwiftData
import Testing
@testable import Chalk

@MainActor @Suite struct WorkoutDetailTests {
    let store: HistoryTestStore

    init() throws { store = try HistoryTestStore() }

    @Test func recordsCompareWithEarlierSetsOnly() async throws {
        let id = HistoryTestStore.squat
        let first = try store.log(exercises: [(id, [store.lift(100, 5)])])
        let middle = try store.log(day: 1, exercises: [
            (id, [store.lift(200, 1, .warmUp), store.lift(105, 5), store.lift(105, 5), store.lift(110, 1)]),
        ])
        try store.log(day: 2, exercises: [(id, [store.lift(150, 5)])])

        #expect(try await WorkoutRecords.find(in: first, container: store.container).isEmpty)
        let records = try await WorkoutRecords.find(in: middle, container: store.container)
        let sets = middle.completedSets
        #expect(records[sets[0].id] == nil)
        #expect(records[sets[1].id] == [.heaviestWeight, .estimatedOneRepMax, .setVolume])
        #expect(records[sets[2].id] == nil)
        #expect(records[sets[3].id] == [.heaviestWeight])
    }

    @Test func groupsNeighbouringSupersetExercises() throws {
        let superset = UUID()
        let workout = try store.log(exercises: [
            (HistoryTestStore.squat, [store.lift(100, 5)]),
            (HistoryTestStore.bench, [store.lift(60, 5)]),
            ("Pullups", [WorkoutSet(reps: 8)]),
        ])
        try store.session.edit(workout) { workout in
            workout.orderedExercises.suffix(2).forEach { $0.supersetID = superset }
        }
        let detail = WorkoutDetail(workout, library: store.library)
        #expect(detail.groups.map(\.exercises.count) == [1, 2])
        #expect(detail.groups.map(\.isSuperset) == [false, true])
        #expect(detail.completedSetCount == 3)
    }

    @Test func carriesTheMusclesTrained() throws {
        let workout = try store.log(exercises: [
            (HistoryTestStore.bench, [store.lift(20, 10, .warmUp), store.lift(60, 5), store.lift(60, 5)]),
            ("gone", [store.lift(10, 5)]),
        ])
        let muscles = WorkoutDetail(workout, library: store.library).muscles
        #expect(muscles.plannedSets == 3)
        #expect(muscles.loads.first { $0.muscle == .chest }?.planned == 2)
        #expect(muscles.skippedExercises == 1)

        try store.session.edit(workout) { workout in
            workout.orderedExercises[0].orderedSets[2].completedAt = nil
        }
        #expect(WorkoutDetail(workout, library: store.library).muscles.plannedSets == 2)

        let warmUpOnly = try store.log(day: 1, exercises: [
            (HistoryTestStore.squat, [store.lift(20, 10, .warmUp)]),
        ])
        #expect(WorkoutDetail(warmUpOnly, library: store.library).muscles.plannedSets == 0)
    }

    @Test func textFollowsTrackingStyle() {
        func text(_ values: SetValues, _ style: TrackingStyle) -> String {
            values.text(style: style, weightUnit: .kilograms, distanceUnit: .kilometers)
        }
        #expect(text(SetValues(weightKilograms: 100, reps: 5), .weightAndReps) == "100 kg × 5")
        #expect(text(SetValues(reps: 8), .bodyweightReps) == "8 reps")
        #expect(text(SetValues(reps: 1), .bodyweightReps) == "1 rep")
        #expect(text(SetValues(weightKilograms: 0, reps: 8), .bodyweightReps) == "8 reps")
        #expect(text(SetValues(weightKilograms: 10, reps: 8), .bodyweightReps) == "+10 kg × 8")
        #expect(text(SetValues(durationSeconds: 90), .duration) == "1:30")
        #expect(text(SetValues(durationSeconds: 1500, distanceMeters: 5000), .distanceAndDuration) == "5 km · 25:00")
        #expect(text(.empty, .weightAndReps) == "No values")
    }

    @Test func deletedTimedExerciseIsStillShownAsTime() {
        let sets = [SetValues(durationSeconds: 60)]
        #expect(SetValues.style(for: sets, preferred: .weightAndReps) == .duration)
        #expect(SetValues.style(for: [], preferred: .duration) == .duration)
    }

    @Test func sharedTextIsReadable() throws {
        let workout = try store.log("Leg Day", exercises: [
            (HistoryTestStore.squat, [store.lift(20, 10, .warmUp), store.lift(100, 5)]),
        ])
        try store.session.edit(workout) { workout in
            workout.notes = "Felt strong"
            workout.completedSets[1].rpe = 8.5
        }
        let text = WorkoutDetail(workout, library: store.library)
            .shareText(weightUnit: .kilograms, distanceUnit: .kilometers)
        #expect(text.hasPrefix("Leg Day\n"))
        #expect(text.contains("\n\nFelt strong\n\n"))
        #expect(text.hasSuffix("Barbell Squat\nWarm-up: 20 kg × 10\n1. 100 kg × 5 (RPE \(8.5.formatted()))"))
    }

    /// Fitbod exports only when a workout started.
    @Test func anUnknownLengthIsNotSharedAsZeroMinutes() throws {
        let workout = try store.log("Leg Day", exercises: [(HistoryTestStore.squat, [store.lift(100, 5)])])
        func summary() -> String {
            WorkoutDetail(workout, library: store.library).shareText(weightUnit: .kilograms, distanceUnit: .kilometers)
        }
        #expect(summary().contains("Duration: "))
        try store.session.edit(workout) { $0.endedAt = $0.startedAt }
        #expect(!summary().contains("Duration: "))
        #expect(summary().contains("Sets: 1"))
    }

    @Test func deletedWorkoutsAreRecognised() throws {
        let workout = try store.log("Leg Day", exercises: [(HistoryTestStore.squat, [store.lift(100, 5)])])
        #expect(!workout.wasDeleted)
        store.container.mainContext.delete(workout)
        #expect(workout.wasDeleted)
        try store.container.mainContext.save()
        #expect(workout.wasDeleted)
    }

    /// The change has happened when only saving failed, so the screen must carry on once the alert closes.
    @Test func onlyASaveErrorIsFollowedByTheAction() {
        struct Refused: Error {}
        var ran = 0
        var state = ErrorThenAction()
        state.attempt({}, then: { ran += 1 })
        #expect(ran == 1)
        #expect(state.error == nil)
        state.attempt({ throw Refused() }, then: { ran += 1 })
        #expect(state.error is Refused)
        #expect(state.takeAction() == nil)
        state.attempt({ throw SaveError(underlying: Refused()) }, then: { ran += 1 })
        #expect(ran == 1)
        state.takeAction()?()
        #expect(ran == 2)
        #expect(state.takeAction() == nil)
    }
}
