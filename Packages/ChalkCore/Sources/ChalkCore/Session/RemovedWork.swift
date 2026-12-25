import Foundation

/// What an adjustment took out of a workout, with everything needed to put it back where it was.
struct RemovedWork: Codable {
    struct Exercise: Codable {
        /// With all its sets.
        var record: ChalkBackup.WorkoutExerciseRecord
        /// The exercises that were above it, top first.
        var after: [UUID]
    }

    struct Set: Codable {
        /// The workout's exercise it belongs to.
        var exerciseID: UUID
        var record: ChalkBackup.WorkoutSetRecord
        var after: [UUID]
    }

    /// The sets the workout had when it was first adjusted. Any other was added by the user and stays.
    var originalSetIDs: Swift.Set<UUID> = []
    var exercises: [Exercise] = []
    var sets: [Set] = []

    init() {}

    init(data: Data) throws {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        self = try decoder.decode(RemovedWork.self, from: data)
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        return try encoder.encode(self)
    }

    /// The workout as it would be had nothing been taken out. What the user deleted stays deleted, and
    /// everything goes below what was above it before, wherever that is now.
    func restored(to current: [ChalkBackup.WorkoutExerciseRecord]) -> [ChalkBackup.WorkoutExerciseRecord] {
        var result = current
        for removed in exercises where !result.contains(where: { $0.id == removed.record.id }) {
            var index = Self.place(after: removed.after, in: result.map(\.id))
            // Not into the middle of a superset made since.
            while index > 0, index < result.count, let group = result[index].supersetID,
                  result[index - 1].supersetID == group, removed.record.supersetID != group {
                index += 1
            }
            result.insert(removed.record, at: index)
        }
        for removed in sets {
            guard let exercise = result.firstIndex(where: { $0.id == removed.exerciseID }),
                  !result[exercise].sets.contains(where: { $0.id == removed.record.id }) else { continue }
            let index = Self.place(after: removed.after, in: result[exercise].sets.map(\.id))
            result[exercise].sets.insert(removed.record, at: index)
        }
        return result
    }

    /// Below the nearest of those that were above and are still there, or at the top.
    private static func place(after above: [UUID], in ids: [UUID]) -> Int {
        above.reversed().lazy.compactMap { ids.firstIndex(of: $0) }.first.map { $0 + 1 } ?? 0
    }
}
