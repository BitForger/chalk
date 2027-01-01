import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@Suite struct SyncKeyTests {
    @Test(arguments: [
        SyncKey.workout(fixedID(1)), .routine(fixedID(2)), .plan(fixedID(3)), .customExercise("custom.AB-1"),
        .preference("Barbell_Bench_Press_-_Medium_Grip"), .avoidedExercise("50%/Ünïcode 💪.x"), .preference(""),
    ])
    func theRecordNameLeadsBackToTheKey(key: SyncKey) throws {
        #expect(SyncKey(recordName: key.recordName) == key)
        #expect(key.recordName.allSatisfy { $0.isASCII && $0 != " " && $0 != "/" })
        #expect(try JSONDecoder().decode(SyncKey.self, from: JSONEncoder().encode(key)) == key)
    }

    @Test(arguments: [
        "", "workout", "future.x", "workout.not-a-uuid", "workout.00000000-0000-4000-8000-00000000000a",
        "preference.a b", "preference.%41",
    ])
    func refusesWhatItDoesNotWrite(name: String) {
        #expect(SyncKey(recordName: name) == nil)
    }
}

@MainActor @Suite struct SyncDocumentTests {
    let container: ModelContainer

    init() throws {
        container = try ChalkStore.inMemory()
    }

    private var context: ModelContext { container.mainContext }

    private func json(_ document: SyncDocument) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: document.data) as? [String: Any])
    }

    /// Fails when a stored field is added without also syncing it.
    @Test func documentsHoldEveryStoredField() async throws {
        try fillEveryKind(in: container)
        let documents = try await SyncDocument.all(in: container)
        func objects(_ value: Any?) -> [[String: Any]] {
            value as? [[String: Any]] ?? (value as? [String: Any]).map { [$0] } ?? []
        }
        func of(_ kind: SyncKey.Kind) throws -> [[String: Any]] {
            try documents.filter { $0.key.kind == kind }.map(json)
        }
        func fields(_ objects: [[String: Any]]) -> Set<String> { Set(objects.flatMap(\.keys)) }
        let workouts = try of(.workout).flatMap { objects($0["workout"]) }
        let exercises = workouts.flatMap { objects($0["exercises"]) }
        let routines = try of(.routine)
        let planned = routines.flatMap { objects($0["exercises"]) }
        let written: [String: Set<String>] = [
            "Workout": fields(workouts), "WorkoutExercise": fields(exercises),
            "WorkoutSet": fields(exercises.flatMap { objects($0["sets"]) }),
            "Routine": fields(routines), "RoutineExercise": fields(planned),
            "RoutineSet": fields(planned.flatMap { objects($0["sets"]) }),
            "CustomExercise": fields(try of(.customExercise)),
            "ExercisePreference": fields(try of(.preference)),
            "TrainingPlan": fields(try of(.plan).flatMap { objects($0["plan"]) }),
            "AvoidedExercise": fields(try of(.avoidedExercise)),
            "SteadinessAnswer": fields(try of(.workout).flatMap { objects($0["steadiness"]) }),
            "WorkoutAdjustment": fields(try of(.workout).flatMap { objects($0["adjustment"]) }),
            "PlanReview": fields(try of(.plan).flatMap { objects($0["review"]) }),
        ]
        let entities = Schema(versionedSchema: ChalkSchemaV3.self).entities
        #expect(Set(entities.map(\.name)) == Set(written.keys))
        for entity in entities {
            var stored = Set(entity.attributes.map(\.name))
                .union(entity.relationships.map(\.name).filter { ["exercises", "sets"].contains($0) })
            // Only a workout in progress has something to put back.
            if entity.name == "WorkoutAdjustment" { stored.remove("removedData") }
            #expect(written[entity.name] == stored, "\(entity.name)")
        }
    }

    @Test func onlyFinishedWorkoutsAreSynced() async throws {
        let workout = Workout(startedAt: syncDate)
        context.insert(workout)
        try context.save()
        #expect(try await SyncDocument.all(in: container).isEmpty)
        #expect(try SyncDocument.current(.workout(workout.id), in: context) == nil)
    }

    @Test func equalSortIndexesDoNotChangeTheBytes() async throws {
        var results: [[Data]] = []
        for order in [[1, 2, 3], [3, 2, 1]] {
            let container = try ChalkStore.inMemory()
            let context = container.mainContext
            let workout = Workout(startedAt: syncDate, endedAt: syncDate + 60)
            workout.id = fixedID(1)
            context.insert(workout)
            let routine = Routine(name: "Legs")
            routine.id = fixedID(2)
            routine.createdAt = syncDate
            context.insert(routine)
            for number in order {
                let exercise = WorkoutExercise(exerciseID: "\(number)", exerciseName: "")
                exercise.id = fixedID(10 + number)
                workout.append(exercise)
                let planned = RoutineExercise(exerciseID: "\(number)", exerciseName: "")
                planned.id = fixedID(20 + number)
                routine.append(planned)
                for set in order {
                    let done = WorkoutSet(reps: set)
                    done.id = fixedID(number * 100 + set)
                    exercise.append(done)
                    let target = RoutineSet(targetRepsLower: set)
                    target.id = fixedID(number * 1000 + set)
                    planned.append(target)
                }
                context.insert(SteadinessAnswer(workoutExerciseID: exercise.id, isSteady: true, answeredAt: syncDate))
            }
            try context.save()
            let documents = try await SyncDocument.all(in: container)
            #expect(try documents.map(\.key).map { try SyncDocument.current($0, in: context) } == documents)
            results.append(documents.map(\.data))
        }
        #expect(results[0] == results[1])
    }

    @Test func refusesDataThatIsAboutAnotherItem() throws {
        let document = try workoutDocument(1)
        #expect(throws: TransferError.damaged) { try SyncDocument(key: .workout(fixedID(2)), data: document.data) }
        #expect(throws: DecodingError.self) { try SyncDocument(key: .routine(fixedID(1)), data: document.data) }
        #expect(throws: DecodingError.self) { try SyncDocument(key: document.key, data: Data("{}".utf8)) }
        let unfinished = String(decoding: document.data, as: UTF8.self)
            .replacingOccurrences(of: "\"endedAt\"", with: "\"x\"")
        #expect(throws: TransferError.damaged) { try SyncDocument(key: document.key, data: Data(unfinished.utf8)) }
    }

    @Test func theNewestOfTwoPreferencesCounts() async throws {
        for (note, day) in [("new", 2.0), ("old", 1.0)] {
            let preference = ExercisePreference(exerciseID: "Plank")
            preference.note = note
            preference.updatedAt = syncDate + day
            context.insert(preference)
        }
        try context.save()
        let documents = try await SyncDocument.all(in: container)
        #expect(documents == [try preferenceDocument("new", editedAt: syncDate + 2)])
        #expect(try SyncDocument.current(.preference("Plank"), in: context) == documents.first)
    }

    @Test func stopsWhenCancelled() async throws {
        try fillEveryKind(in: container)
        let task = Task { [container] in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await SyncDocument.all(in: container)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
