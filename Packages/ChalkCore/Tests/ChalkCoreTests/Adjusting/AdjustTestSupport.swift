import Foundation
import SwiftData
@testable import ChalkCore

/// A workout's contents as plain values, to compare before and after.
struct Shape: Equatable {
    var exercises: [ChalkBackup.WorkoutExerciseRecord]

    @MainActor
    init(_ workout: Workout) {
        exercises = workout.orderedExercises.map(ChalkBackup.WorkoutExerciseRecord.init)
    }
}

extension Workout {
    @MainActor var setCounts: [Int] { orderedExercises.map(\.orderedSets.count) }
}

@MainActor
struct AdjustFixture {
    final class Disk {
        var isFull = false
        func save(_ context: ModelContext) throws {
            if isFull { throw CocoaError(.fileWriteOutOfSpace) }
            try context.save()
        }
    }

    let disk = Disk()
    let container: ModelContainer
    let store: WorkoutSessionStore
    let plans: PlanStore
    static let ids = ["Barbell_Squat", "Barbell_Bench_Press_-_Medium_Grip", "Barbell_Curl", "Plank_Custom", "Pullups"]

    init(container: ModelContainer? = nil) throws {
        let container = try container ?? ChalkStore.inMemory()
        self.container = container
        store = try WorkoutSessionStore(context: container.mainContext, save: disk.save)
        plans = PlanStore(context: container.mainContext)
    }

    var context: ModelContext { container.mainContext }

    /// A one-day plan. The last two exercises are a superset and the first has a set weight and a note.
    func routine(sets: Int = 4, range: ClosedRange<Int> = 6...10, exercises: [String] = ids) throws -> Routine {
        let day = PlanProposal.Day(name: "Day", exercises: exercises.map {
            .init(exerciseID: $0, sets: sets, repsLower: range.lowerBound, repsUpper: range.upperBound)
        })
        let plan = try plans.create(PlanProposal(name: "Plan", request: PlanRequest(), days: [day])) { $0 }
        let routine = try plans.routines(of: plan)[0]
        if exercises.count > 2 {
            let group = UUID()
            for exercise in routine.orderedExercises.suffix(2) { exercise.supersetID = group }
            routine.orderedExercises[0].notes = "Belt"
            routine.orderedExercises[0].orderedSets[0].weightKilograms = 40
            try context.save()
        }
        return routine
    }

    /// Ticks the first `count` sets of an exercise.
    func tick(_ exercise: WorkoutExercise, _ count: Int, weight: Double? = 60, reps: Int = 8) throws {
        let workout = exercise.workout!
        for set in exercise.orderedSets.prefix(count) {
            try store.edit(workout) { _ in (set.weightKilograms, set.reps) = (weight, reps) }
            try store.setCompleted(true, set)
        }
    }

    /// What storage holds, read with a new context.
    func stored() throws -> Shape {
        let context = ModelContext(container)
        return Shape(try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil }))[0])
    }

    func adjustments() throws -> [SessionAdjustment] {
        try ModelContext(container).fetch(FetchDescriptor<Workout>()).compactMap(\.adjustment)
    }
}
