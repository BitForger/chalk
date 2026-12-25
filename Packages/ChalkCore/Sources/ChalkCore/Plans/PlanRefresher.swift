import Foundation

/// Freshens up a plan that has been followed for a while. Main lifts stay, since progress on them is worth
/// keeping, and some of the smaller exercises are swapped for others that train the same thing.
/// Plain rules, so the same input always gives the same swaps.
public struct PlanRefresher: Sendable {
    public struct Swap: Hashable, Sendable {
        public var oldID: String
        public var newID: String
        /// Index into `days`.
        public var day: Int
    }

    public struct Result: Hashable, Sendable {
        public var days: [RoutineDraft]
        public var swaps: [Swap]
    }

    private let exercises: [PlanExercise]

    public init(exercises: [PlanExercise] = PlanExercise.bundled) {
        self.exercises = exercises
    }

    /// - Parameters:
    ///   - request: The answers the plan was built from. `nil` for an imported plan, whose equipment is then
    ///     taken from what it uses.
    ///   - recent: Exercise IDs the user has done, newest first. Those done longest ago are preferred.
    ///   - stalled: Exercises no longer progressing. These are swapped first, main lifts included.
    ///   - definition: Looks up an exercise. One it does not know is not swapped in.
    public func refreshed(
        _ days: [RoutineDraft], request: PlanRequest?, avoiding: Set<String>,
        recent: [String] = [], stalled: Set<String> = [], definition: (String) -> ExerciseDefinition?
    ) -> Result {
        let known = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let context = Context(
            known: known,
            equipment: request?.equipment ?? equipment(usedIn: days, known: known, definition: definition),
            // Not knowing, the safer guess.
            isBeginner: request?.experience != .experienced,
            recent: recent, stalled: stalled, inPlan: Set(days.flatMap(\.exercises).map(\.exerciseID))
        )

        var seen: Set<String> = []
        let own = days.flatMap(\.exercises).map(\.exerciseID).filter { id in
            seen.insert(id).inserted && known[id] != nil && definition(id)?.isCustom != true
                // Listed twice in a day on purpose, perhaps. Swapping would be guessing.
                && days.allSatisfy { day in day.exercises.count { $0.exerciseID == id } < 2 }
        }
        let smaller = own.count { known[$0]?.isMainLift == false }
        // About two in five: enough to feel new, little enough to still be the same plan.
        let wanted = smaller == 0 ? 0 : max(1, (smaller * 2 + 2) / 5)

        var pool = own.compactMap { id -> Choice? in
            guard let original = known[id], !original.isMainLift || stalled.contains(id) else { return nil }
            let options = candidates(for: original, context: context, avoiding: avoiding)
                .filter { definition($0.id) != nil }
            return options.isEmpty ? nil : Choice(original: original, options: options)
        }

        var replacements: [String: PlanExercise] = [:]
        var chosen: [PlanExercise] = []
        let before = weeklySets(days)
        while !pool.isEmpty {
            func key(_ index: Int) -> [Int] {
                let choice = pool[index]
                let original = choice.original
                let daysTaken = days.indices.filter { day in
                    days[day].exercises.contains { $0.exerciseID == original.id }
                        && days[day].exercises.contains { replacements[$0.exerciseID] != nil }
                }.count
                return [
                    stalled.contains(original.id) ? 0 : 1,
                    chosen.count { $0.pattern == original.pattern },
                    context.staleness(choice.options[0].id),
                    // Where there is only one other option, the next refresh could only undo this one.
                    choice.options.count > 1 ? 0 : 1,
                    original.pattern.isCompound ? 1 : 0,
                    daysTaken,
                    index,
                ]
            }
            let next = pool.indices.min { key($0).lexicographicallyPrecedes(key($1)) }!
            let choice = pool.remove(at: next)
            guard chosen.count < wanted || stalled.contains(choice.original.id) else { continue }
            let id = choice.original.id
            let fits = choice.options.first { option in
                var trial = replacements
                trial[id] = option
                return !replacements.values.contains { $0.id == option.id }
                    && days.allSatisfy { day in
                        !day.exercises.contains { $0.exerciseID == id }
                            || !day.exercises.contains { $0.exerciseID == option.id }
                    }
                    && isClose(weeklySets(days, replacing: trial), to: before)
            }
            guard let fits else { continue }
            replacements[id] = fits
            chosen.append(choice.original)
        }

        var result = Result(days: days, swaps: [])
        for (index, day) in days.enumerated() {
            for exercise in day.exercises {
                guard let new = replacements[exercise.exerciseID], let old = known[exercise.exerciseID],
                      let entry = definition(new.id) else { continue }
                swap(exercise, for: entry, in: &result.days[index], reps: reps(from: old, to: new, context: context))
                result.swaps.append(Swap(oldID: old.id, newID: new.id, day: index))
            }
        }
        return result
    }

    // MARK: - Choosing

    private struct Context {
        var known: [String: PlanExercise]
        var equipment: Set<Equipment>
        var isBeginner: Bool
        var recent: [String]
        var stalled: Set<String>
        var inPlan: Set<String>

        /// Nothing but bands and bodyweight to work with.
        var isLight: Bool { equipment.isSubset(of: [.bands, .bodyweight]) }

        /// 0 for never done, higher the more recently it was.
        func staleness(_ id: String) -> Int {
            recent.firstIndex(of: id).map { recent.count - $0 } ?? 0
        }
    }

    private struct Choice {
        var original: PlanExercise
        /// Best first, never empty.
        var options: [PlanExercise]
    }

    /// What could stand in for an exercise and still make sense to a coach, best first.
    private func candidates(
        for original: PlanExercise, context: Context, avoiding: Set<String>
    ) -> [PlanExercise] {
        let possible = Set(PlanBuilder(exercises: exercises).alternatives(
            for: original.id, equipment: context.equipment, avoiding: avoiding))
        let isUnloaded = original.equipment == [.bodyweight]
        // Where in the list each one comes, counting on from the original. Taking the next one along means
        // that refreshing again moves on rather than straight back.
        let start = exercises.firstIndex { $0.id == original.id } ?? 0
        let turns = (1..<max(1, exercises.count)).map { exercises[(start + $0) % exercises.count] }

        let fitting = turns.enumerated().filter { _, new in
            guard possible.contains(new.id), new.pattern == original.pattern,
                  new.direct.isSuperset(of: original.direct) else { return false }
            // What the plan already has would be nothing new. Someone stuck may still move to it.
            if context.inPlan.contains(new.id) && !context.stalled.contains(original.id) { return false }
            // A small exercise does not turn into another big lift.
            if new.isMainLift && !original.isMainLift { return false }
            // Unloaded and band versions are stand-ins for when there is nothing better.
            if new.equipment == [.bodyweight] && !isUnloaded
                && new.pattern != .core && new.pattern != .verticalPull { return false }
            if new.equipment == [.bands] && !isUnloaded && original.equipment != [.bands] && !context.isLight {
                return false
            }
            if context.isBeginner && original.isStable && !new.isStable { return false }
            if context.isBeginner && new.isDemanding && !original.isDemanding { return false }
            // A swing is a different kind of work from a slow hinge.
            if new.id == "One-Arm_Kettlebell_Swings" && !original.equipment.contains(.kettlebell) { return false }
            // A step back, so only for someone stuck.
            if new.id == "Incline_Push-Up" && !context.stalled.contains(original.id) { return false }
            return true
        }

        func key(_ turn: Int, _ new: PlanExercise) -> [Int] {
            [
                context.staleness(new.id),
                original.isMainLift && !new.isMainLift ? 1 : 0,
                original.isMainLift && new.equipment != original.equipment ? 1 : 0,
                new.equipment == [.bodyweight] && !isUnloaded ? 1 : 0,
                context.inPlan.contains(new.id) ? 1 : 0,
                turn,
            ]
        }
        return fitting
            .sorted { key($0.offset, $0.element).lexicographicallyPrecedes(key($1.offset, $1.element)) }
            .map(\.element)
    }

    /// What an imported plan evidently has to hand.
    private func equipment(
        usedIn days: [RoutineDraft], known: [String: PlanExercise], definition: (String) -> ExerciseDefinition?
    ) -> Set<Equipment> {
        var found: Set<Equipment> = []
        var either: [PlanExercise] = []
        for id in days.flatMap(\.exercises).map(\.exerciseID) {
            if let exercise = known[id] {
                if exercise.alternativeEquipment == nil { found.formUnion(exercise.equipment) }
                else { either.append(exercise) }
            } else if let entry = definition(id) {
                found.insert(entry.equipment.planKind)
            }
        }
        for exercise in either where !exercise.isPossible(with: found) { found.formUnion(exercise.equipment) }
        return found
    }

    // MARK: - Muscles

    private func weeklySets(
        _ days: [RoutineDraft], replacing: [String: PlanExercise] = [:]
    ) -> [PlanMuscle: Double] {
        let proposal = PlanProposal(name: "", request: PlanRequest(), days: days.map { day in
            PlanProposal.Day(name: day.name, exercises: day.exercises.map { exercise in
                PlanProposal.Exercise(
                    exerciseID: replacing[exercise.exerciseID]?.id ?? exercise.exerciseID,
                    sets: exercise.sets.count { $0.kind != .warmUp }, repsLower: 0, repsUpper: 0)
            })
        })
        return PlanBuilder.weeklySets(in: proposal, exercises: exercises)
    }

    /// Every muscle within 2 sets or a fifth of where it was, and none that was trained left out.
    private func isClose(_ new: [PlanMuscle: Double], to old: [PlanMuscle: Double]) -> Bool {
        PlanMuscle.allCases.allSatisfy { muscle in
            let was = old[muscle, default: 0]
            let now = new[muscle, default: 0]
            return abs(now - was) <= max(2, was / 5) && (was == 0 || now > 0)
        }
    }

    // MARK: - Writing it down

    /// A new rep range, when the old one does not suit the new exercise. `nil` keeps it.
    private func reps(from old: PlanExercise, to new: PlanExercise, context: Context) -> ClosedRange<Int>? {
        if new.isDemanding != old.isDemanding {
            return new.isDemanding ? 5...10 : context.isLight ? 12...20 : 8...12
        }
        // Very heavy sets belong to the big lifts.
        return old.isMainLift && !new.isMainLift ? 8...12 : nil
    }

    /// Puts another exercise where this one was, with the same sets and superset. Weights and the exercise's
    /// note go: a seat height or grip cue would mislead on something else.
    private func swap(
        _ old: RoutineDraft.Exercise, for definition: ExerciseDefinition, in day: inout RoutineDraft,
        reps: ClosedRange<Int>?
    ) {
        day.add(definition)
        guard var new = day.exercises.last else { return }
        new.supersetID = old.supersetID
        new.sets = old.sets.map { set in
            var set = set
            set.weightKilograms = nil
            if let reps, set.kind != .warmUp, set.repsLower != nil || set.repsUpper != nil {
                set.repsLower = reps.lowerBound
                set.repsUpper = reps.upperBound
            }
            return set
        }
        new.usesRepRange = old.usesRepRange || new.sets.contains { $0.repsLower != $0.repsUpper }
        day.update(new)
        // Next to the old one before that goes, so a superset is never seen as broken up.
        var order = day.exercises.map(\.id).filter { $0 != new.id }
        guard let index = order.firstIndex(of: old.id) else { return }
        order.insert(new.id, at: index + 1)
        day.reorder(order)
        day.remove(old.id)
    }
}

private extension PlanExercise.Pattern {
    /// Moves more than one joint.
    var isCompound: Bool {
        switch self {
        case .squat, .hinge, .hipThrust, .singleLeg,
             .horizontalPush, .verticalPush, .horizontalPull, .verticalPull: true
        default: false
        }
    }
}
