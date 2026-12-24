import Foundation
@testable import Chalk

/// Health in memory. It never replaces samples by itself, so any duplicate shows up.
@MainActor final class FakeHealthStore: HealthStore {
    struct Failure: Error {}

    var isAvailable = true
    var writeAccess = HealthAccess.authorized
    var accessAfterAsking = HealthAccess.authorized
    var weights: [BodyWeight] = []
    var saveError: (any Error)?
    var deleteError: (any Error)?
    var duringLookup: (() -> Void)?
    /// Runs while a save is under way, before or after the sample exists.
    var duringSave: (() -> Void)?
    var afterSaving: (() -> Void)?

    private(set) var stored: [HealthSample] = []
    private(set) var saveAttempts = 0
    private(set) var log: [String] = []

    func requestAccess() async throws { writeAccess = accessAfterAsking }

    func samples(for workoutID: UUID) async throws -> [HealthSample] {
        await Task.yield()
        run(&duringLookup)
        return stored.filter { $0.content.workoutID == workoutID }
    }

    func save(_ workout: HealthWorkout, version: Int) async throws -> UUID {
        saveAttempts += 1
        await Task.yield()
        run(&duringSave)
        if let saveError { throw saveError }
        let sample = HealthSample(id: UUID(), version: version, content: workout)
        stored.append(sample)
        log.append("save \(workout.title ?? "")")
        run(&afterSaving)
        return sample.id
    }

    func delete(_ sampleIDs: Set<UUID>) async throws {
        await Task.yield()
        if let deleteError { throw deleteError }
        for sample in stored where sampleIDs.contains(sample.id) { log.append("delete \(sample.content.title ?? "")") }
        stored.removeAll { sampleIDs.contains($0.id) }
    }

    func bodyWeight(atOrBefore date: Date) async throws -> BodyWeight? {
        weights.filter { $0.date <= date }.max { $0.date < $1.date }
    }

    func bodyWeight(atOrAfter date: Date) async throws -> BodyWeight? {
        weights.filter { $0.date >= date }.min { $0.date < $1.date }
    }

    private func run(_ hook: inout (() -> Void)?) {
        let action = hook
        hook = nil
        action?()
    }
}
