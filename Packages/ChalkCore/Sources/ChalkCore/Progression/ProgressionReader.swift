import Foundation
import SwiftData

/// Turns workout history into what `ProgressionAdvisor` needs, for one exercise of a workout.
///
/// Workouts started from a routine get advice, whether or not it belongs to a plan. Everything else is left as it was.
@MainActor
public struct ProgressionReader {
    /// The advice for one exercise of a workout.
    public struct Reading: Hashable, Sendable {
        public let target: ProgressionAdvisor.Target
        /// Working sets the routine asks for. `nil` when it does not have the exercise, has it twice, or
        /// the workout was cut short.
        public let plannedSets: Int?
        public let suggestion: ProgressionAdvisor.Suggestion
        /// The user chose to take this workout easier.
        public let isLighter: Bool
        /// Working sets of the same exercise earlier in the workout, which continue one count.
        fileprivate let setsBefore: Int
        fileprivate let unit: WeightUnit
        fileprivate let step: Double

        /// Whether "Did that feel steady?" applies now: every working set is ticked and reached the top.
        @MainActor
        public func asksIfSteady(_ exercise: WorkoutExercise) -> Bool {
            let working = exercise.orderedSets.filter(ProgressionReader.isWorking)
            guard !isLighter, !working.isEmpty, working.allSatisfy({ $0.isCompleted && $0.reps != nil }) else { return false }
            return ProgressionAdvisor(unit: unit, step: step).shouldAskIfSteady(
                target: target, sets: working.compactMap(ProgressionReader.completed),
                plannedSets: plannedSets ?? working.count)
        }

        /// What the advice puts in a set's empty fields. A weight already logged above can win: see
        /// `AdvisedWeight`. Nothing for warm-ups and drop sets. The phone and the watch both use this, so they agree.
        @MainActor
        public func values(
            for set: WorkoutSet, in exercise: WorkoutExercise
        ) -> (weightKilograms: Double?, reps: Int?) {
            guard !set.wasDeleted, ProgressionReader.isWorking(set) else { return (nil, nil) }
            let above = exercise.orderedSets.filter { $0.sortIndex < set.sortIndex }.map {
                AdvisedWeight.Set(kind: $0.kind, isCompleted: $0.isCompleted, weightKilograms: $0.weightKilograms)
            }
            let weight = AdvisedWeight.value(above: above, advice: suggestion.weightKilograms, isLighter: isLighter)
            let index = setsBefore + above.count { AdvisedWeight.isWorking($0.kind) }
            return (weight, suggestion.reps(forSet: index))
        }
    }

    /// How many earlier workouts are looked at. Enough for six of each when two days take turns.
    private static let lookBack = 12

    private let context: ModelContext
    private let steps: WeightSteps
    private let raisesTargets: Bool

    /// - Parameter raisesTargets: `false` gives no advice, so that last time's numbers are shown instead. Except on
    ///   a day the user chose to take easier, which is a request for advice.
    public init(context: ModelContext, steps: WeightSteps, raisesTargets: Bool = true) {
        self.context = context
        self.steps = steps
        self.raisesTargets = raisesTargets
    }

    public init(context: ModelContext, settings: AppSettings) {
        self.init(context: context, steps: settings.weightSteps, raisesTargets: settings.raisesTargets)
    }

    /// Warm-ups and drop sets say nothing about progress and get no advice.
    public static func isWorking(_ set: WorkoutSet) -> Bool {
        AdvisedWeight.isWorking(set.kind)
    }

    /// `nil` when there is nothing to advise: the workout is not from a routine, the exercise has no rep range
    /// or does not count reps, or its sets aim for different ranges, such as a pyramid.
    public func reading(
        for exercise: WorkoutExercise, definition: ExerciseDefinition, now: Date = .now
    ) throws -> Reading? {
        guard let workout = exercise.workout, let routineID = workout.routineID,
              let target = Self.target(Self.range(exercise.orderedSets.filter(Self.isWorking)), definition)
        else { return nil }
        let adjustment = try context.adjustments(for: [workout.id]).last
        let isLighter = adjustment?.isLighter == true
        guard raisesTargets || isLighter else { return nil }

        let id = exercise.exerciseID
        let step = steps.step(for: definition.equipment)
        let advisor = ProgressionAdvisor(unit: steps.unit, step: step)
        let sessions = try sessions(of: id, for: target, before: workout.startedAt)
        guard var suggestion = isLighter
            ? advisor.lighterSuggestion(for: target, sessions: sessions, now: now)
            : advisor.suggestion(for: target, sessions: sessions, now: now)
        else { return nil }
        let routine = try routine(routineID)
        let planned = routine?.orderedExercises.filter { $0.exerciseID == id } ?? []
        if suggestion.reason == .findStartingWeight, Self.savedWeight(planned) != nil {
            suggestion.reason = .startWithSavedWeight
        }
        // A workout started before the plan was rewritten asks for what the old one did.
        let rewritten = try PlanStore(context: context).plan(containing: routineID).map(rewrittenAt) ?? .distantPast
        let isPlanKnown = planned.count == 1 && adjustment?.wasShortened != true && workout.startedAt >= rewritten
        let earlier = workout.orderedExercises.prefix { $0 !== exercise }.filter { $0.exerciseID == id }
        return Reading(
            target: target, plannedSets: isPlanKnown ? Self.workingCount(planned) : nil,
            suggestion: suggestion, isLighter: isLighter,
            setsBefore: earlier.flatMap(\.orderedSets).count(where: Self.isWorking), unit: steps.unit, step: step)
    }

    /// What starting the routine now would put in an exercise's working sets, for showing it beforehand.
    /// `nil` when there is no advice, or no weight to go on yet.
    public func next(
        for exercise: RoutineExercise, definition: ExerciseDefinition, now: Date = .now
    ) throws -> (weightKilograms: Double?, reps: [Int])? {
        let working = exercise.orderedSets.filter { AdvisedWeight.isWorking($0.kind) }
        guard raisesTargets, let target = Self.target(Self.range(working), definition) else { return nil }
        let advisor = ProgressionAdvisor(unit: steps.unit, step: steps.step(for: definition.equipment))
        let sessions = try sessions(of: exercise.exerciseID, for: target, before: now)
        guard let suggestion = advisor.suggestion(for: target, sessions: sessions, now: now) else { return nil }
        let isNew = suggestion.reason == .findStartingWeight || suggestion.reason == .findStartingReps
        let weight = suggestion.weightKilograms ?? (isNew ? Self.savedWeight([exercise]) : nil)
        if isNew, weight == nil { return nil }
        // The same exercise earlier in the routine has used up the first of last time's sets.
        let earlier = exercise.routine?.orderedExercises.prefix { $0 !== exercise }
            .filter { $0.exerciseID == exercise.exerciseID } ?? []
        let setsBefore = Self.workingCount(earlier) ?? 0
        return (weight, working.indices.map { suggestion.reps(forSet: setsBefore + $0) })
    }

    // MARK: - History

    /// The exercise's history as seen from a rep range.
    private func sessions(
        of exerciseID: String, for target: ProgressionAdvisor.Target, before date: Date
    ) throws -> [ProgressionAdvisor.Session] {
        var sessions = try sessions(of: exerciseID, before: date)
        // A heavy day and a light day are judged apart. The other one still counts as training, so it is
        // passed on as a light day. Until this range has been done once, the other is all there is to go on.
        let range = target.repsLower...target.repsUpper
        guard sessions.contains(where: { $0.targetReps == range && !$0.isLighter }) else { return sessions }
        let others = Set(
            try context.fetch(FetchDescriptor<RoutineExercise>(predicate: #Predicate { $0.exerciseID == exerciseID }))
                .compactMap { Self.range($0.orderedSets.filter { AdvisedWeight.isWorking($0.kind) }) }
        ).subtracting([range])
        for index in sessions.indices {
            if let done = sessions[index].targetReps, others.contains(done) { sessions[index].isLighter = true }
        }
        return sessions
    }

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
        let adjustments = Dictionary(
            try context.adjustments(for: groups.map(\.workout.id)).map { ($0.workoutID, $0) },
            uniquingKeysWith: { _, newest in newest })
        let plans = try PlanStore(context: context).all()
        var rewritten: [UUID: Date] = [:]
        for plan in plans {
            let date = try rewrittenAt(plan)
            for id in plan.routineIDs { rewritten[id] = date }
        }
        return try groups.map { workout, entries in
            let sets = entries.flatMap(\.orderedSets).filter { Self.isWorking($0) && $0.isCompleted }
            let given = entries.compactMap { answers[$0.id] }
            let isSteady = given.isEmpty ? nil : !given.contains(false)
            // Unticked sets are deleted when a workout is finished, so how many were meant to be done can only
            // come from the routine. It may have changed since, which is put right by the next workout.
            // An answered session is never doubted: the question is only asked when every planned set was done.
            var planned: Int?
            let adjustment = adjustments[workout.id]
            if isSteady == nil, adjustment?.wasShortened != true, let routineID = workout.routineID,
               workout.startedAt >= rewritten[routineID] ?? .distantPast, let routine = try routine(routineID) {
                planned = Self.workingCount(routine.orderedExercises.filter { $0.exerciseID == exerciseID })
            }
            return ProgressionAdvisor.Session(
                date: workout.startedAt, sets: sets.compactMap(Self.completed), plannedSets: planned,
                isSteady: isSteady, isLighter: adjustment?.isLighter == true, targetReps: Self.range(sets))
        }
    }

    /// When the plan's workouts were last written anew.
    private func rewrittenAt(_ plan: TrainingPlan) throws -> Date {
        try context.reviews(of: plan.id).last?.planChangedAt ?? .distantPast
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

    private static func target(
        _ range: ClosedRange<Int>?, _ definition: ExerciseDefinition
    ) -> ProgressionAdvisor.Target? {
        guard let range, definition.tracking == .weightAndReps || definition.tracking == .bodyweightReps else { return nil }
        return .init(
            repsLower: range.lowerBound, repsUpper: range.upperBound,
            usesWeight: definition.tracking == .weightAndReps)
    }

    /// The weight an exercise starts with when it was never done.
    private static func savedWeight(_ exercises: [RoutineExercise]) -> Double? {
        exercises.flatMap(\.orderedSets).first { AdvisedWeight.isWorking($0.kind) && $0.weightKilograms != nil }?
            .weightKilograms
    }

    private static func workingCount(_ exercises: [RoutineExercise]) -> Int? {
        let count = exercises.flatMap(\.orderedSets).count { AdvisedWeight.isWorking($0.kind) }
        return count > 0 ? count : nil
    }

    static func range(_ sets: [WorkoutSet]) -> ClosedRange<Int>? {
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
