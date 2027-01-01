import Foundation
import SwiftData
import Testing
@testable import ChalkCore

let syncDate = Date(timeIntervalSinceReferenceDate: 800_000_000)

func fixedID(_ number: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", number))!
}

/// A finished workout with one completed set.
func workoutDocument(
    _ number: Int, title: String = "Legs", notes: String = "", importID: String? = nil, reps: Int = 5
) throws -> SyncDocument {
    let set = ChalkBackup.WorkoutSetRecord(
        id: fixedID(number + 2_000), sortIndex: 0, kindRaw: "working", weightKilograms: 100, reps: reps,
        completedAt: syncDate)
    let exercise = ChalkBackup.WorkoutExerciseRecord(
        id: fixedID(number + 1_000), exerciseID: "Barbell_Squat", exerciseName: "Barbell Squat", sortIndex: 0,
        notes: "", sets: [set])
    let record = ChalkBackup.WorkoutRecord(
        id: fixedID(number), title: title, notes: notes, startedAt: syncDate, endedAt: syncDate + 60,
        importID: importID, healthRecorderRaw: "phone", exercises: [exercise])
    return try SyncDocument(.workout(.init(workout: record, steadiness: [])))
}

func preferenceDocument(_ note: String, editedAt: Date = syncDate) throws -> SyncDocument {
    try SyncDocument(.preference(.init(
        exerciseID: "Plank", isFavorite: false, isHidden: false, note: note, updatedAt: editedAt)))
}

/// One of each kind with every field filled, linked the way the app links them.
func fillEveryKind(in container: ModelContainer) throws {
    let context = ModelContext(container)
    try TestStore.fillVersion1Fields(context)
    let finished = try #require(try context.fetch(FetchDescriptor<Workout>(
        predicate: #Predicate { $0.endedAt != nil })).first)
    let exercise = finished.orderedExercises[0]
    context.insert(SteadinessAnswer(
        workoutExerciseID: exercise.id, isSteady: true, answeredAt: Date(timeIntervalSinceReferenceDate: 9.5)))
    let adjustment = WorkoutAdjustment(
        workoutID: finished.id, isLighter: true, minutes: 30, createdAt: Date(timeIntervalSinceReferenceDate: 3.5))
    adjustment.wasShortened = true
    context.insert(adjustment)
    let plan = TrainingPlan(name: "Full body", sortIndex: 2)
    plan.createdAt = Date(timeIntervalSinceReferenceDate: 2.5)
    plan.routineIDs = [UUID(), UUID()]
    plan.request = PlanRequest()
    plan.sharedID = UUID()
    context.insert(plan)
    let review = PlanReview(planID: plan.id, reviewedAt: Date(timeIntervalSinceReferenceDate: 4.5))
    review.planChangedAt = Date(timeIntervalSinceReferenceDate: 3.5)
    context.insert(review)
    context.insert(AvoidedExercise(exerciseID: "Plank"))
    try context.save()
}

extension SyncLedger {
    /// A pass with no workout in progress.
    func merge(_ local: [SyncDocument], with fetched: SyncFetch, now: Date = syncDate) -> SyncPlan {
        merge(local, with: fetched, inProgress: nil, now: now)
    }
}

extension SyncDocument {
    /// The same item as an app that writes it differently would have uploaded it.
    func writtenByAnotherVersion() throws -> SyncDocument {
        let text = String(decoding: data, as: UTF8.self)
        return try SyncDocument(key: key, data: Data(#"{"fromTheFuture":1,\#(text.dropFirst())"#.utf8))
    }
}
