import Foundation

/// Hands out sets one step at a time, each time to whatever the week is most short of, until every muscle
/// has its share or the workouts are full.
struct PlanWeek {
    struct Slot {
        var position: Int
        var exercise: PlanExercise
        var sets: Int
    }

    private(set) var days: [[Slot]]
    private let request: PlanRequest
    private let templates: [PlanDayTemplate]
    /// Usable exercises for each movement, best first.
    private let exercises: [PlanExercise.Pattern: [PlanExercise]]

    init(request: PlanRequest, templates: [PlanDayTemplate], exercises: [PlanExercise]) {
        self.request = request
        self.templates = templates
        self.exercises = Dictionary(grouping: exercises, by: \.pattern)
        days = templates.map { _ in [] }
    }

    private var isBeginner: Bool { request.experience == .beginner }
    /// Minutes turn into sets: about three a set, rest and changing over included.
    private var setCap: Int { request.minutesPerWorkout / 3 }
    private var exerciseCap: Int { isBeginner ? max(6, setCap / 3 + 1) : 8 }

    // MARK: - Targets

    private static let largeMuscles: [PlanMuscle] = [.quads, .hamstrings, .glutes, .chest, .upperBack, .lats]
    private static let smallMuscles: Set<PlanMuscle> = [.calves, .core, .biceps, .triceps]

    /// Sets a week to aim for. Front shoulders get plenty from pressing.
    private func target(_ muscle: PlanMuscle) -> Double {
        if muscle == .frontShoulders { return 0 }
        let general = request.goal == .generalFitness
        let base: Double = if Self.smallMuscles.contains(muscle) {
            (isBeginner ? 4 : 6) - (general ? 1 : 0)
        } else if general {
            isBeginner ? 6 : 10
        } else {
            isBeginner ? 7 : 11
        }
        return base + (request.focus.muscles.contains(muscle) ? 4 : 0)
    }

    /// Fewer than this and the user is told the muscle gets less than it should.
    private func minimum(_ muscle: PlanMuscle) -> Double {
        if muscle == .frontShoulders { return 0 }
        let base: Double = Self.smallMuscles.contains(muscle) ? (isBeginner ? 3 : 5) : (isBeginner ? 6 : 10)
        return base + (request.focus.muscles.contains(muscle) ? 4 : 0)
    }

    var reducedMuscles: [PlanMuscle] {
        let sets = weeklySets()
        return PlanMuscle.allCases.filter { sets[$0, default: 0] < minimum($0) }
    }

    private func weeklySets() -> [PlanMuscle: Double] {
        days.joined().reduce(into: [:]) { total, slot in
            for muscle in slot.exercise.direct { total[muscle, default: 0] += Double(slot.sets) }
            for muscle in slot.exercise.secondary { total[muscle, default: 0] += Double(slot.sets) / 2 }
        }
    }

    // MARK: - Filling

    mutating func fill() {
        // Every day gets what it is about.
        for day in days.indices {
            for position in templates[day].menu.indices where days[day].count < templates[day].essentials {
                add(day: day, position: position)
            }
        }
        // Then what no week should be without, the plan's focus first.
        let focused: [PlanExercise.Pattern] = switch request.focus {
        case .balanced: []
        case .hourglass: [.hipThrust, .verticalPull, .lateralRaise]
        case .glutesAndLegs: [.hipThrust, .kneeFlexion]
        case .upperBody: [.verticalPull, .lateralRaise]
        }
        cover(.horizontalPull)
        cover(.squat)
        // Without anything to hinge with, a bridge or a curl still trains the back of the legs.
        if !cover(.hinge), !cover(.hipThrust) { cover(.kneeFlexion) }
        for pattern in [.horizontalPush, .core, .singleLeg]
            + focused + [.verticalPull] + (setCap >= 15 ? [.verticalPush] : []) {
            cover(pattern)
        }
        // A fair base for everything before anything gets its full share, so a focus never crowds the rest out.
        while addBest(on: Array(days.indices), extra: 0, limit: isBeginner ? 4 : 6) {}
        // Then the focus up to its minimum, then the big muscles up to theirs, before arms and calves fill
        // the room. When time is short, this is what trims everything outside the focus first.
        let focus = request.focus.muscles
        for needed in [focus, focus.union(Self.largeMuscles)] {
            while addBest(on: Array(days.indices), extra: 0, needed: needed) {}
        }
        while addBest(on: Array(days.indices), extra: 0) {}
        for muscle in Self.largeMuscles { spread(muscle) }
        // A day that came out very short is worth a few sets beyond the targets.
        let shortest = setCap * 3 / 5
        while addBest(on: days.indices.filter { sets(on: $0) < shortest }, extra: 2) {}
    }

    private func sets(on day: Int) -> Int {
        days[day].reduce(0) { $0 + $1.sets }
    }

    /// Trains a muscle on a second day where there is room: twice a week beats all at once.
    private mutating func spread(_ muscle: PlanMuscle) {
        func trains(_ exercise: PlanExercise) -> Bool {
            exercise.direct.contains(muscle) || exercise.secondary.contains(muscle)
        }
        let trained = days.indices.filter { day in days[day].contains { trains($0.exercise) } }
        guard trained.count < 2 else { return }
        for day in days.indices.sorted(by: { (sets(on: $0), $0) < (sets(on: $1), $1) }) where !trained.contains(day) {
            for position in templates[day].menu.indices {
                guard let exercise = choice(for: templates[day].menu[position], day: day), trains(exercise) else {
                    continue
                }
                if add(day: day, position: position) { return }
            }
        }
    }

    /// Puts a movement somewhere in the week, on the emptiest day that has room for it. False when it is
    /// nowhere in the week.
    @discardableResult
    private mutating func cover(_ pattern: PlanExercise.Pattern) -> Bool {
        guard !days.joined().contains(where: { $0.exercise.pattern == pattern }) else { return true }
        for day in days.indices.sorted(by: { (sets(on: $0), $0) < (sets(on: $1), $1) }) {
            for position in templates[day].menu.indices where templates[day].menu[position] == pattern {
                if add(day: day, position: position) { return true }
            }
        }
        return false
    }

    /// Starts an exercise at two sets, if it fits.
    @discardableResult
    private mutating func add(day: Int, position: Int) -> Bool {
        let used = sets(on: day)
        guard used + 2 <= setCap, days[day].count < exerciseCap,
              !days[day].contains(where: { $0.position == position }),
              let exercise = choice(for: templates[day].menu[position], day: day)
        else { return false }
        // A heavy lift is worth a third set from the start.
        let isHeavy = request.goal == .getStronger && exercise.isMainLift && exercise.equipment == [.barbell]
        days[day].append(Slot(position: position, exercise: exercise, sets: isHeavy && used + 3 <= setCap ? 3 : 2))
        days[day].sort { $0.position < $1.position }
        return true
    }

    /// The exercise for a movement on a day. Days that repeat a movement take turns among the best few, fewer
    /// for beginners, who learn faster from seeing the same ones again.
    private func choice(for pattern: PlanExercise.Pattern, day: Int) -> PlanExercise? {
        let today = Set(days[day].map(\.exercise.id))
        // Heavy squats and heavy deadlifts in one workout are too much at once.
        let squatsHeavy = days[day].contains { $0.exercise.pattern == .squat && $0.exercise.isMainLift }
        var all = exercises[pattern, default: []]
        if squatsHeavy && pattern == .hinge { all.removeAll(where: \.isMainLift) }
        guard let best = all.first else { return nil }
        // Only exercises as good as the best one take turns: never a bodyweight stand-in for variety's sake.
        let peers = all.filter {
            ($0.equipment == [.bodyweight]) == (best.equipment == [.bodyweight])
                && (!isBeginner || $0.isStable == best.isStable)
        }
        let isCompound = switch pattern {
        case .squat, .hinge, .singleLeg, .horizontalPush, .horizontalPull, .verticalPull: true
        default: false
        }
        let turns = min(peers.count, (isBeginner ? 1 : 2) + (isCompound ? 1 : 0))
        let earlier = days.indices.filter { other in
            other != day && days[other].contains { $0.exercise.pattern == pattern }
        }.count
        let preferred = (0..<turns).map { peers[(earlier + $0) % turns] }
        return (preferred + all).first { !today.contains($0.id) }
    }

    /// Makes the single most useful addition on any of these days. False when nothing useful fits.
    /// A limit holds every muscle's target down to it. When `needed` is given, only those muscles count, and
    /// only up to the least they should get.
    private mutating func addBest(
        on candidates: [Int], extra: Double, limit: Double = .infinity, needed: Set<PlanMuscle>? = nil
    ) -> Bool {
        let weekly = weeklySets()
        // Front shoulders have no target, but pressing overhead must not take over from the rest.
        let shouldersDone = weekly[.frontShoulders, default: 0] >= (isBeginner ? 6 : 9)
        // Direct sets per muscle on each day, counted once rather than for every exercise weighed.
        let direct = days.map { day in
            day.reduce(into: [PlanMuscle: Int]()) { total, slot in
                for muscle in slot.exercise.direct { total[muscle, default: 0] += slot.sets }
            }
        }
        var best: (value: Double, day: Int, position: Int)?
        for day in candidates {
            let used = sets(on: day)
            for position in templates[day].menu.indices {
                let slot = days[day].first { $0.position == position }
                let exercise: PlanExercise
                let step: Int
                if let slot {
                    guard slot.sets < 4, used < setCap else { continue }
                    (exercise, step) = (slot.exercise, 1)
                } else {
                    guard used + 2 <= setCap, days[day].count < exerciseCap,
                          let chosen = choice(for: templates[day].menu[position], day: day)
                    else { continue }
                    (exercise, step) = (chosen, 2)
                }
                var value = value(
                    of: exercise, sets: step, day: day, weekly: weekly, direct: direct, extra: extra,
                    limit: limit, needed: needed
                )
                guard value > 0.1, !(shouldersDone && exercise.direct.contains(.frontShoulders)) else { continue }
                // Something different beats a second exercise for the same movement.
                if slot == nil, days[day].contains(where: { $0.exercise.pattern == exercise.pattern }) {
                    value *= 0.6
                }
                // Beginners do better with three good sets than a fourth.
                if let slot, slot.sets == 3, isBeginner { value *= 0.6 }
                // Emptier days first, so the workouts come out about as long as each other.
                value *= 1 + Double(setCap - used) / Double(setCap)
                if value > best?.value ?? 0 { best = (value, day, position) }
            }
        }
        guard let best else { return false }
        if let index = days[best.day].firstIndex(where: { $0.position == best.position }) {
            days[best.day][index].sets += 1
        } else {
            add(day: best.day, position: best.position)
        }
        return true
    }

    /// How much a week gains, per set, from more of an exercise on a day.
    private func value(
        of exercise: PlanExercise, sets: Int, day: Int, weekly: [PlanMuscle: Double],
        direct: [[PlanMuscle: Int]], extra: Double, limit: Double, needed: Set<PlanMuscle>?
    ) -> Double {
        var value = 0.0
        // In a fixed order: a set's own order changes between launches, and so could the rounding.
        for muscle in PlanMuscle.allCases {
            let share = exercise.direct.contains(muscle) ? 1.0 : exercise.secondary.contains(muscle) ? 0.5 : 0
            guard share > 0 else { continue }
            let added = share * Double(sets)
            // Past this, one muscle is getting more in a single workout than it can use.
            if share == 1, Double(direct[day][muscle, default: 0]) + added > 10 { return 0 }

            var goal = min(target(muscle), limit + (request.focus.muscles.contains(muscle) ? 4 : 0))
            if let needed {
                goal = needed.contains(muscle) ? minimum(muscle) : 0
            }
            guard goal > 0 else { continue }
            let weight: Double = request.focus.muscles.contains(muscle) ? 3
                : Self.smallMuscles.contains(muscle) ? 0.8 : 1.5
            let done = weekly[muscle, default: 0]
            // Far past the target is too much, however much else the exercise would help.
            if share == 1, done + added > target(muscle) + 4 { return 0 }
            // Core never goes past its target: no plan should pile on waist work.
            let ceiling = muscle == .core ? goal : goal + extra
            let missing = max(0, ceiling - done)
            value += weight * min(added, missing) * (0.4 + missing / ceiling)
            // Well past enough is a reason to train something else.
            value -= 0.5 * max(0, done + added - (max(ceiling, target(muscle)) + 3))
            // Twice a week beats all at once.
            if share == 1, missing > 0, direct[day][muscle] == nil, direct.count(where: { $0[muscle] != nil }) < 2 {
                value += weight
            }
        }
        return value / Double(sets)
    }
}
