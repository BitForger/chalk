import Foundation

/// Decides what to take out of a workout for a lighter or shorter day.
/// Plain values in and out, so every rule can be tested without a database.
public enum SessionAdjuster {
    public struct PlannedSet: Hashable, Sendable {
        public var id: UUID
        public var kind: SetKind
        /// Ticked off, filled in, or added by the user. Never taken out.
        public var isTouched: Bool

        public init(id: UUID = UUID(), kind: SetKind = .working, isTouched: Bool = false) {
            self.id = id
            self.kind = kind
            self.isTouched = isTouched
        }
    }

    public struct PlannedExercise: Hashable, Sendable {
        /// The workout's exercise, not the catalog's.
        public var id: UUID
        public var exerciseID: String
        public var supersetID: UUID?
        public var sets: [PlannedSet]

        public init(id: UUID = UUID(), exerciseID: String, supersetID: UUID? = nil, sets: [PlannedSet]) {
            self.id = id
            self.exerciseID = exerciseID
            self.supersetID = supersetID
            self.sets = sets
        }
    }

    public struct Cut: Hashable, Sendable {
        /// Sets to take out of exercises that stay.
        public var setIDs: Set<UUID> = []
        /// Exercises to take out whole.
        public var exerciseIDs: Set<UUID> = []
        /// Whether the time limit took anything out.
        public var isShortened = false

        public init() {}
    }

    /// The time limits offered, in minutes.
    public static let minuteChoices = [15, 20, 30, 45]
    /// Roughly what a set and its rest take. Warm-ups are not counted.
    static let minutesPerSet = 3

    /// - Parameters:
    ///   - minutes: the time limit, or `nil` for none.
    ///   - focus: the muscles the plan puts extra work into.
    ///   - known: what is known about exercises. Those not in it, such as custom ones, count as ordinary.
    public static func cut(
        _ exercises: [PlannedExercise], isLighter: Bool, minutes: Int?, focus: Set<PlanMuscle> = [],
        known: [PlanExercise] = PlanExercise.bundled
    ) -> Cut {
        var cut = Cut()
        // The sets that may still be taken out, in order, without warm-ups.
        var free = exercises.map { exercise in exercise.sets.filter { $0.kind != .warmUp && !$0.isTouched }.map(\.id) }

        if isLighter {
            for (index, exercise) in exercises.enumerated() {
                let working = exercise.sets.filter { $0.kind == .working || $0.kind == .failure }
                guard working.count >= 3, let last = working.last(where: { !$0.isTouched }) else { continue }
                cut.setIDs.insert(last.id)
                free[index].removeAll { $0 == last.id }
            }
        }
        guard let minutes else { return cut }

        let done = exercises.map { $0.sets.count { $0.kind != .warmUp && $0.isTouched } }
        var kept = exercises.map { _ in 0 }
        let limit = minutes / minutesPerSet
        var used = done.reduce(0, +)

        // Neighbours in a superset are one group, which stays or goes together.
        var groups: [[Int]] = []
        for (index, exercise) in exercises.enumerated() {
            if let id = exercise.supersetID, index > 0, exercises[index - 1].supersetID == id {
                groups[groups.count - 1].append(index)
            } else {
                groups.append([index])
            }
        }
        let info = Dictionary(known.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func matters(_ index: Int) -> Bool {
            guard let exercise = info[exercises[index].exerciseID] else { return false }
            return exercise.isMainLift || !exercise.direct.isDisjoint(with: focus)
        }
        let first = groups.filter { $0.contains(where: matters) }
        let order = first + groups.filter { !$0.contains(where: matters) }

        func isStarted(_ group: [Int]) -> Bool { group.contains { exercises[$0].sets.contains(where: \.isTouched) } }
        func isIn(_ group: [Int]) -> Bool { isStarted(group) || group.contains { kept[$0] > 0 } }
        /// Brings every exercise of a group up to `sets` sets, if that fits.
        @discardableResult
        func raise(_ group: [Int], to sets: Int, always: Bool = false) -> Bool {
            let added = group.map { max(0, min(sets - done[$0], free[$0].count) - kept[$0]) }
            let cost = added.reduce(0, +)
            guard always || used + cost <= limit else { return false }
            for (index, count) in zip(group, added) { kept[index] += count }
            used += cost
            return true
        }

        // Partners of what has been started stay with it.
        for group in groups where isStarted(group) { raise(group, to: 1, always: true) }
        for group in order {
            // Only what matters is worth doing for a single set.
            if !raise(group, to: 2), !isIn(group), first.contains(group) { raise(group, to: 1) }
        }
        // What time is left goes round, one set each, to the exercises that stayed.
        let most = exercises.indices.map { done[$0] + free[$0].count }.max() ?? 0
        for level in stride(from: 2, through: most, by: 1) {
            for group in order where isIn(group) {
                for index in group { raise([index], to: level) }
            }
        }
        // Always leave something to do.
        if !groups.contains(where: isIn), let group = order.first(where: { $0.contains { !free[$0].isEmpty } }) {
            raise(group, to: 1, always: true)
        }

        for group in groups {
            let isDropped = !isIn(group) && group.contains { !free[$0].isEmpty }
            for index in group {
                if isDropped {
                    cut.exerciseIDs.insert(exercises[index].id)
                    cut.setIDs.subtract(exercises[index].sets.map(\.id))
                    cut.isShortened = true
                } else if kept[index] < free[index].count {
                    cut.setIDs.formUnion(free[index].dropFirst(kept[index]))
                    cut.isShortened = true
                }
            }
        }
        return cut
    }
}
