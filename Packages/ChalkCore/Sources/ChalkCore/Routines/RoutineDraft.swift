import Foundation

/// A routine being edited, as plain values. Nothing reaches the database until `RoutineStore.save`,
/// so another feature's save can never store a half-finished edit.
public struct RoutineDraft: Hashable, Codable, Sendable {
    public var name = ""
    public var notes = ""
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
        /// Whether reps are entered as a range. Turning it off keeps the lower number, or the only one.
        public var usesRepRange = false {
            didSet {
                guard oldValue, !usesRepRange else { return }
                for index in sets.indices {
                    let count = sets[index].repsLower ?? sets[index].repsUpper
                    sets[index].repsLower = count
                    sets[index].repsUpper = count
                }
            }
        }
    }

    public struct ExerciseSet: Identifiable, Hashable, Codable, Sendable {
        public var id = UUID()
        public var kind = SetKind.working
        public var weightKilograms: Double?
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

    /// Adds an exercise with one empty set.
    public mutating func add(_ definition: ExerciseDefinition) {
        var exercise = Exercise(id: UUID(), exerciseID: definition.id, name: definition.name)
        exercise.sets = [ExerciseSet()]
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
        guard let first = repsLower ?? repsUpper, let second = repsUpper ?? repsLower else { return (nil, nil) }
        return (min(first, second), max(first, second))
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
            exercise.usesRepRange = exercise.sets.contains(where: \.hasRange)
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
            exercise.usesRepRange = exercise.sets.contains(where: \.hasRange)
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
