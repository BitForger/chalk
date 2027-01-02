import Foundation

/// A routine worked out from imported workouts. Nothing is stored until it is imported with them.
public struct SuggestedRoutine: Identifiable, Equatable, Sendable {
    public let routine: ImportedRoutine
    /// How many recent workouts it was made from.
    public let workoutCount: Int

    /// The name, which is unique among the suggestions and stays the same when the file is read again.
    public var id: String { routine.name }
}

/// Finds the routines behind a list of workouts, for apps that export only what was done.
///
/// Few people do exactly the same exercises each time, and some apps change them on purpose. So workouts are put
/// together when they share exercises. Earlier workouts only help to tell which days there are. What a routine holds
/// comes from the recent ones, so that people go on where they left off, also when they changed their training lately.
/// When the workouts have too little in common it finds nothing, because a wrong routine is worse than none.
struct RoutineFinder {
    /// Only these are compared. What someone did long ago says little about what they train now.
    private static let comparedWorkouts = 40
    /// Recent are the last three weeks, counted from the last workout because the file can be old.
    private static let recentTime: TimeInterval = 21 * 86_400
    /// Recent are at least this many, which takes six weeks at one workout a week, and longer after a break.
    private static let fewestRecent = 6
    private static let fewestWorkouts = 2
    /// So many workouts of new kinds replace a kind that was not done since.
    private static let replacing = 3
    /// The least that two groups have in common to become one: shared exercises divided by all of them, on average.
    private static let similarity = 0.1
    /// How much of a usual workout of its group has to be what the group does again and again.
    private static let coverage = 0.55
    /// How many of the recent workouts all groups together have to stand for. Workouts with random exercises also
    /// form a few small groups.
    private static let explained = 0.5

    private struct Session {
        let title: String
        /// By the exercise in Chalk, since the other app may have two names for one.
        var sets: [String: [ImportedSet]] = [:]
        var order: [String] = []
    }

    /// Oldest first.
    private let sessions: [Session]
    /// Where the recent ones start in `sessions`.
    private let firstRecent: Int
    /// The name in the other app, by the exercise in Chalk.
    private let keys: [String: String]
    private let definitions: [String: ExerciseDefinition]

    /// - Parameter matches: The exercise in Chalk by `ImportedExercise.id`, for those that have one.
    init(workouts: [ImportedWorkout], matches: [String: ExerciseDefinition]) {
        var keys: [String: String] = [:]
        let workouts = workouts.sorted { $0.startedAt < $1.startedAt }.suffix(Self.comparedWorkouts)
        let start = workouts.last.map { $0.startedAt - Self.recentTime } ?? .distantPast
        firstRecent = max(0, workouts.count - max(Self.fewestRecent, workouts.count { $0.startedAt >= start }))
        sessions = workouts.map { workout in
            var session = Session(title: workout.title.trimmed)
            for entry in workout.entries {
                let sets = entry.sets.filter { $0.kind != .warmUp }
                guard !sets.isEmpty else { continue }
                let id = matches[entry.exerciseKey]?.id ?? entry.exerciseKey
                keys[id] = keys[id] ?? entry.exerciseKey
                if session.sets[id] == nil { session.order.append(id) }
                session.sets[id, default: []] += sets
            }
            return session
        }
        self.keys = keys
        definitions = Dictionary(matches.values.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The one that stands for most recent workouts first.
    func find() -> [SuggestedRoutine] {
        let groups = groups().filter(isPattern)
        let found = groups.flatMap(\.self).count { $0 >= firstRecent }
        guard Double(found) >= Self.explained * Double(sessions.count - firstRecent) else { return [] }

        let current = groups.filter { group in
            let since = groups.filter { $0[0] > group.last! }.flatMap(\.self)
            return group.last! >= firstRecent && since.count < Self.replacing
        }
        let recent = current.map { $0.filter { $0 >= firstRecent } }
            .sorted { ($0.count, $0.last!) > ($1.count, $1.last!) }
            .map { group in group.map { sessions[$0] } }
            .filter { exercises(of: $0).count >= 2 }
        let exercises = recent.map(exercises)
        let names = Self.distinct(zip(recent, exercises).enumerated().map { index, one in
            name(of: one.0, exercises: one.1) ?? String(localized: "Routine \(index + 1)", bundle: .module)
        })
        return recent.indices.map { index in
            let entries = exercises[index].map { ImportedEntry(exerciseKey: keys[$0] ?? $0, sets: sets(of: $0, in: recent[index])) }
            return SuggestedRoutine(
                routine: ImportedRoutine(id: UUID(), name: names[index], notes: "", entries: entries),
                workoutCount: recent[index].count)
        }
    }

    // MARK: Groups

    /// Joins the two most similar groups until none are similar enough. Each is in the order of time.
    private func groups() -> [[Int]] {
        let similarities = sessions.map { one in sessions.map { Self.similarity(one, $0) } }
        var groups = sessions.indices.map { [$0] }
        while true {
            var best: (first: Int, second: Int, value: Double)?
            for first in groups.indices {
                for second in groups.indices.dropFirst(first + 1) {
                    let total = groups[first].reduce(0) { sum, one in
                        groups[second].reduce(sum) { $0 + similarities[one][$1] }
                    }
                    let value = total / Double(groups[first].count * groups[second].count)
                    if value >= Self.similarity, value > best?.value ?? 0 { best = (first, second, value) }
                }
            }
            guard let best else { break }
            groups[best.first] += groups.remove(at: best.second)
        }
        return groups.filter { $0.count >= Self.fewestWorkouts }.map { $0.sorted() }
    }

    /// Whether most of each workout is what the group does again and again.
    private func isPattern(_ group: [Int]) -> Bool {
        let orders = group.map { sessions[$0].order }.filter { !$0.isEmpty }
        var counts: [String: Int] = [:]
        for id in orders.joined() { counts[id, default: 0] += 1 }
        let usual = Set(counts.filter { $0.value >= 2 && $0.value * 4 >= group.count }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(Self.size(of: orders)).map(\.key))
        guard usual.count >= 2 else { return false }
        let held = orders.reduce(0) { $0 + Double($1.count(where: usual.contains)) / Double($1.count) }
        return held / Double(orders.count) >= Self.coverage
    }

    /// How many exercises a usual workout has.
    private static func size(of orders: [[String]]) -> Int {
        Int(median(orders.map { Double($0.count) }).rounded())
    }

    private static func similarity(_ one: Session, _ other: Session) -> Double {
        let (one, other) = (Set(one.order), Set(other.order))
        let all = one.union(other).count
        return all == 0 ? 0 : Double(one.intersection(other).count) / Double(all)
    }

    // MARK: One routine

    /// The most frequent ones, and of those the latest. As many as a usual workout has, in the usual order.
    private func exercises(of group: [Session]) -> [String] {
        var counts: [String: Int] = [:]
        var positions: [String: Double] = [:]
        // The latest workout first. Swift's sort keeps the order of equal elements.
        var seen: [String] = []
        for session in group.reversed() {
            for (index, id) in session.order.enumerated() {
                if counts[id] == nil { seen.append(id) }
                counts[id, default: 0] += 1
                positions[id, default: 0] += Double(index) / Double(session.order.count)
            }
        }
        return seen.sorted { counts[$0]! > counts[$1]! }
            .prefix(Self.size(of: group.map(\.order)))
            .sorted { positions[$0]! / Double(counts[$0]!) < positions[$1]! / Double(counts[$1]!) }
    }

    /// The usual number of sets, aiming for the middle half of the reps done. There is no weight, because
    /// `ProgressionReader` works it out from the workouts that are imported too.
    private func sets(of id: String, in group: [Session]) -> [ImportedSet] {
        let done = group.compactMap { $0.sets[id] }
        let all = done.flatMap(\.self)
        var set = ImportedSet()
        let reps = all.compactMap(\.reps).filter { $0 > 0 }.sorted()
        if reps.isEmpty {
            let durations = all.compactMap(\.durationSeconds), distances = all.compactMap(\.distanceMeters)
            if !durations.isEmpty { set.durationSeconds = Self.median(durations).rounded() }
            if !distances.isEmpty { set.distanceMeters = Self.median(distances) }
        } else {
            set.targetRepsLower = reps[(reps.count - 1) / 4]
            set.targetRepsUpper = reps[(reps.count - 1) * 3 / 4]
        }
        return Array(repeating: set, count: max(1, Int(Self.median(done.map { Double($0.count) }).rounded())))
    }

    private static func median(_ values: [Double]) -> Double {
        let values = values.sorted()
        guard let last = values.indices.last else { return 0 }
        return (values[last / 2] + values[(last + 1) / 2]) / 2
    }

    // MARK: Names

    /// The name most of the workouts have, or else what they train.
    private func name(of group: [Session], exercises: [String]) -> String? {
        let titles = Dictionary(grouping: group.map(\.title).filter { !$0.isEmpty }, by: \.self)
        if let usual = titles.first(where: { $0.value.count * 2 > group.count }) { return usual.key }

        let areas = exercises.compactMap { definitions[$0]?.primaryMuscles.first.flatMap(Area.init) }
        guard !areas.isEmpty else { return nil }
        func share(_ area: Area) -> Double { Double(areas.count { $0 == area }) / Double(areas.count) }
        if share(.push) >= 0.7 { return String(localized: "Push", bundle: .module) }
        if share(.pull) >= 0.7 { return String(localized: "Pull", bundle: .module) }
        if share(.legs) >= 0.7 { return String(localized: "Legs", bundle: .module) }
        return share(.legs) < 0.2
            ? String(localized: "Upper Body", bundle: .module) : String(localized: "Full Body", bundle: .module)
    }

    private enum Area {
        case push, pull, legs

        /// `nil` for muscles that are trained on any day.
        init?(_ muscle: Muscle) {
            switch muscle {
            case .chest, .shoulders, .triceps: self = .push
            case .lats, .middleBack, .lowerBack, .traps, .biceps, .forearms: self = .pull
            case .quadriceps, .hamstrings, .glutes, .calves, .abductors, .adductors: self = .legs
            case .abdominals, .neck: return nil
            }
        }
    }

    /// Two push days become `Push A` and `Push B`, as in the plans Chalk builds.
    private static func distinct(_ names: [String]) -> [String] {
        var used: [String: Int] = [:]
        return names.map { name in
            guard names.count(where: { $0 == name }) > 1 else { return name }
            let index = used[name, default: 0]
            used[name] = index + 1
            // At most 20 groups of two fit into 40 workouts.
            return "\(name) \(Character(UnicodeScalar(UInt8(ascii: "A") + UInt8(index))))"
        }
    }
}
