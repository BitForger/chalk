import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct SyncApplyTests {
    let container: ModelContainer

    init() throws {
        container = try ChalkStore.inMemory()
    }

    private var context: ModelContext { container.mainContext }

    @Test func everyKindSurvivesBeingAppliedToAnEmptyStore() async throws {
        try fillEveryKind(in: container)
        let documents = try await SyncDocument.all(in: container)
        #expect(Set(documents.map(\.key.kind)) == Set(SyncKey.Kind.allCases))

        let other = try ChalkStore.inMemory()
        let store = try WorkoutSessionStore(context: other.mainContext)
        let downloaded = try documents.map { try SyncDocument(key: $0.key, data: $0.data) }
        #expect(downloaded == documents)
        let plan = SyncLedger(accountID: "me").merge(
            [], with: SyncFetch(isComplete: true, records: downloaded.map { .init(document: $0, changedAt: syncDate) }),
            now: syncDate)
        let digests = try store.applySynced(plan.changes)
        #expect(digests == Dictionary(uniqueKeysWithValues: documents.map { ($0.key, Optional($0.digest)) }))
        #expect(try await SyncDocument.all(in: other) == documents)
    }

    /// Every field must be written to an item that is already there, too.
    @Test func everyFieldIsWrittenOverAnItemThatIsThere() async throws {
        try fillEveryKind(in: container)
        let documents = try await SyncDocument.all(in: container)
        // The same items with other values in every field that is not an ID.
        var blank: [SyncDocument] = []
        for document in documents {
            var contents = try document.contents()
            contents.blankEveryField()
            blank.append(try SyncDocument(contents))
        }
        let other = try ChalkStore.inMemory()
        let store = try WorkoutSessionStore(context: other.mainContext)
        func change(_ documents: [SyncDocument], expecting: [SyncDocument]) -> [SyncChange] {
            documents.map { document in
                SyncChange(
                    key: document.key, document: document,
                    expected: expecting.first { $0.key == document.key }?.digest, remote: nil)
            }
        }
        _ = try store.applySynced(change(blank, expecting: []))
        #expect(try await SyncDocument.all(in: other) == blank)
        _ = try store.applySynced(change(documents, expecting: blank))
        #expect(try await SyncDocument.all(in: other) == documents)
    }

    /// The store keeps no NaN, so what arrives with one is stored without. What apply reports must be what is
    /// read next, or the item would count as edited here.
    @Test(arguments: [Double.infinity, -.infinity, .nan])
    func numbersJSONCannotHoldSurvive(weight: Double) async throws {
        guard case .workout(var value) = try workoutDocument(1).contents() else { return }
        value.workout.exercises[0].sets[0].weightKilograms = weight
        let document = try SyncDocument(.workout(value))
        let downloaded = try SyncDocument(key: document.key, data: document.data)
        #expect(downloaded.storedDigest == document.digest)

        let store = try WorkoutSessionStore(context: context)
        let change = SyncChange(key: document.key, document: downloaded, expected: nil, remote: nil)
        let digests = try store.applySynced([change])
        let read = try #require(try await SyncDocument.all(in: container).first)
        #expect(digests == [document.key: read.digest])
        if !weight.isNaN { #expect(read == document) }
    }

    // MARK: What was decided may no longer fit

    private struct Failure: Error {}

    private func makeStore(failing: @escaping () -> Bool = { false }) throws -> WorkoutSessionStore {
        try WorkoutSessionStore(context: context) {
            if failing() { throw Failure() }
            try $0.save()
        }
    }

    private func change(_ document: SyncDocument, expected: String? = nil) -> SyncChange {
        SyncChange(key: document.key, document: document, expected: expected, remote: nil)
    }

    private func deletion(of key: SyncKey) throws -> SyncChange {
        SyncChange(key: key, document: nil, expected: try SyncDocument.current(key, in: context)?.digest, remote: nil)
    }

    private func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
        try ModelContext(container).fetchCount(FetchDescriptor<T>())
    }

    /// Adds the items the way a pass on an empty store does.
    private func add(_ documents: [SyncDocument], to store: WorkoutSessionStore) throws {
        let digests = try store.applySynced(documents.map { change($0) })
        #expect(digests.count == documents.count)
    }

    @Test func updatesWhatIsThereInPlace() throws {
        let store = try makeStore()
        let old = try workoutDocument(1)
        try add([old], to: store)
        let workout = try #require(try context.fetch(FetchDescriptor<Workout>()).first)
        let exercise = workout.orderedExercises[0]
        let set = exercise.orderedSets[0]

        let new = try workoutDocument(1, title: "Push", reps: 8)
        #expect(try store.applySynced([change(new, expected: old.digest)]) == [new.key: new.digest])
        #expect(try context.fetch(FetchDescriptor<Workout>()).first === workout)
        #expect(workout.orderedExercises.first === exercise && exercise.orderedSets.first === set)
        #expect(workout.title == "Push" && set.reps == 8)
        #expect(!context.hasChanges)
    }

    @Test func skipsWhatChangedInTheMeantime() throws {
        let store = try makeStore()
        let old = try workoutDocument(1)
        try add([old], to: store)
        let update = change(try workoutDocument(1, title: "Theirs"), expected: old.digest)
        let removal = try deletion(of: old.key)
        let addition = change(try preferenceDocument("theirs"))
        let workout = try #require(try context.fetch(FetchDescriptor<Workout>()).first)
        try store.edit(workout) { $0.title = "Mine" }
        let preference = ExercisePreference(exerciseID: "Plank")
        preference.note = "mine"
        context.insert(preference)

        #expect(try store.applySynced([update, removal, addition]).isEmpty)
        #expect(workout.title == "Mine" && preference.note == "mine")
        #expect(try count(Workout.self) == 1)
    }

    @Test func neverTouchesTheWorkoutInProgress() throws {
        let store = try makeStore()
        let workout = try store.startEmpty(title: "Now", at: syncDate)
        workout.id = fixedID(1)
        try context.save()
        let changes = [change(try workoutDocument(1)), try deletion(of: .workout(fixedID(1)))]
        #expect(try store.applySynced(changes).isEmpty)
        #expect(store.active === workout && workout.title == "Now")
        #expect(workout.orderedExercises.isEmpty)
    }

    @MainActor private final class Recorder: WorkoutObserver {
        var events: [String] = []
        var deleted: [(UUID, UUID?)] = []
        func workoutDidStart(_ workout: Workout) { events.append("start") }
        func workoutDidChange(_ workout: Workout) { events.append("change") }
        func workoutDidFinish(_ workout: Workout) { events.append("finish") }
        func finishedWorkoutDidChange(_ workout: Workout) { events.append("edit") }
        func finishedWorkoutDidDelete(id: UUID, healthKitID: UUID?) { deleted.append((id, healthKitID)) }
    }

    /// Health would export what was added or edited again, but its sample of a deleted workout has to go.
    @Test func tellsObserversOfDeletedWorkoutsOnly() async throws {
        try fillEveryKind(in: container)
        let documents = try await SyncDocument.all(in: container)
        let healthKitID = try #require(try context.fetch(FetchDescriptor<Workout>()).compactMap(\.healthKitID).first)
        let other = try ChalkStore.inMemory()
        let store = try WorkoutSessionStore(context: other.mainContext)
        let recorder = Recorder()
        store.add(observer: recorder)
        let digests = try store.applySynced(documents.map { change($0) })
        #expect(digests.count == documents.count)
        #expect(recorder.events.isEmpty && recorder.deleted.isEmpty)

        let removals = documents.map {
            SyncChange(key: $0.key, document: nil, expected: $0.digest, remote: nil)
        }
        let gone = try store.applySynced(removals)
        #expect(gone == Dictionary(uniqueKeysWithValues: documents.map { ($0.key, String?.none) }))
        // Everything that belongs to them went with them.
        func isEmpty<T: PersistentModel>(_ type: T.Type) throws -> Bool {
            try ModelContext(other).fetchCount(FetchDescriptor<T>()) == 0
        }
        #expect(try isEmpty(Workout.self) && isEmpty(WorkoutExercise.self) && isEmpty(WorkoutSet.self))
        #expect(try isEmpty(Routine.self) && isEmpty(RoutineExercise.self) && isEmpty(RoutineSet.self))
        #expect(try isEmpty(TrainingPlan.self) && isEmpty(PlanReview.self))
        #expect(try isEmpty(SteadinessAnswer.self) && isEmpty(WorkoutAdjustment.self))
        #expect(try isEmpty(CustomExercise.self) && isEmpty(ExercisePreference.self) && isEmpty(AvoidedExercise.self))
        #expect(recorder.events.isEmpty)
        #expect(recorder.deleted.count == documents.count { $0.key.kind == .workout })
        #expect(recorder.deleted.contains { $0.1 == healthKitID })
    }

    @Test func screensHearThatAnswersOrAdjustmentsChanged() throws {
        let store = try makeStore()
        let old = try workoutDocument(1)
        try add([old], to: store)
        try add([try preferenceDocument("a")], to: store)
        #expect(store.planChanges == 0)

        guard case .workout(var value) = try old.contents() else { return }
        let exercise = value.workout.exercises[0].id
        value.steadiness = [.init(workoutExerciseID: exercise, isSteady: true, answeredAt: syncDate)]
        let answered = try SyncDocument(.workout(value))
        _ = try store.applySynced([change(answered, expected: old.digest)])
        #expect(store.planChanges == 1)
        _ = try store.applySynced([try deletion(of: old.key)])
        #expect(store.planChanges == 2)
    }

    @Test func aFailedSaveEndsRightOnTheNextAttempt() throws {
        var isFailing = false
        let store = try makeStore { isFailing }
        let old = try workoutDocument(1)
        let other = try workoutDocument(2)
        try add([old, other], to: store)
        let recorder = Recorder()
        store.add(observer: recorder)
        let new = try workoutDocument(1, title: "Push")
        let changes = [
            change(new, expected: old.digest), try deletion(of: other.key), change(try preferenceDocument("a")),
        ]

        isFailing = true
        #expect(throws: SaveError.self) { try store.applySynced(changes) }
        // Health still has to hear of it: the next save stores the deletion.
        #expect(recorder.deleted.map(\.0) == [fixedID(2)])
        isFailing = false

        let digests = try store.applySynced(changes)
        #expect(digests == [new.key: new.digest, other.key: nil, changes[2].key: changes[2].document?.digest])
        #expect(!context.hasChanges)
        #expect(try count(Workout.self) == 1)
        #expect(try count(WorkoutSet.self) == 1)
        #expect(try count(ExercisePreference.self) == 1)
    }

    // MARK: A screen that still shows a deleted workout

    @Test func editingAWorkoutThatWasDeletedMeanwhileChangesNothing() throws {
        let store = try makeStore()
        try add([try workoutDocument(1)], to: store)
        let workout = try #require(try context.fetch(FetchDescriptor<Workout>()).first)
        _ = try store.applySynced([try deletion(of: .workout(workout.id))])
        let recorder = Recorder()
        store.add(observer: recorder)

        var ran = false
        #expect(throws: SessionError.deleted) { try store.edit(workout) { _ in ran = true } }
        let squat = try #require(ExerciseCatalog.bundled["Barbell_Squat"])
        #expect(throws: SessionError.deleted) { try store.addExercise(squat, to: workout) }
        try store.setHealthKitID(UUID(), for: workout)
        try store.setHealthRecorder(.watch, for: workout)
        try store.delete(workout)

        #expect(!ran && !context.hasChanges)
        #expect(recorder.events.isEmpty && recorder.deleted.isEmpty)
        #expect(try count(Workout.self) == 0 && count(WorkoutExercise.self) == 0)
    }
}


private extension SyncContents {
    mutating func blankEveryField() {
        switch self {
        case .workout(var value):
            value.workout.title = "x"
            value.workout.notes = "x"
            value.workout.startedAt = syncDate
            value.workout.endedAt = syncDate
            value.workout.routineID = nil
            value.workout.importID = nil
            value.workout.healthKitID = nil
            value.workout.healthRecorderRaw = "x"
            for index in value.workout.exercises.indices {
                value.workout.exercises[index].exerciseID = "x"
                value.workout.exercises[index].exerciseName = "x"
                value.workout.exercises[index].sortIndex += 10
                value.workout.exercises[index].supersetID = nil
                value.workout.exercises[index].notes = "x"
                for set in value.workout.exercises[index].sets.indices {
                    let old = value.workout.exercises[index].sets[set]
                    value.workout.exercises[index].sets[set] = .init(
                        id: old.id, sortIndex: old.sortIndex + 10, kindRaw: "x")
                }
            }
            for index in value.steadiness.indices {
                value.steadiness[index].isSteady.toggle()
                value.steadiness[index].answeredAt = syncDate
            }
            value.adjustment = value.adjustment.map {
                .init(workoutID: $0.workoutID, isLighter: false, wasShortened: false, createdAt: syncDate)
            }
            self = .workout(value)
        case .routine(var record):
            record.name = "x"
            record.notes = "x"
            record.sortIndex += 10
            record.createdAt = syncDate
            for index in record.exercises.indices {
                record.exercises[index].exerciseID = "x"
                record.exercises[index].exerciseName = "x"
                record.exercises[index].sortIndex += 10
                record.exercises[index].supersetID = nil
                record.exercises[index].notes = "x"
                for set in record.exercises[index].sets.indices {
                    let old = record.exercises[index].sets[set]
                    record.exercises[index].sets[set] = .init(id: old.id, sortIndex: old.sortIndex + 10, kindRaw: "x")
                }
            }
            self = .routine(record)
        case .plan(var value):
            value.plan.name = "x"
            value.plan.sortIndex += 10
            value.plan.createdAt = syncDate
            value.plan.routineIDStrings = []
            value.plan.requestData = nil
            value.plan.sharedID = fixedID(0)
            value.review?.reviewedAt = syncDate
            value.review?.planChangedAt = nil
            self = .plan(value)
        case .customExercise(let old):
            self = .customExercise(.init(
                exerciseID: old.exerciseID, name: "x", instructions: "x", primaryMusclesRaw: [],
                secondaryMusclesRaw: [], equipmentRaw: "x", trackingRaw: "x", createdAt: syncDate))
        case .preference(let old):
            self = .preference(.init(
                exerciseID: old.exerciseID, isFavorite: !old.isFavorite, isHidden: !old.isHidden, note: "x",
                updatedAt: syncDate))
        case .avoidedExercise(let old):
            self = .avoidedExercise(.init(exerciseID: old.exerciseID, createdAt: syncDate))
        }
    }
}
