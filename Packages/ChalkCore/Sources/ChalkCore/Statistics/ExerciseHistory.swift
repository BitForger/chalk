import Foundation

/// One workout's work on an exercise.
public struct ExerciseSession: Identifiable, Hashable, Sendable {
    /// The workout's ID.
    public let id: UUID
    public let date: Date
    public let sets: [LoggedSet]
    public let values: [ExerciseMetric: Double]

    init(id: UUID, date: Date, sets: [LoggedSet]) {
        self.id = id
        self.date = date
        self.sets = sets
        var values: [ExerciseMetric: Double] = [:]
        for metric in ExerciseMetric.allCases { values[metric] = metric.value(for: sets) }
        self.values = values
    }
}

/// The best set for one kind of record, and when it was first reached.
public struct DatedRecord: Identifiable, Hashable, Sendable {
    public let kind: RecordKind
    public let value: Double
    public let date: Date
    public let set: LoggedSet
    public var id: RecordKind { kind }
}

/// A point on a progress chart, in stored units.
public struct ProgressPoint: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let date: Date
    public let value: Double

    public init(id: UUID, date: Date, value: Double) {
        self.id = id
        self.date = date
        self.value = value
    }
}

/// Everything logged for one exercise.
public struct ExerciseHistory: Hashable, Sendable {
    public let exerciseID: String
    /// The name it was last logged with. Useful when the exercise has been deleted.
    public let loggedName: String?
    /// Oldest first.
    public let sessions: [ExerciseSession]
    public let records: [RecordKind: DatedRecord]

    public init(exerciseID: String, workouts: some Sequence<LoggedWorkout>) {
        var sessions: [ExerciseSession] = []
        var name: String?
        for workout in workouts.sorted(by: { $0.startedAt < $1.startedAt }) {
            // The same exercise can appear twice in one workout. That is still one session.
            let entries = workout.exercises.filter { $0.exerciseID == exerciseID }
            let sets = entries.flatMap(\.sets)
            guard !sets.isEmpty else { continue }
            sessions.append(ExerciseSession(id: workout.id, date: workout.startedAt, sets: sets))
            if let logged = entries.last?.name, !logged.isEmpty { name = logged }
        }
        var records: [RecordKind: DatedRecord] = [:]
        for session in sessions {
            for set in session.sets {
                for kind in RecordKind.allCases {
                    // A tiny margin ignores rounding from pound conversions, as `ExerciseRecords` does.
                    guard let value = set.value(for: kind), value > (records[kind]?.value ?? 0) + 0.0001
                    else { continue }
                    records[kind] = DatedRecord(kind: kind, value: value, date: session.date, set: set)
                }
            }
        }
        self.exerciseID = exerciseID
        self.loggedName = name
        self.sessions = sessions
        self.records = records
    }

    /// Histories for every exercise in `workouts`.
    public static func all(in workouts: [LoggedWorkout]) -> [String: ExerciseHistory] {
        var workoutsByExercise: [String: [LoggedWorkout]] = [:]
        for workout in workouts {
            for id in Set(workout.exercises.map(\.exerciseID)) {
                workoutsByExercise[id, default: []].append(workout)
            }
        }
        return workoutsByExercise.reduce(into: [:]) { result, entry in
            let history = ExerciseHistory(exerciseID: entry.key, workouts: entry.value)
            if !history.sessions.isEmpty { result[entry.key] = history }
        }
    }

    /// The metrics of `tracking` that have data. If none do, for example because the exercise was deleted or
    /// its style was changed, every metric with data.
    public func metrics(for tracking: TrackingStyle?) -> [ExerciseMetric] {
        let logged = Set(sessions.flatMap(\.values.keys))
        let expected = (tracking?.metrics ?? []).filter(logged.contains)
        return expected.isEmpty ? ExerciseMetric.allCases.filter(logged.contains) : expected
    }

    /// Records to show for `tracking`, chosen the same way as `metrics(for:)`.
    public func records(for tracking: TrackingStyle?) -> [DatedRecord] {
        let expected = (tracking?.recordKinds ?? []).compactMap { records[$0] }
        return expected.isEmpty ? RecordKind.allCases.compactMap { records[$0] } : expected
    }

    /// Oldest first.
    public func points(
        for metric: ExerciseMetric, range: ProgressRange, now: Date, calendar: Calendar
    ) -> [ProgressPoint] {
        let start = range.start(now: now, calendar: calendar) ?? .distantPast
        return sessions.compactMap { session in
            guard session.date >= start, let value = session.values[metric] else { return nil }
            return ProgressPoint(id: session.id, date: session.date, value: value)
        }
    }

    /// The shortest range that shows a trend, so an exercise last done a while ago does not open on an empty chart.
    public func suggestedRange(for metric: ExerciseMetric, now: Date, calendar: Calendar) -> ProgressRange {
        ProgressRange.allCases.first {
            points(for: metric, range: $0, now: now, calendar: calendar).count > 1
        } ?? .all
    }
}
