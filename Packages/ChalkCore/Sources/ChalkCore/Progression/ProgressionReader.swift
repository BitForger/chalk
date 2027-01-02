import Foundation
import SwiftData

/// Turns workout history into what `ProgressionAdvisor` needs, for one exercise of a workout.
///
/// Workouts started from a routine get advice, whether or not it belongs to a plan. Everything else is left as it was.
@MainActor
public struct ProgressionReader {
    /// The advice for one exercise of a workout.
    public struct Reading: Hashable, Sendable {
        /// `nil` when the sets have no reps in common to aim for, and only the user's own numbers are followed.
        public let target: ProgressionAdvisor.Target?
        /// Working sets the routine asks for. `nil` when it does not have the exercise, has it twice, or
        /// the workout was cut short.
        public let plannedSets: Int?
        public var suggestion: ProgressionAdvisor.Suggestion { advice.suggestion }
        /// The user chose to take this workout easier.
        public let isLighter: Bool
        /// Whether the advice wins over an exact rep target.
        public var comesFirst: Bool { isLighter || advice.isTyped }
        /// Whether each set keeps to its own weight, whatever was logged above it.
        public var hasOwnWeights: Bool { advice.hasOwnWeights }
        fileprivate let advice: Advice
        /// Working sets of the same exercise earlier in the workout, which continue one count.
        fileprivate let setsBefore: Int
        fileprivate let unit: WeightUnit
        fileprivate let step: Double

        /// Whether "Did that feel steady?" applies now: every working set is ticked and reached the top.
        @MainActor
        public func asksIfSteady(_ exercise: WorkoutExercise) -> Bool {
            let working = exercise.orderedSets.filter(ProgressionReader.isWorking)
            guard !isLighter, let target, !working.isEmpty, working.allSatisfy({ $0.isCompleted && $0.reps != nil }) else { return false }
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
            let index = above.count { AdvisedWeight.isWorking($0.kind) }
            let (weight, reps) = advice.numbers(forSet: index, after: setsBefore)
            guard !hasOwnWeights else { return (weight, reps) }
            return (AdvisedWeight.value(above: above, advice: weight, isLighter: isLighter), reps)
        }
    }

    /// What a set starts with. `nil` where nothing is known.
    public struct SetNumbers: Hashable, Sendable {
        public var weightKilograms: Double?
        public var reps: Int?
    }

    /// Advice for the working sets of one exercise.
    fileprivate struct Advice: Hashable, Sendable {
        var suggestion: ProgressionAdvisor.Suggestion
        /// For each set, where they don't all follow `suggestion`.
        var sets: [SetNumbers] = []
        /// The user gave the routine's sets these numbers.
        var isTyped = false

        var hasOwnWeights: Bool { Set(sets.map(\.weightKilograms)).count > 1 }

        /// - Parameter setsBefore: Working sets of the same exercise earlier on, which `suggestion` counts too.
        func numbers(forSet index: Int, after setsBefore: Int) -> (weightKilograms: Double?, reps: Int?) {
            guard let last = sets.last else {
                return (suggestion.weightKilograms, suggestion.reps(forSet: setsBefore + index))
            }
            let set = sets.indices.contains(index) ? sets[index] : last
            return (set.weightKilograms, set.reps)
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
    /// or does not count reps, or its sets aim for different ranges, such as a pyramid. Numbers the user gave the
    /// routine's sets are always passed on.
    public func reading(
        for exercise: WorkoutExercise, definition: ExerciseDefinition, now: Date = .now
    ) throws -> Reading? {
        guard let workout = exercise.workout, let routineID = workout.routineID, Self.countsReps(definition) else { return nil }
        let id = exercise.exerciseID
        let target = Self.target(Self.range(exercise.orderedSets.filter(Self.isWorking)), definition)
        let adjustment = try context.adjustments(for: [workout.id]).last
        let isLighter = adjustment?.isLighter == true
        let routine = try routine(routineID)
        let planned = routine?.orderedExercises.filter { $0.exerciseID == id } ?? []
        let plannedSets = planned.flatMap(\.orderedSets).filter { AdvisedWeight.isWorking($0.kind) }
        // Numbers given after the workout was started are for the next one.
        let typed = try routine.map(context.pendingStarts)?.filter { $0.value.chosenAt <= workout.startedAt } ?? [:]
        let setsBefore = workout.orderedExercises.prefix { $0 !== exercise }.filter { $0.exerciseID == id }
            .flatMap(\.orderedSets).count(where: Self.isWorking)
        let count = exercise.orderedSets.count(where: Self.isWorking)

        guard var advice = try advice(
            for: target, exerciseID: id, definition: definition, count: count, setsBefore: setsBefore,
            weights: try plannedWeights(plannedSets),
            typed: plannedSets.dropFirst(setsBefore).map { typed[$0.id] }, isLighter: isLighter,
            before: workout.startedAt, now: now)
        else { return nil }
        if advice.suggestion.reason == .findStartingWeight, Self.savedWeight(planned) != nil {
            advice.suggestion.reason = .startWithSavedWeight
        }
        // A workout started before the plan was rewritten asks for what the old one did.
        let rewritten = try PlanStore(context: context).plan(containing: routineID).map(rewrittenAt) ?? .distantPast
        let isPlanKnown = planned.count == 1 && adjustment?.wasShortened != true && workout.startedAt >= rewritten
        return Reading(
            target: target, plannedSets: isPlanKnown ? Self.workingCount(planned) : nil, isLighter: isLighter,
            advice: advice, setsBefore: setsBefore, unit: steps.unit, step: steps.step(for: definition.equipment))
    }

    /// - Parameters:
    ///   - count: How many working sets there are.
    ///   - weights: What the routine's sets were meant to be done with, as far as the user ever said.
    ///   - typed: Numbers the user gave the sets for this workout.
    private func advice(
        for target: ProgressionAdvisor.Target?, exerciseID: String, definition: ExerciseDefinition, count: Int,
        setsBefore: Int, weights: [Double?], typed: [RoutineSetStart?], isLighter: Bool, ranges: [ClosedRange<Int>]? = nil,
        before date: Date, now: Date
    ) throws -> Advice? {
        let advisor = ProgressionAdvisor(unit: steps.unit, step: steps.step(for: definition.equipment))
        func suggestion(_ target: ProgressionAdvisor.Target, _ sessions: [ProgressionAdvisor.Session]) -> ProgressionAdvisor.Suggestion? {
            isLighter ? advisor.lighterSuggestion(for: target, sessions: sessions, now: now)
                : advisor.suggestion(for: target, sessions: sessions, now: now)
        }

        var advice: Advice?
        if let target, raisesTargets || isLighter {
            let sessions = try sessions(of: exerciseID, for: target, ranges: ranges, before: date)
            advice = suggestion(target, sessions).map { Advice(suggestion: $0) }
            if advice != nil, Self.areUneven(weights), !sessions.isEmpty {
                // Sets meant for different weights say nothing about each other, so each goes by its own history.
                var sets: [SetNumbers] = []
                for index in setsBefore..<(setsBefore + count) {
                    let own = sessions.compactMap { session in
                        guard session.sets.indices.contains(index) else { return nil as ProgressionAdvisor.Session? }
                        var session = session
                        (session.sets, session.plannedSets) = ([session.sets[index]], nil)
                        return session
                    }
                    guard !own.isEmpty, let next = suggestion(target, own) else { break }
                    sets.append(SetNumbers(weightKilograms: next.weightKilograms, reps: next.reps))
                }
                advice?.sets = sets
                if advice?.hasOwnWeights == true, !isLighter { advice?.suggestion.reason = .eachSetAlone }
            }
        }
        guard typed.contains(where: { $0 != nil }) else { return advice }

        let sets = typed.prefix(count).enumerated().map { index, typed in
            let usual = advice?.numbers(forSet: index, after: setsBefore)
            var numbers = SetNumbers(
                weightKilograms: typed?.weightKilograms ?? usual?.weightKilograms, reps: typed?.reps ?? usual?.reps)
            if isLighter, let target, let reps = numbers.reps {
                let today = ProgressionAdvisor.Session(date: now, sets: [.init(weightKilograms: numbers.weightKilograms, reps: reps)])
                let easier = suggestion(target, [today])
                numbers = SetNumbers(weightKilograms: easier?.weightKilograms, reps: easier?.reps)
            }
            return numbers
        }
        return Advice(
            suggestion: .init(
                weightKilograms: sets.first?.weightKilograms, reps: sets.first?.reps ?? 1,
                reason: isLighter ? .lighterDay : .startsAsTyped),
            sets: sets, isTyped: true)
    }

    // MARK: - Routines

    /// Gives the sets of a routine the numbers a workout started now would show, for looking at and editing them.
    /// - Parameter routine: The stored routine the draft was made from.
    public func fillIn(
        _ draft: inout RoutineDraft, from routine: Routine?, now: Date = .now,
        definition: (String) -> ExerciseDefinition?
    ) throws {
        let typed = try routine.map(context.pendingStarts) ?? [:]
        for exercise in draft.exercises {
            guard let definition = definition(exercise.exerciseID), Self.countsReps(definition) else { continue }
            var exercise = exercise
            let numbers = try numbers(for: exercise, in: draft, definition: definition, typed: typed, now: now)
            for (index, numbers) in numbers.enumerated() {
                (exercise.sets[index].startWeightKilograms, exercise.sets[index].startReps) = (numbers.weightKilograms, numbers.reps)
            }
            draft.update(exercise)
        }
    }

    /// The numbers a workout would show for each set, in the order the workout screen looks for them.
    /// - Parameter typed: What the user gave the sets, by the ID of the set.
    func numbers(
        for exercise: RoutineDraft.Exercise, in draft: RoutineDraft, definition: ExerciseDefinition,
        typed: [UUID: RoutineSetStart], now: Date
    ) throws -> [SetNumbers] {
        let same = draft.exercises.filter { $0.exerciseID == exercise.exerciseID }
        func working(_ exercise: RoutineDraft.Exercise) -> [RoutineDraft.ExerciseSet] {
            exercise.sets.filter { AdvisedWeight.isWorking($0.kind) }
        }
        func range(_ exercise: RoutineDraft.Exercise) -> ClosedRange<Int>? {
            Self.range(working(exercise).map { ($0.repsLower, $0.repsUpper) })
        }
        // The draft's ranges count instead of the stored ones, which it may have changed.
        let ids = Set(draft.exercises.map(\.id))
        let ranges = try storedRanges(of: exercise.exerciseID) { !ids.contains($0) } + same.compactMap(range)
        let setsBefore = same.prefix { $0.id != exercise.id }.reduce(0) { $0 + working($1).count }
        let sets = working(exercise)
        let advice = try advice(
            for: Self.target(range(exercise), definition), exerciseID: exercise.exerciseID, definition: definition,
            count: sets.count, setsBefore: setsBefore,
            weights: try plannedWeights(same.flatMap(working).map { ($0.id, $0.weightKilograms) }),
            typed: sets.map { typed[$0.id] }, isLighter: false, ranges: ranges, before: now, now: now)

        let previous = try WorkoutHistory(context: context).previousSets(for: exercise.exerciseID)
        let matches = WorkoutSnapshot.match(exercise.sets.map(\.kind), with: previous.map { ($0.kind, $0.watchValues) })
        var above: Double?
        var index = 0
        return zip(exercise.sets, matches).map { set, match in
            let isWarmUp = set.kind == .warmUp
            let isDone = previous.contains { ($0.kind == .warmUp) == isWarmUp && $0.weightKilograms != nil }
            var advised: (weightKilograms: Double?, reps: Int?) = (nil, nil)
            if AdvisedWeight.isWorking(set.kind) {
                if let advice { advised = advice.numbers(forSet: index, after: setsBefore) }
                index += 1
            } else {
                advised = (typed[set.id]?.weightKilograms, nil)
            }
            let saved = isDone ? nil : set.weightKilograms
            let weight = advice?.isTyped == true ? advised.weightKilograms ?? saved : saved ?? advised.weightKilograms
            let (lower, upper) = set.orderedReps
            let reps = if lower != nil, lower == upper, advice?.isTyped != true || advised.reps == nil {
                max(lower ?? 0, advised.reps ?? 0)
            } else {
                advised.reps ?? (match == nil ? lower : match?.reps)
            }
            if !isWarmUp, let saved { above = saved }
            return SetNumbers(weightKilograms: weight ?? (match == nil ? above : match?.weightKilograms), reps: reps)
        }
    }

    /// What the user last said a routine's sets are done with, used up or not. An uneven answer means that
    /// the sets belong to different weights.
    private func plannedWeights(_ sets: [RoutineSet]) throws -> [Double?] {
        try plannedWeights(sets.map { ($0.id, $0.weightKilograms) })
    }

    private func plannedWeights(_ sets: [(id: UUID, saved: Double?)]) throws -> [Double?] {
        let starts = Dictionary(
            try context.starts(ofSets: sets.map(\.id)).map { ($0.setID, $0) }, uniquingKeysWith: { $1 })
        return sets.map { starts[$0.id].map(\.weightKilograms) ?? $0.saved }
    }

    private static func areUneven(_ weights: [Double?]) -> Bool {
        let known = weights.compactMap { $0 }
        guard known.count == weights.count, let least = known.min(), let most = known.max() else { return false }
        return most - least > 0.05
    }

    private func storedRanges(of exerciseID: String, where isWanted: (UUID) -> Bool = { _ in true }) throws -> [ClosedRange<Int>] {
        try context.fetch(FetchDescriptor<RoutineExercise>(predicate: #Predicate { $0.exerciseID == exerciseID }))
            .filter { isWanted($0.id) }
            .compactMap { Self.range($0.orderedSets.filter { AdvisedWeight.isWorking($0.kind) }) }
    }

    // MARK: - History

    /// The exercise's history as seen from a rep range.
    private func sessions(
        of exerciseID: String, for target: ProgressionAdvisor.Target, ranges: [ClosedRange<Int>]?, before date: Date
    ) throws -> [ProgressionAdvisor.Session] {
        var sessions = try sessions(of: exerciseID, before: date)
        // A heavy day and a light day are judged apart. The other one still counts as training, so it is
        // passed on as a light day. Until this range has been done once, the other is all there is to go on.
        let range = target.repsLower...target.repsUpper
        guard sessions.contains(where: { $0.targetReps == range && !$0.isLighter }) else { return sessions }
        let others = Set(try ranges ?? storedRanges(of: exerciseID)).subtracting([range])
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

    static func countsReps(_ definition: ExerciseDefinition) -> Bool {
        definition.tracking == .weightAndReps || definition.tracking == .bodyweightReps
    }

    private static func target(
        _ range: ClosedRange<Int>?, _ definition: ExerciseDefinition
    ) -> ProgressionAdvisor.Target? {
        guard let range, countsReps(definition) else { return nil }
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
