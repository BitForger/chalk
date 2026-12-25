import Foundation
import SwiftData

/// Turns workout history into what `ProgressionAdvisor` needs, for one exercise of a workout.
///
/// Only workouts from a plan's routine get advice. Everything else is left as it was.
@MainActor
public struct ProgressionReader {
    /// The advice for one exercise of a workout.
    public struct Reading: Hashable, Sendable {
        public let target: ProgressionAdvisor.Target
        /// Working sets the routine asks for. `nil` when it does not have the exercise, or has it twice.
        public let plannedSets: Int?
        public let suggestion: ProgressionAdvisor.Suggestion
        fileprivate let unit: WeightUnit
        fileprivate let step: Double

        /// Whether "Did that feel steady?" applies now: every working set is ticked and reached the top.
        @MainActor
        public func asksIfSteady(_ exercise: WorkoutExercise) -> Bool {
            let working = exercise.orderedSets.filter(ProgressionReader.isWorking)
            guard !working.isEmpty, working.allSatisfy({ $0.isCompleted && $0.reps != nil }) else { return false }
            return ProgressionAdvisor(unit: unit, step: step).shouldAskIfSteady(
                target: target, sets: working.compactMap(ProgressionReader.completed),
                plannedSets: plannedSets ?? working.count)
        }
    }

    /// How many earlier workouts are looked at. Enough for six of each when two days take turns.
    private static let lookBack = 12

    private let context: ModelContext
    private let steps: WeightSteps

    public init(context: ModelContext, steps: WeightSteps) {
        self.context = context
        self.steps = steps
    }

    /// Warm-ups and drop sets say nothing about progress and get no advice.
    public static func isWorking(_ set: WorkoutSet) -> Bool {
        set.kind == .working || set.kind == .failure
    }

    /// `nil` when there is nothing to advise: the workout is not from a plan, the exercise has no rep range
    /// or does not count reps, or its sets aim for different ranges, such as a pyramid.
    public func reading(
        for exercise: WorkoutExercise, definition: ExerciseDefinition, now: Date = .now
    ) throws -> Reading? {
        guard definition.tracking == .weightAndReps || definition.tracking == .bodyweightReps,
              let workout = exercise.workout, let routineID = workout.routineID,
              let range = Self.range(exercise.orderedSets.filter(Self.isWorking)) else { return nil }
        let plans = PlanStore(context: context)
        guard let plan = try plans.plan(containing: routineID) else { return nil }

        let id = exercise.exerciseID
        let target = ProgressionAdvisor.Target(
            repsLower: range.lowerBound, repsUpper: range.upperBound,
            usesWeight: definition.tracking == .weightAndReps)
        let otherDays = Set(
            try plans.routines(of: plan)
                .flatMap(\.orderedExercises)
                .filter { $0.exerciseID == id }
                .compactMap { Self.range($0.orderedSets.filter { $0.kind == .working || $0.kind == .failure }) }
        ).subtracting([range])
        var sessions = try sessions(of: id, before: workout.startedAt)
        // A heavy day and a light day are judged apart. The other one still counts as training, so it is
        // passed on as a light day. Until this range has been done once, the other is all there is to go on.
        if sessions.contains(where: { $0.targetReps == range }) {
            for index in sessions.indices {
                if let done = sessions[index].targetReps, otherDays.contains(done) { sessions[index].isLighter = true }
            }
        }

        let step = steps.step(for: definition.equipment)
        let advisor = ProgressionAdvisor(unit: steps.unit, step: step)
        guard let suggestion = advisor.suggestion(for: target, sessions: sessions, now: now) else { return nil }
        let routine = try routine(routineID)
        let planned = routine?.orderedExercises.filter { $0.exerciseID == id }
        return Reading(
            target: target, plannedSets: planned?.count == 1 ? planned.flatMap(Self.workingCount) : nil,
            suggestion: suggestion, unit: steps.unit, step: step)
    }

    // MARK: - History

    /// The newest finished workouts with a completed working set of the exercise, newest first.
    private func sessions(of exerciseID: String, before date: Date) throws -> [ProgressionAdvisor.Session] {
        let history = WorkoutHistory(context: context)
        var groups: [(workout: Workout, entries: [WorkoutExercise])] = []
        for entry in try history.entries(for: exerciseID, before: date) {
            guard let workout = entry.workout,
                  entry.orderedSets.contains(where: { Self.completed($0) != nil && Self.isWorking($0) })
            else { continue }
            // The same exercise twice in one workout is one session.
            if let index = groups.firstIndex(where: { $0.workout === workout }) {
                groups[index].entries.append(entry)
            } else if groups.count < Self.lookBack {
                groups.append((workout, [entry]))
            }
        }
        let answers = try history.steadiness(for: groups.flatMap { $0.entries.map(\.id) })
        return try groups.map { workout, entries in
            let sets = entries.flatMap(\.orderedSets).filter { Self.isWorking($0) && $0.isCompleted }
            let given = entries.compactMap { answers[$0.id] }
            let isSteady = given.isEmpty ? nil : !given.contains(false)
            // Unticked sets are deleted when a workout is finished, so how many were meant to be done can only
            // come from the routine. It may have changed since, which is put right by the next workout.
            // An answered session is never doubted: the question is only asked when every planned set was done.
            var planned: Int?
            if isSteady == nil, let routineID = workout.routineID, let routine = try routine(routineID) {
                planned = Self.workingCount(routine.orderedExercises.filter { $0.exerciseID == exerciseID })
            }
            return ProgressionAdvisor.Session(
                date: workout.startedAt, sets: sets.compactMap(Self.completed), plannedSets: planned,
                isSteady: isSteady, targetReps: Self.range(sets))
        }
    }

    private func routine(_ id: UUID) throws -> Routine? {
        var descriptor = FetchDescriptor<Routine>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    // MARK: - Reading models

    private static func completed(_ set: WorkoutSet) -> ProgressionAdvisor.CompletedSet? {
        guard set.isCompleted, let reps = set.reps else { return nil }
        return ProgressionAdvisor.CompletedSet(weightKilograms: set.weightKilograms, reps: reps)
    }

    private static func workingCount(_ exercises: [RoutineExercise]) -> Int? {
        let count = exercises.flatMap(\.orderedSets).count { $0.kind == .working || $0.kind == .failure }
        return count > 0 ? count : nil
    }

    private static func range(_ sets: [WorkoutSet]) -> ClosedRange<Int>? {
        range(sets.map { ($0.targetRepsLower, $0.targetRepsUpper) })
    }

    private static func range(_ sets: [RoutineSet]) -> ClosedRange<Int>? {
        range(sets.map { ($0.targetRepsLower, $0.targetRepsUpper) })
    }

    /// The rep range all the sets aim for, or `nil` when they have none or disagree.
    private static func range(_ targets: [(Int?, Int?)]) -> ClosedRange<Int>? {
        let ranges = Set(targets.compactMap { lower, upper -> ClosedRange<Int>? in
            guard let first = lower ?? upper, let second = upper ?? lower else { return nil }
            return min(first, second)...max(first, second)
        })
        return ranges.count == 1 ? ranges.first : nil
    }
}
