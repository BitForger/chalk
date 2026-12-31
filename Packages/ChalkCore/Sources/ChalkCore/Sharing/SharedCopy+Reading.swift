import CryptoKit
import Foundation
import SwiftData

extension SharedCopy {
    public init(_ workout: SharedWorkout) throws {
        let data = try workout.encoded()
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        self.init(id: workout.id, data: data, digest: digest)
    }

    /// Copies of every finished workout, newest first. Reads with its own context, away from the main thread,
    /// so it sees everything that has been saved, and nothing that has not.
    @concurrent
    public static func all(
        in container: ModelContainer, catalog: ExerciseCatalog = .bundled
    ) async throws -> [SharedCopy] {
        let context = ModelContext(container)
        let custom = Dictionary(
            try context.fetch(FetchDescriptor<CustomExercise>(sortBy: [SortDescriptor(\.name), SortDescriptor(\.createdAt)]))
                .map { ($0.exerciseID, ExerciseDefinition($0)) },
            uniquingKeysWith: { first, _ in first })
        // Held until the end so that the relationships below are already in memory.
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>())
        try Task.checkCancellation()
        var entries = FetchDescriptor<WorkoutExercise>()
        entries.relationshipKeyPathsForPrefetching = [\.sets]
        let loadedEntries = try context.fetch(entries)
        try Task.checkCancellation()
        let workouts = try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }))

        var found: [(startedAt: Date, copy: SharedCopy)] = []
        try withExtendedLifetime((sets, loadedEntries)) {
            for workout in workouts {
                try Task.checkCancellation()
                guard let shared = SharedWorkout(workout, definition: { catalog[$0] ?? custom[$0] }) else { continue }
                found.append((shared.startedAt, try SharedCopy(shared)))
            }
        }
        // The digest decides between workouts that started together. If two have the same ID, the same one must win
        // every time, or they would replace each other in iCloud forever.
        found.sort { ($1.startedAt, $0.copy.digest) < ($0.startedAt, $1.copy.digest) }
        var seen: Set<UUID> = []
        return found.map(\.copy).filter { seen.insert($0.id).inserted }
    }
}
