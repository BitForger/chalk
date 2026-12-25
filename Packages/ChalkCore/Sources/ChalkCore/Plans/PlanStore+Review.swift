import Foundation
import SwiftData

/// A plan's routines changed between showing something and saving it.
public struct PlanChangedError: LocalizedError {
    public var errorDescription: String? {
        String(localized: "This plan changed in the meantime, so nothing was saved. Try again.", bundle: .module)
    }
}

/// A lift that is heavier now than when counting started, in sets of the same rep range.
public struct PlanLiftGain: Hashable, Identifiable, Sendable {
    public var exerciseID: String
    /// The name it was last logged under.
    public var name: String
    public var fromKilograms: Double
    public var toKilograms: Double
    public var id: String { exerciseID }
}

/// One workout's work on an exercise, within one rep range.
struct PlanSession: Hashable, Sendable {
    /// The heaviest weight that reached the range, or 0 without weight.
    var weightKilograms: Double
    /// Reps done at that weight, over all sets.
    var reps: Int

    /// Enough sessions to tell standing still from a slow week.
    static let sessionsToStall = 6

    func beats(_ other: PlanSession) -> Bool {
        if abs(weightKilograms - other.weightKilograms) > 0.01 { return weightKilograms > other.weightKilograms }
        return reps > other.reps
    }

    /// Whether none of the last five did better than the one before them.
    static func isStalled(newestFirst sessions: [PlanSession]) -> Bool {
        guard sessions.count >= sessionsToStall else { return false }
        let window = sessions.prefix(sessionsToStall)
        guard let baseline = window.last else { return false }
        return window.dropLast().allSatisfy { !$0.beats(baseline) }
    }
}

extension PlanStore {
    /// How long the plan has been followed, and whether it is time to offer a review.
    public func milestone(
        of plan: TrainingPlan, now: Date = .now, calendar: Calendar = .current
    ) throws -> PlanMilestone {
        PlanMilestone(
            dayCount: try routines(of: plan).count, workoutDates: try workouts(of: plan).map(\.startedAt),
            lastReview: try lastReview(of: plan), now: now, calendar: calendar)
    }

    /// The plan's days as they are now, to be edited as values.
    public func drafts(of plan: TrainingPlan) throws -> [RoutineDraft] {
        try routines(of: plan).map(RoutineDraft.init)
    }

    /// What freshening the plan would swap. Main lifts stay, stalled or not.
    /// - Parameters:
    ///   - avoiding: Exercises not to suggest.
    ///   - definition: Looks up an exercise.
    public func freshening(
        of plan: TrainingPlan, avoiding: Set<String>, definition: (String) -> ExerciseDefinition?
    ) throws -> PlanRefresher.Result {
        let mainLifts = Set(PlanExercise.bundled.filter(\.isMainLift).map(\.id))
        return PlanRefresher().refreshed(
            try drafts(of: plan), request: plan.request, avoiding: avoiding,
            recent: try recentExerciseIDs(), stalled: try stalledExerciseIDs(in: plan).subtracting(mainLifts),
            definition: definition)
    }

    /// Exercises done lately, in any workout, newest first.
    public func recentExerciseIDs(workouts limit: Int = 60) throws -> [String] {
        var seen: Set<String> = []
        return try WorkoutHistory(context: context).finished(limit: limit)
            .flatMap(\.orderedExercises)
            .filter { $0.orderedSets.contains(where: \.isCompleted) }
            .map(\.exerciseID)
            .filter { seen.insert($0).inserted }
    }

    /// Exercises that have stood still in the plan's workouts for the last six times, in every rep range done
    /// that often.
    public func stalledExerciseIDs(in plan: TrainingPlan) throws -> Set<String> {
        var verdicts: [String: Bool] = [:]
        for (key, entry) in try sessions(in: try workouts(of: plan))
        where entry.sessions.count >= PlanSession.sessionsToStall {
            let isStalled = PlanSession.isStalled(newestFirst: entry.sessions)
            verdicts[key.exerciseID] = (verdicts[key.exerciseID] ?? true) && isStalled
        }
        return Set(verdicts.filter(\.value).keys)
    }

    /// Lifts that went up, biggest share first. Each compares the first and the latest time within one rep
    /// range, so a change of range never passes for progress.
    /// - Parameter workouts: How many of the plan's newest workouts to look at, as counted by `milestone`.
    public func liftsUp(in plan: TrainingPlan, workouts count: Int, limit: Int = 3) throws -> [PlanLiftGain] {
        let recent = Array(try workouts(of: plan).prefix(max(0, count)))
        let gains = try sessions(in: recent).compactMap { key, entry -> PlanLiftGain? in
            guard let latest = entry.sessions.first, let first = entry.sessions.last,
                  first.weightKilograms > 0, latest.weightKilograms - first.weightKilograms > 0.01 else { return nil }
            return PlanLiftGain(
                exerciseID: key.exerciseID, name: entry.name,
                fromKilograms: first.weightKilograms, toKilograms: latest.weightKilograms)
        }
        var seen: Set<String> = []
        return Array(gains
            .sorted {
                let first = $0.toKilograms / $0.fromKilograms, second = $1.toKilograms / $1.fromKilograms
                return first != second ? first > second : $0.name < $1.name
            }
            .filter { seen.insert($0.exerciseID).inserted }
            .prefix(limit))
    }

    // MARK: - History

    private struct LiftKey: Hashable {
        var exerciseID: String
        var repsLower: Int
        var repsUpper: Int
    }

    /// Finished workouts from the plan's days, newest first.
    private func workouts(of plan: TrainingPlan) throws -> [Workout] {
        guard !plan.wasDeleted else { return [] }
        var found: [Workout] = []
        for routineID in plan.routineIDs {
            let id: UUID? = routineID
            found += try context.fetch(FetchDescriptor<Workout>(
                predicate: #Predicate { $0.routineID == id && $0.endedAt != nil }))
        }
        return found.sorted { $0.startedAt > $1.startedAt }
    }

    /// What was done of each exercise in each rep range, newest first. Days made lighter or shorter say
    /// nothing about progress and are left out.
    private func sessions(
        in workouts: [Workout]
    ) throws -> [LiftKey: (name: String, sessions: [PlanSession])] {
        let adjusted = Set(try context.adjustments(for: workouts.map(\.id))
            .filter { $0.isLighter || $0.wasShortened }.map(\.workoutID))
        var result: [LiftKey: (name: String, sessions: [PlanSession])] = [:]
        for workout in workouts where !adjusted.contains(workout.id) {
            var sets: [LiftKey: (name: String, sets: [(weight: Double, reps: Int)])] = [:]
            for exercise in workout.orderedExercises {
                for set in exercise.orderedSets where set.isCompleted && ProgressionReader.isWorking(set) {
                    guard let reps = set.reps, let lower = set.targetRepsLower, let upper = set.targetRepsUpper,
                          reps >= lower else { continue }
                    let key = LiftKey(exerciseID: exercise.exerciseID, repsLower: lower, repsUpper: upper)
                    sets[key, default: (exercise.exerciseName, [])].sets.append((set.weightKilograms ?? 0, reps))
                }
            }
            for (key, done) in sets {
                let weight = done.sets.map(\.weight).max() ?? 0
                let reps = done.sets.filter { $0.weight >= weight - 0.01 }.reduce(0) { $0 + $1.reps }
                result[key, default: (done.name, [])].sessions.append(
                    PlanSession(weightKilograms: weight, reps: reps))
            }
        }
        return result
    }
}
