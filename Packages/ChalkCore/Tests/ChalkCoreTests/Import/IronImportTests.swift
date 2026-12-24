import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@Suite struct IronImportTests {
    let store: TestStore

    init() throws { store = try TestStore() }

    private static let squat = "2339F5BD-2E8C-4446-B1A5-6156B1192229"
    private static let plank = "82008701-4189-4693-9B68-00E32C78AB92"
    private static let sled = "11111111-2222-3333-4444-555555555555"

    private static let file = """
        {"version":3,"date":"2024-02-01T10:00:00Z",
         "customExercises":[{"uuid":"\(sled)","id":10000,"title":"Sled Row","primary":["latissimus dorsi","soleus"],
            "secondary":["biceps brachii"],"equipment":["cable"],"steps":["Pull"],"tips":[],"references":[],"pdf":[],"alias":[]},
           {"uuid":"11111111-2222-3333-4444-666666666666","id":10001,"title":"Never Used","primary":[],"secondary":[],"equipment":[]}],
         "workoutPlans":[{"uuid":"AAAAAAAA-0000-0000-0000-000000000001","title":"Two Day","routines":[
           {"uuid":"AAAAAAAA-0000-0000-0000-000000000002","title":"Day A","comment":"Warm up","exercises":[
             {"uuid":"AAAAAAAA-0000-0000-0000-000000000003","exerciseUuid":"\(squat)","exerciseName":"Squat: Barbell",
              "sets":[{"uuid":"AAAAAAAA-0000-0000-0000-000000000004","minRepetitions":5,"maxRepetitions":8,"tag":"dropSet"}]}]},
           {"uuid":"AAAAAAAA-0000-0000-0000-000000000005"}]}],
         "workouts":[
           {"uuid":"BBBBBBBB-0000-0000-0000-000000000001","title":"Legs","comment":"Good","start":"2024-01-01T10:00:00Z","end":"2024-01-01T11:00:00Z",
            "routineUuid":"AAAAAAAA-0000-0000-0000-000000000002","exercises":[
             {"exerciseUuid":"\(squat)","exerciseName":"Squat: Barbell","comment":"Low bar","sets":[
               {"repetitions":5,"weight":102.5,"rpe":8.5,"minTargetRepetitions":4,"maxTargetRepetitions":6},
               {"repetitions":3,"weight":110,"tag":"failure","comment":"Pins"},{"repetitions":8,"weight":80,"tag":"dropSet"}]},
             {"exerciseUuid":"\(plank)","exerciseName":"Plank","sets":[{"repetitions":60,"weight":0}]},
             {"exerciseUuid":"\(sled)","exerciseName":"Sled Row","sets":[{"repetitions":10,"weight":40}]},
             {"exerciseUuid":"99999999-0000-0000-0000-000000000000","exerciseName":"Deleted Lift","sets":[{"repetitions":1,"weight":1}]}]},
           {"uuid":"BBBBBBBB-0000-0000-0000-000000000002","start":"2024-01-02T10:00:00Z","end":"2024-01-02T11:00:00Z","exercises":[]}]}
        """

    @Test func readsEverything() async throws {
        let result = try await store.transfer.add(try history(Self.file))
        #expect(result == RestoreResult(addedWorkouts: 2, addedRoutines: 2, addedExercises: 4))

        let context = ModelContext(store.container)
        let workout = try #require(try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)])).first)
        #expect(workout.title == "Legs" && workout.notes == "Good")
        #expect(workout.duration == 3600)
        #expect(workout.importID == "iron:BBBBBBBB-0000-0000-0000-000000000001")
        #expect(workout.healthKitID == nil)
        #expect(workout.orderedExercises.map(\.exerciseName) == ["Barbell Squat", "Plank", "Sled Row", "Deleted Lift"])
        let squat = workout.orderedExercises[0]
        #expect(squat.exerciseID == "Barbell_Squat")
        #expect(squat.notes == "Low bar\nSet 2: Pins")
        #expect(squat.orderedSets.map(\.weightKilograms) == [102.5, 110, 80])
        #expect(squat.orderedSets.map(\.reps) == [5, 3, 8])
        #expect(squat.orderedSets.map(\.kind) == [.working, .failure, .drop])
        #expect(squat.orderedSets[0].rpe == 8.5)
        #expect(squat.orderedSets[0].targetRepsLower == 4 && squat.orderedSets[0].targetRepsUpper == 6)
        #expect(squat.orderedSets.allSatisfy { $0.isCompleted })
        // Iron counts planks in reps, so its plank stays separate from the timed one, without a weight.
        #expect(workout.orderedExercises[1].exerciseID == "custom.\(Self.plank)")
        #expect(workout.orderedExercises[1].orderedSets[0].weightKilograms == nil)
        #expect(workout.orderedExercises[1].orderedSets[0].reps == 60)

        let custom = try context.fetch(FetchDescriptor<CustomExercise>())
        #expect(Set(custom.map(\.name)) == ["Plank", "Sled Row", "Deleted Lift", "Never Used"])
        let sled = ExerciseDefinition(try #require(custom.first { $0.name == "Sled Row" }))
        #expect(sled.primaryMuscles == [.lats, .calves] && sled.secondaryMuscles == [.biceps])
        #expect(sled.equipment == .cable && sled.instructions == ["Pull"])

        let routines = try context.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.sortIndex)]))
        #expect(routines.map(\.name) == ["Two Day: Day A", "Two Day: Routine 2"])
        #expect(routines[0].id == workout.routineID)
        let target = try #require(routines[0].orderedExercises.first?.orderedSets.first)
        #expect(target.targetRepsLower == 5 && target.targetRepsUpper == 8 && target.kind == .drop)
    }

    @Test func importingTwiceAddsNothing() async throws {
        let file = try history(Self.file)
        _ = try await store.transfer.add(file)
        let before = try await store.transfer.backup()
        let plan = try await store.transfer.plan(file)
        #expect(plan.isEmpty)
        #expect(plan.knownWorkouts == 2 && plan.knownRoutines == 2)
        #expect(try await store.transfer.add(file) == RestoreResult(knownWorkouts: 2))
        #expect(try await store.transfer.backup(at: before.createdAt) == before)
    }

    @Test func aCorrectedMatchIsNotOfferedAgain() async throws {
        let file = try history(Self.file)
        let row = try #require(ExerciseCatalog.bundled["Sled_Row"])
        #expect(try await store.transfer.add(file, choices: [Self.sled: .existing(row)]).addedExercises == 3)
        #expect(try await store.transfer.plan(file).isEmpty)
    }

    @Test func versionOneAndTwoOfTheSameHistoryDoNotDouble() async throws {
        let first = #"{"version":1,"date":"2020-01-01T00:00:00Z","customExercises":[],"workouts":[{"start":"2019-01-01T10:00:00Z","end":"2019-01-01T11:00:00Z"},{"start":"2019-01-01T10:00:00Z","end":"2019-01-01T11:00:00Z"},{"start":"2019-01-01T10:00:00Z","end":"2019-01-01T11:00:00Z","title":"Other"}]}"#
        let old = try history(first)
        #expect(old.workouts.count == 2)
        #expect(old.skipped[.repeated]?.count == 1)
        #expect(Set(old.workouts.map(\.importID)).count == 2)
        _ = try await store.transfer.add(old)
        let second = #"{"version":2,"date":"2020-01-01T00:00:00Z","customExercises":[],"workouts":[{"uuid":"BBBBBBBB-0000-0000-0000-000000000009","start":"2019-01-01T10:00:00Z","end":"2019-01-01T11:00:00Z"}]}"#
        #expect(try await store.transfer.plan(try history(second)).isEmpty)
    }

    @Test func refusesNewerAndDamagedFiles() {
        let newer = Self.file.replacingOccurrences(of: "\"version\":3", with: "\"version\":4")
        #expect(throws: TransferError.newerVersion(app: "Iron")) { try history(newer) }
        #expect(throws: TransferError.damaged) { try history(String(Self.file.dropLast(30))) }
        #expect(throws: TransferError.damaged) { try history(Self.file.replacingOccurrences(of: "2024-01-01T10", with: "soon")) }
    }

    @Test func mapPointsAtRealExercisesThatCountReps() throws {
        #expect(IronExercises.catalogIDs.count == 140)
        #expect(Set(IronExercises.catalogIDs.values).count == 140)
        for (uuid, id) in IronExercises.catalogIDs {
            #expect(UUID(uuidString: uuid)?.uuidString == uuid)
            let exercise = try #require(ExerciseCatalog.bundled[id], "\(id)")
            #expect(exercise.tracking.canShow(.weightAndReps), "\(id)")
        }
    }
}
