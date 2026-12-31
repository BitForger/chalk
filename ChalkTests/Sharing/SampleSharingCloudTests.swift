import ChalkCore
import Foundation
import Testing
@testable import Chalk

/// What `-sharing-sample` and previews show.
@MainActor @Suite struct SampleSharingCloudTests {
    private func model(_ cloud: (any SharingCloud)?) throws -> AppModel {
        try AppModel(
            container: ChalkStore.inMemory(),
            settings: AppSettings(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())")), sharingCloud: cloud)
    }

    @Test func alexHasBelievableWorkouts() async throws {
        let now = Date.now
        let model = try model(SampleSharingCloud(now: now))
        await model.following.refresh()
        let alex = try #require(model.following.partners.first)
        #expect(alex.name == "Alex" && alex.workouts.count == 12)
        #expect(alex.workouts.allSatisfy { $0.startedAt < $0.endedAt && $0.endedAt < now })

        let exercises = alex.workouts.flatMap(\.exercises)
        let unknown = exercises.filter { ExerciseCatalog.bundled[$0.exerciseID] == nil }
        #expect(Set(unknown.map(\.name)) == ["Towel Row"])
        #expect(exercises.contains { $0.supersetID != nil })
        #expect(Set(exercises.map(\.tracking)) == Set(TrackingStyle.allCases))
        #expect(exercises.allSatisfy { !$0.sets.isEmpty })
    }

    @Test func startStopLeaveAndAcceptWork() async throws {
        let model = try model(SampleSharingCloud())
        try await model.sharing.start()
        guard case .on(let share?) = model.sharing.state else { return #expect(Bool(false), "Sharing is not on") }
        #expect(share.participants.count == 2)
        try await model.sharing.stop()
        guard case .off = model.sharing.state else { return #expect(Bool(false), "Sharing is not off") }

        await model.following.refresh()
        try await model.following.leave(SampleSharingCloud.alex.id)
        #expect(model.following.partners.isEmpty)
        try await model.following.accept(.sample(SampleSharingCloud.alex))
        #expect(model.following.partners.map(\.name) == ["Alex"])
    }

    @Test func aTemporaryStoreIsAlwaysSignedOut() async throws {
        let model = try model(nil)
        await #expect(throws: SharingError.noAccount) { try await model.sharing.start() }
        await model.following.refresh()
        #expect(model.following.lastError == .noAccount)
    }
}
