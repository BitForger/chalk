import Foundation
import SwiftData

/// How a workout has been adjusted.
public struct SessionAdjustment: Hashable, Sendable {
    public var isLighter: Bool
    public var minutes: Int?
    /// Whether the time limit took sets out.
    public var wasShortened: Bool

    public init(isLighter: Bool, minutes: Int? = nil, wasShortened: Bool = false) {
        self.isLighter = isLighter
        self.minutes = minutes
        self.wasShortened = wasShortened
    }
}

extension WorkoutSessionStore {
    /// `nil` when the workout is as planned.
    public func adjustment(of workout: Workout) throws -> SessionAdjustment? {
        guard !workout.wasDeleted else { return nil }
        return try context.adjustments(for: [workout.id]).last.map {
            SessionAdjustment(isLighter: $0.isLighter, minutes: $0.minutes, wasShortened: $0.wasShortened)
        }
    }

    /// Makes the active workout lighter, shorter or both. Each call starts again from the workout as it was
    /// planned, so `adjust(isLighter: false, minutes: nil)` puts everything back.
    /// - Parameter focus: muscles to keep first when time is short. `nil` takes them from the workout's plan.
    public func adjust(isLighter: Bool, minutes: Int?, focus: Set<PlanMuscle>? = nil) throws {
        let workout = try current()
        // Everything that can fail comes first, so that a failure leaves the workout untouched.
        let records = try context.adjustments(for: [workout.id])
        let isAdjusting = isLighter || minutes != nil
        guard isAdjusting || !records.isEmpty else { return }
        let focus = try focus ?? plannedFocus(of: workout)
        let template = try routineValues(of: workout)

        let current = workout.orderedExercises.map(ChalkBackup.WorkoutExerciseRecord.init)
        var removed = try records.last?.removedData.map(RemovedWork.init(data:)) ?? RemovedWork()
        let original = removed.restored(to: current)
        if removed.originalSetIDs.isEmpty {
            removed.originalSetIDs = Set(original.flatMap(\.sets).map(\.id))
        }
        let planned = try original.map { exercise in
            let filledIn = try filledInSets(of: exercise, in: workout, template: template[exercise.exerciseID] ?? [])
            return SessionAdjuster.PlannedExercise(
                id: exercise.id, exerciseID: exercise.exerciseID, supersetID: exercise.supersetID,
                sets: exercise.sets.map { set in
                    SessionAdjuster.PlannedSet(
                        id: set.id, kind: SetKind(rawValue: set.kindRaw) ?? .working,
                        isTouched: !removed.originalSetIDs.contains(set.id) || filledIn.contains(set.id))
                })
        }
        let cut = SessionAdjuster.cut(planned, isLighter: isLighter, minutes: minutes, focus: focus)

        removed.exercises = []
        removed.sets = []
        for (index, exercise) in original.enumerated() {
            if cut.exerciseIDs.contains(exercise.id) {
                removed.exercises.append(.init(record: exercise, after: original[..<index].map(\.id)))
                continue
            }
            for (setIndex, set) in exercise.sets.enumerated() where cut.setIDs.contains(set.id) {
                removed.sets.append(.init(exerciseID: exercise.id, record: set, after: exercise.sets[..<setIndex].map(\.id)))
            }
        }
        let data = isAdjusting ? try removed.encoded() : nil

        planChanges += 1
        try commit {
            apply(original, without: cut, to: workout)
            if isAdjusting {
                let record = records.last ?? WorkoutAdjustment(workoutID: workout.id)
                if records.isEmpty { context.insert(record) }
                record.isLighter = isLighter
                record.minutes = minutes
                record.wasShortened = cut.isShortened
                record.removedData = data
                records.dropLast().forEach(context.delete)
            } else {
                records.forEach(context.delete)
            }
        } then: {
            notifyChange(of: workout)
        }
    }

    /// Makes the workout hold `original` minus the cut: adds what is missing, under the same IDs,
    /// deletes what is cut, and numbers the rest.
    func apply(
        _ original: [ChalkBackup.WorkoutExerciseRecord], without cut: SessionAdjuster.Cut, to workout: Workout
    ) {
        let exercises = Dictionary(workout.orderedExercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var position = 0
        for record in original {
            let existing = exercises[record.id]
            if cut.exerciseIDs.contains(record.id) {
                if let existing {
                    workout.exercises?.removeAll { $0 === existing }
                    context.delete(existing)
                }
                continue
            }
            var kept = record
            kept.sets = record.sets.filter { !cut.setIDs.contains($0.id) }
            let exercise: WorkoutExercise
            if let existing {
                exercise = existing
                let sets = Dictionary(existing.orderedSets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                for (id, set) in sets where cut.setIDs.contains(id) {
                    existing.sets?.removeAll { $0 === set }
                    context.delete(set)
                }
                for (index, source) in kept.sets.enumerated() {
                    if let set = sets[source.id] {
                        if set.sortIndex != index { set.sortIndex = index }
                    } else {
                        let set = source.model()
                        set.sortIndex = index
                        existing.append(set)
                    }
                }
            } else {
                for index in kept.sets.indices { kept.sets[index].sortIndex = index }
                exercise = kept.model()
                workout.append(exercise)
            }
            if exercise.sortIndex != position { exercise.sortIndex = position }
            position += 1
        }
    }

    /// Keeps what was taken out of a swapped exercise in step with the swap.
    /// - Parameters:
    ///   - copies: the new ID of each set that moved to the replacement, by its old one.
    func moveRemovedSets(
        of exerciseID: UUID, to replacementID: UUID, copies: [UUID: UUID], tracking: TrackingStyle,
        in adjustments: [WorkoutAdjustment]
    ) {
        for adjustment in adjustments {
            guard let data = adjustment.removedData, var removed = try? RemovedWork(data: data) else { continue }
            for index in removed.sets.indices where removed.sets[index].exerciseID == exerciseID {
                var set = removed.sets[index]
                set.exerciseID = replacementID
                if replacementID != exerciseID { set.after = set.after.compactMap { copies[$0] } }
                set.record.weightKilograms = nil
                set.record.reps = nil
                set.record.rpe = nil
                if tracking != .duration && tracking != .distanceAndDuration { set.record.durationSeconds = nil }
                if tracking != .distanceAndDuration { set.record.distanceMeters = nil }
                removed.sets[index] = set
            }
            // The copies stand for planned sets, so they can be taken out like them.
            for (old, new) in copies where removed.originalSetIDs.contains(old) { removed.originalSetIDs.insert(new) }
            adjustment.removedData = (try? removed.encoded()) ?? data
        }
    }

    private func plannedFocus(of workout: Workout) throws -> Set<PlanMuscle> {
        guard let routineID = workout.routineID else { return [] }
        return try PlanStore(context: context).plan(containing: routineID)?.request?.focus.muscles ?? []
    }

    /// What starting the routine may put in its sets, by exercise ID.
    private func routineValues(of workout: Workout) throws -> [String: [(kindRaw: String, values: WatchSetValues)]] {
        guard let id = workout.routineID else { return [:] }
        var descriptor = FetchDescriptor<Routine>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let routine = try context.fetch(descriptor).first else { return [:] }
        let typed = try context.pendingStarts(of: routine)
        return Dictionary(
            routine.orderedExercises.map { exercise in
                (exercise.exerciseID, exercise.orderedSets.map { set in
                    (set.kindRaw, WatchSetValues(
                        weightKilograms: typed[set.id]?.weightKilograms ?? set.weightKilograms,
                        durationSeconds: set.durationSeconds, distanceMeters: set.distanceMeters))
                })
            }, uniquingKeysWith: { $0 + $1 })
    }

    /// The sets the user has ticked or typed something into. Values that starting the workout filled in are
    /// not theirs: targets from the routine, or, for a repeated workout, what was done that time.
    private func filledInSets(
        of exercise: ChalkBackup.WorkoutExerciseRecord, in workout: Workout,
        template: [(kindRaw: String, values: WatchSetValues)]
    ) throws -> Set<UUID> {
        func values(_ set: ChalkBackup.WorkoutSetRecord) -> WatchSetValues {
            WatchSetValues(
                weightKilograms: set.weightKilograms, reps: set.reps,
                durationSeconds: set.durationSeconds, distanceMeters: set.distanceMeters)
        }
        let empty = WatchSetValues(weightKilograms: nil, reps: nil, durationSeconds: nil, distanceMeters: nil)
        // A repeated workout has something in every set. One typed into by hand rarely does.
        let looksRepeated = exercise.sets.allSatisfy {
            $0.reps != nil || $0.durationSeconds != nil || $0.distanceMeters != nil
        }
        var earlier: [[WorkoutSet]] = []
        if looksRepeated {
            earlier = try WorkoutHistory(context: context)
                .entries(for: exercise.exerciseID, before: workout.startedAt)
                .filter { $0.workout?.title == workout.title && $0.workout?.routineID == workout.routineID }
                .map(\.orderedSets)
        }
        let filledIn = exercise.sets.enumerated().filter { index, set in
            if set.completedAt != nil || set.rpe != nil { return true }
            if values(set) == empty { return false }
            let isTarget = template.contains { $0.kindRaw == set.kindRaw && $0.values == values(set) }
            let isRepeat = earlier.contains {
                $0.indices.contains(index) && $0[index].kindRaw == set.kindRaw && $0[index].watchValues == values(set)
            }
            return !isTarget && !isRepeat
        }
        return Set(filledIn.map(\.element.id))
    }
}
