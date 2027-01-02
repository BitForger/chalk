import Foundation

/// A routine being edited, as plain values. Nothing reaches the database until `RoutineStore.save`,
/// so another feature's save can never store a half-finished edit.
public struct RoutineDraft: Hashable, Codable, Sendable {
    public var name = ""
    public var notes = ""
    /// What the routine is for, when the user has chosen. `nil` leaves a stored goal as it is.
    public var goal: PlanGoal?
    public private(set) var exercises: [Exercise] = []

    public struct Exercise: Identifiable, Hashable, Codable, Sendable {
        public let id: UUID
        public let exerciseID: String
        public var name: String
        public var supersetID: UUID?
        public var notes = ""
        public var sets: [ExerciseSet] = []
        /// Which numbers to edit when the exercise itself has been deleted.
        /// Decided once, so clearing a field while typing does not swap it for another.
        public fileprivate(set) var fallbackTracking = TrackingStyle.weightAndReps
    }

    public struct RepRange: Hashable, Sendable {
        public var lower: Int?
        public var upper: Int?

        public init(lower: Int? = nil, upper: Int? = nil) {
            self.lower = lower
            self.upper = upper
        }

        /// `nil` when there is no number at all.
        public var ordered: ClosedRange<Int>? {
            guard let first = lower ?? upper, let second = upper ?? lower else { return nil }
            return min(first, second)...max(first, second)
        }
    }

    public struct ExerciseSet: Identifiable, Hashable, Codable, Sendable {
        public var id = UUID()
        public var kind = SetKind.working
        /// The weight saved in the routine, for an exercise that was never done. `startWeightKilograms` is the one to show.
        public var weightKilograms: Double?
        /// What the next workout starts with. `nil` until `ProgressionReader.fillIn` was asked, and where nothing is known.
        public var startReps: Int?
        public var startWeightKilograms: Double?
        public var repsLower: Int?
        public var repsUpper: Int?
        public var durationSeconds: Double?
        public var distanceMeters: Double?

        public init() {}
    }

    public init() {}

    /// A routine needs a name and something to do.
    public var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !exercises.isEmpty
    }

    // MARK: Exercises

    /// Adds an exercise with one set, which aims for the given reps or is empty.
    public mutating func add(_ definition: ExerciseDefinition, reps: ClosedRange<Int>? = nil) {
        var exercise = Exercise(id: UUID(), exerciseID: definition.id, name: definition.name)
        exercise.sets = [ExerciseSet()]
        if let reps { exercise.aim(for: reps) }
        exercise.fallbackTracking = definition.tracking
        exercises.append(exercise)
    }

    public mutating func update(_ exercise: Exercise) {
        guard let index = exercises.firstIndex(where: { $0.id == exercise.id }) else { return }
        exercises[index] = exercise
    }

    public mutating func remove(_ id: Exercise.ID) {
        exercises.removeAll { $0.id == id }
        repairSupersets()
    }

    /// Puts the exercises in the given order. The list must hold the same exercises.
    public mutating func reorder(_ ordered: [Exercise.ID]) {
        guard ordered.count == exercises.count else { return }
        let sorted = ordered.compactMap { id in exercises.first { $0.id == id } }
        guard Set(sorted.map(\.id)).count == exercises.count else { return }
        exercises = sorted
        repairSupersets()
    }

    // MARK: Supersets

    public func exercise(after id: Exercise.ID) -> Exercise? {
        guard let index = exercises.firstIndex(where: { $0.id == id }) else { return nil }
        return exercises.indices.contains(index + 1) ? exercises[index + 1] : nil
    }

    /// Joins an exercise and the one below it, together with any supersets they are already in.
    public mutating func supersetWithNext(_ id: Exercise.ID) {
        guard let index = exercises.firstIndex(where: { $0.id == id }), exercises.indices.contains(index + 1)
        else { return }
        let next = exercises[index + 1].supersetID
        let shared = exercises[index].supersetID ?? next ?? UUID()
        exercises[index].supersetID = shared
        exercises[index + 1].supersetID = shared
        if let next {
            for other in exercises.indices where exercises[other].supersetID == next {
                exercises[other].supersetID = shared
            }
        }
    }

    public mutating func removeFromSuperset(_ id: Exercise.ID) {
        guard let index = exercises.firstIndex(where: { $0.id == id }) else { return }
        exercises[index].supersetID = nil
        repairSupersets()
    }

    /// Counts supersets from the top, starting at 1.
    public func supersetNumber(of exercise: Exercise) -> Int? {
        guard let id = exercise.supersetID else { return nil }
        var seen: [UUID] = []
        for other in exercises.compactMap(\.supersetID) where !seen.contains(other) { seen.append(other) }
        return seen.firstIndex(of: id).map { $0 + 1 }
    }

    /// Only neighbours form a superset, so groups split by a move or removal become separate or end.
    private mutating func repairSupersets() {
        var used: Set<UUID> = []
        var start = 0
        while start < exercises.count {
            guard let id = exercises[start].supersetID else { start += 1; continue }
            let end = exercises[start...].firstIndex { $0.supersetID != id } ?? exercises.count
            let isNew = used.insert(id).inserted
            let repaired = end - start < 2 ? nil : isNew ? id : UUID()
            for index in start..<end { exercises[index].supersetID = repaired }
            start = end
        }
    }
}

extension RoutineDraft.Exercise {
    /// Gives every working set the same rep range. Warm-ups and drop sets keep theirs.
    public mutating func aim(for reps: ClosedRange<Int>) {
        for index in sets.indices where AdvisedWeight.isWorking(sets[index].kind) {
            sets[index].repsLower = reps.lowerBound
            sets[index].repsUpper = reps.upperBound
        }
    }

    /// The reps every working set aims for, as typed, so perhaps the wrong way round. Empty when the sets have no
    /// target or one each. Setting it changes what the sets aim for, never the numbers they start with.
    public var repRange: RoutineDraft.RepRange {
        get {
            let working = sets.filter { AdvisedWeight.isWorking($0.kind) }.map { RoutineDraft.RepRange(lower: $0.repsLower, upper: $0.repsUpper) }
            guard let first = working.first, working.allSatisfy({ $0 == first }) else { return .init() }
            return first
        }
        set {
            for index in sets.indices where AdvisedWeight.isWorking(sets[index].kind) {
                (sets[index].repsLower, sets[index].repsUpper) = (newValue.lower, newValue.upper)
            }
        }
    }

    /// Gives a set the reps to start with. They are also its target where no range covers it.
    public mutating func start(_ id: RoutineDraft.ExerciseSet.ID, withReps reps: Int?) {
        guard let index = sets.firstIndex(where: { $0.id == id }) else { return }
        let isCovered = AdvisedWeight.isWorking(sets[index].kind) && repRange != .init()
        sets[index].startReps = reps
        if !isCovered { (sets[index].repsLower, sets[index].repsUpper) = (reps, reps) }
    }

    /// Sets done with one weight but different reps, such as 12, 10 and 8, all aim for that range from now on.
    /// With a target each, they could never move on.
    fileprivate mutating func joinTargets() {
        let working = sets.filter { AdvisedWeight.isWorking($0.kind) }
        guard Set(working.map(\.weightKilograms)).count == 1 else { return }
        // A range the user had aimed for is better than one worked out from a set that fell short of it.
        if let aimed = working.first(where: \.hasRange)?.orderedReps, let least = aimed.lower, let most = aimed.upper {
            return aim(for: least...most)
        }
        let lower = working.compactMap(\.orderedReps.lower), upper = working.compactMap(\.orderedReps.upper)
        guard lower.count == working.count,
              let least = lower.min(), let most = upper.max(), least < most else { return }
        aim(for: least...most)
    }

    /// Adds a set with the values of the last one.
    public mutating func addSet() {
        var set = sets.last ?? RoutineDraft.ExerciseSet()
        set.id = UUID()
        if set.kind != .warmUp { set.kind = .working }
        sets.append(set)
    }

    fileprivate var trackingFromSets: TrackingStyle {
        if sets.contains(where: { $0.distanceMeters != nil }) { return .distanceAndDuration }
        if sets.contains(where: { $0.durationSeconds != nil }) { return .duration }
        return .weightAndReps
    }
}

extension RoutineDraft.ExerciseSet {
    /// The lower and upper target in the right order. Both are the same for a plain count.
    public var orderedReps: (lower: Int?, upper: Int?) {
        let range = RoutineDraft.RepRange(lower: repsLower, upper: repsUpper).ordered
        return (range?.lowerBound, range?.upperBound)
    }
}

// MARK: - Reading models

extension RoutineDraft {
    @MainActor
    public init(_ routine: Routine) {
        name = routine.name
        notes = routine.notes
        exercises = routine.orderedExercises.map { source in
            var exercise = Exercise(id: source.id, exerciseID: source.exerciseID, name: source.exerciseName)
            exercise.supersetID = source.supersetID
            exercise.notes = source.notes
            exercise.sets = source.orderedSets.map(ExerciseSet.init)
            exercise.fallbackTracking = exercise.trackingFromSets
            return exercise
        }
    }

    /// A routine to do the same workout again. Sets that were not ticked off are left out.
    @MainActor
    public init(_ workout: Workout) {
        name = workout.title
        notes = workout.notes
        exercises = workout.orderedExercises.compactMap { source in
            let completed = source.orderedSets.filter(\.isCompleted)
            guard !completed.isEmpty else { return nil }
            var exercise = Exercise(id: UUID(), exerciseID: source.exerciseID, name: source.exerciseName)
            exercise.supersetID = source.supersetID
            exercise.notes = source.notes
            exercise.sets = completed.map(ExerciseSet.init)
            exercise.joinTargets()
            exercise.fallbackTracking = exercise.trackingFromSets
            return exercise
        }
        repairSupersets()
    }
}

extension RoutineDraft.ExerciseSet {
    fileprivate var hasRange: Bool {
        let reps = orderedReps
        return reps.lower != reps.upper
    }

    @MainActor
    public init(_ set: RoutineSet) {
        id = set.id
        kind = set.kind
        weightKilograms = set.weightKilograms
        repsLower = set.targetRepsLower ?? set.targetRepsUpper
        repsUpper = set.targetRepsUpper ?? set.targetRepsLower
        durationSeconds = set.durationSeconds
        distanceMeters = set.distanceMeters
    }

    /// Aims for what was done. A target range is kept when the reps landed inside it or were not entered.
    @MainActor
    init(_ set: WorkoutSet) {
        kind = set.kind
        weightKilograms = set.weightKilograms
        durationSeconds = set.durationSeconds
        distanceMeters = set.distanceMeters
        repsLower = set.reps ?? set.targetRepsLower
        repsUpper = set.reps ?? set.targetRepsUpper
        if let reps = set.reps, let lower = set.targetRepsLower, let upper = set.targetRepsUpper,
           lower < upper, lower <= reps, reps <= upper {
            repsLower = lower
            repsUpper = upper
        }
    }
}
