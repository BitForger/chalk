import Foundation

/// What files made before version 5 kept apart from the items it belongs to. Reading a file puts it on them. Of several
/// for one item the newest counts, and those for an item that is not in the file are left out.
struct EarlierRecords: Decodable {
    private var avoidedExercises: [Avoided]?
    private var steadinessAnswers: [Steadiness]?
    private var workoutAdjustments: [Adjustment]?
    private var planReviews: [Review]?
    /// These two were only in files of test versions, which already said 5.
    private var routineGoals: [Goal]?
    private var routineSetStarts: [Start]?

    private struct Avoided: Decodable {
        var exerciseID: String
        var createdAt: Date
    }

    private struct Steadiness: Decodable {
        var workoutExerciseID: UUID
        var isSteady: Bool
        var answeredAt: Date
    }

    private struct Adjustment: Decodable {
        var workoutID: UUID
        var isLighter: Bool
        var minutes: Int?
        var wasShortened: Bool
        var removedData: Data?
        var createdAt: Date
    }

    private struct Review: Decodable {
        var planID: UUID
        var reviewedAt: Date
        var planChangedAt: Date?
    }

    private struct Goal: Decodable {
        var routineID: UUID
        var goalRaw: String
        var chosenAt: Date
    }

    private struct Start: Decodable {
        var setID: UUID
        var reps: Int?
        var weightKilograms: Double?
        var chosenAt: Date
    }

    func move(into backup: inout ChalkBackup) {
        let adjustments = Self.newest(workoutAdjustments, of: \.workoutID, by: \.createdAt)
        let answers = Self.newest(steadinessAnswers, of: \.workoutExerciseID, by: \.answeredAt)
        for index in backup.workouts.indices {
            if let adjustment = adjustments[backup.workouts[index].id] {
                backup.workouts[index].isLighter = adjustment.isLighter
                backup.workouts[index].timeLimitMinutes = adjustment.minutes
                backup.workouts[index].wasShortened = adjustment.wasShortened
                backup.workouts[index].removedData = adjustment.removedData
            }
            guard !answers.isEmpty else { continue }
            for position in backup.workouts[index].exercises.indices {
                if let answer = answers[backup.workouts[index].exercises[position].id] {
                    backup.workouts[index].exercises[position].isSteady = answer.isSteady
                }
            }
        }

        let goals = Self.newest(routineGoals, of: \.routineID, by: \.chosenAt)
        let starts = Self.newest(routineSetStarts, of: \.setID, by: \.chosenAt)
        for index in backup.routines.indices {
            if let goal = goals[backup.routines[index].id] { backup.routines[index].goalRaw = goal.goalRaw }
            guard !starts.isEmpty else { continue }
            for position in backup.routines[index].exercises.indices {
                for set in backup.routines[index].exercises[position].sets.indices {
                    guard let start = starts[backup.routines[index].exercises[position].sets[set].id] else { continue }
                    backup.routines[index].exercises[position].sets[set].startReps = start.reps
                    backup.routines[index].exercises[position].sets[set].startWeightKilograms = start.weightKilograms
                    backup.routines[index].exercises[position].sets[set].startChosenAt = start.chosenAt
                }
            }
        }

        let reviews = Self.newest(planReviews, of: \.planID, by: \.reviewedAt)
        for index in backup.plans.indices {
            guard let review = reviews[backup.plans[index].id] else { continue }
            backup.plans[index].reviewedAt = review.reviewedAt
            backup.plans[index].rewrittenAt = review.planChangedAt
        }

        for avoided in Self.newest(avoidedExercises, of: \.exerciseID, by: \.createdAt).values
            .sorted(by: { $0.exerciseID < $1.exerciseID }) {
            let known = backup.exercisePreferences.indices.filter {
                backup.exercisePreferences[$0].exerciseID == avoided.exerciseID
            }
            for index in known { backup.exercisePreferences[index].isAvoided = true }
            if known.isEmpty {
                backup.exercisePreferences.append(.init(
                    exerciseID: avoided.exerciseID, isFavorite: false, isHidden: false, isAvoided: true, note: "",
                    updatedAt: avoided.createdAt))
            }
        }
    }

    private static func newest<Record, Key: Hashable>(
        _ records: [Record]?, of id: (Record) -> Key, by date: (Record) -> Date
    ) -> [Key: Record] {
        Dictionary((records ?? []).map { (id($0), $0) }, uniquingKeysWith: { date($0) > date($1) ? $0 : $1 })
    }
}
