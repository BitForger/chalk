import ChalkCore
import Foundation
import Testing
@testable import Chalk

/// What the screens show of a training partner's workout.
@MainActor @Suite struct PartnerWorkoutTests {
    private let partner = Partner.ID(zoneName: "zone", ownerName: "ana")
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func workout(
        _ title: String = "Push", minutes: Double = 60, exercises: [SharedWorkout.Exercise]
    ) -> SharedWorkout {
        SharedWorkout(
            id: UUID(), title: title, startedAt: start, endedAt: start.addingTimeInterval(minutes * 60),
            exercises: exercises)
    }

    private func exercise(
        _ id: String, name: String = "Sent Name", muscles: [Muscle] = [], tracking: TrackingStyle = .weightAndReps,
        superset: UUID? = nil, _ sets: [SharedWorkout.Set]
    ) -> SharedWorkout.Exercise {
        SharedWorkout.Exercise(
            exerciseID: id, name: name, trackingRaw: tracking.rawValue, primaryMusclesRaw: muscles.map(\.rawValue),
            supersetID: superset, sets: sets)
    }

    private func set(_ kilograms: Double, _ reps: Int, _ kind: SetKind = .working) -> SharedWorkout.Set {
        SharedWorkout.Set(kindRaw: kind.rawValue, weightKilograms: kilograms, reps: reps)
    }

    @Test func theListSumsUpAWorkout() throws {
        let shown = PartnerWorkout(
            workout(exercises: [
                exercise(HistoryTestStore.bench, [set(40, 8, .warmUp), set(70, 6), set(72.5, 5)]),
                exercise(HistoryTestStore.squat, [set(20, 10, .warmUp)]),
            ]), partner: partner)
        #expect(shown.title == "Push")
        #expect(shown.duration == 3600)
        #expect(shown.setCount == 4)
        // Built-in exercises have the reader's name for them.
        #expect(shown.exercises.map(\.name) == [HistoryTestStore.bench, HistoryTestStore.squat].map {
            ExerciseCatalog.bundled[$0]?.name
        })
        #expect(shown.exercises.map { $0.line(weightUnit: .kilograms, distanceUnit: .kilometers) }
            == ["70–72.5 × 6 5", "20 × 10"])
        #expect(shown.exercises[1].line(weightUnit: .pounds, distanceUnit: .miles).hasPrefix("44"))
        #expect(shown.coverExerciseIDs == [HistoryTestStore.bench, HistoryTestStore.squat])
    }

    @Test func theDetailHasEverythingThatIsShared() throws {
        let superset = UUID()
        let detail = WorkoutDetail(workout(exercises: [
            exercise(HistoryTestStore.bench, [set(40, 8, .warmUp), set(70, 6), set(60, 10, .drop)]),
            exercise(HistoryTestStore.squat, superset: superset, [set(100, 5)]),
            exercise("Plank", superset: superset, [.init(kindRaw: "working", durationSeconds: 60)]),
        ]))
        #expect(detail.groups.map(\.exercises.count) == [1, 2])
        let lines = try #require(detail.groups.first?.exercises.first?.sets)
        #expect(lines.map(\.number) == [nil, 1, 2])
        #expect(lines.map(\.kind) == [.warmUp, .working, .drop])
        #expect(lines.allSatisfy { $0.isCompleted && $0.rpe == nil })
        #expect(detail.completedSetCount == 5)
        #expect(detail.volumeKilograms == 70 * 6 + 60 * 10 + 100 * 5)
        #expect(detail.muscles.plannedSets == 4)
        #expect(detail.muscles.loads.contains { $0.muscle == .chest && $0.planned == 2 })
        #expect(detail.notes.isEmpty && detail.routineID == nil)
    }

    /// The user can have an exercise with the same ID and another name, for example from the same backup.
    @Test func partnersOwnExercisesAreShownAsSent() throws {
        let row = exercise("custom.row", name: "Towel Row", muscles: [.forearms], [set(30, 12)])
        let detail = WorkoutDetail(workout(exercises: [row, exercise("custom.gone", [set(10, 5)])]))
        let shown = detail.groups.flatMap(\.exercises)
        #expect(shown.map(\.name) == ["Towel Row", "Sent Name"])
        #expect(shown.map(\.picture) == [.muscle(.forearms), .muscle(nil)])
        #expect(detail.muscles.loads.map(\.muscle) == [.forearms])
        #expect(detail.muscles.skippedExercises == 1)
        // These would be looked up among the user's own exercises.
        #expect(detail.exerciseIDs.isEmpty)
        #expect(PartnerWorkout(workout(exercises: [row]), partner: partner).coverExerciseIDs.isEmpty)
    }

    @Test func untitledWorkoutsAreNamedByTheirMuscles() {
        let untitled = workout(" ", exercises: [exercise("custom.row", muscles: [.forearms], [set(30, 12)])])
        #expect(WorkoutDetail(untitled).title == Muscle.forearms.name)
        #expect(PartnerWorkout(untitled, partner: partner).title == Muscle.forearms.name)
    }

    @Test func impossibleNumbersDoNotCrash() throws {
        let broken = workout(minutes: -5, exercises: [
            exercise("Plank", tracking: .duration, [
                .init(kindRaw: "working", durationSeconds: .infinity), .init(kindRaw: "future", durationSeconds: 1e300),
            ]),
            exercise(HistoryTestStore.squat, [set(.nan, 5)]),
        ])
        let detail = WorkoutDetail(broken)
        #expect(detail.duration == 0)
        #expect(detail.volumeKilograms == 0)
        #expect(detail.groups[0].exercises[0].sets.map(\.values) == [.empty, .empty])
        #expect(PartnerWorkout(broken, partner: partner).duration == 0)
    }

    @Test func workoutsAreGroupedByWeek() async {
        var followed = FollowedPartner(Partner(id: partner, name: "Ana"), accountID: "me")
        var earlier = workout("Earlier", exercises: [exercise(HistoryTestStore.squat, [set(100, 5)])])
        earlier.startedAt.addTimeInterval(-14 * 86_400)
        followed.merge(
            PartnerChanges(isComplete: true, workouts: [earlier, workout(exercises: [])], deleted: [], unreadable: []),
            from: followed.partner, at: start, appVersion: "1")
        let weeks = await PartnerWorkout.weeks(of: followed)
        #expect(weeks.map { $0.workouts.map(\.title) } == [["Push"], ["Earlier"]])
        #expect(weeks[0].workouts[0].id.partner == partner)
    }

    @Test func openingPartnersLeavesSettings() {
        let router = AppRouter()
        router.isSettingsOpen = true
        router.partnerWorkout = .init(partner: partner, workout: UUID())
        router.open(.partner(partner))
        #expect(router.tab == .history && router.partners == .partner(partner))
        #expect(router.partnerWorkout == nil && !router.isSettingsOpen)
        router.closePartners()
        #expect(router.partners == nil)
    }
}
