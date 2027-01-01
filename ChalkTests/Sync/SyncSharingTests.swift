@testable import ChalkCore
import Foundation
import SwiftData
import Testing
@testable import Chalk

/// Partner sharing while iCloud Sync runs.
@MainActor @Suite struct SyncSharingTests {
    let app: AppModel
    let cloud = FakeSharingCloud()

    init() throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())"))
        settings.syncsWithICloud = true
        app = try AppModel(
            container: ChalkStore.inMemory(), settings: settings, sharingCloud: cloud, isSyncing: true)
    }

    @discardableResult
    private func log(_ title: String) throws -> Workout {
        let workout = try app.session.startEmpty(title: title, at: .now.addingTimeInterval(-600))
        let exercise = try app.session.addExercise(try #require(ExerciseCatalog.bundled["Barbell_Squat"]), to: workout)
        try app.session.setCompleted(true, exercise.orderedSets[0])
        return try app.session.finish()
    }

    private var shared: Int { cloud.copies?.count ?? 0 }

    private func download() async {
        await app.sync.handle(.event(SyncEvent(id: UUID(), kind: .download, stage: .succeeded(.now))))
        await app.sync.finishWork()
        await app.sharing.finishWork()
    }

    /// Signing in to iCloud again empties the store until the download ends.
    @Test func copiesAreOnlyDeletedOnceADownloadHasSucceeded() async throws {
        let first = try log("One")
        try await app.sharing.start()
        await app.sharing.finishWork()
        #expect(shared == 1)

        try app.session.delete(first)
        try log("Two")
        await app.sharing.finishWork()
        #expect(shared == 2, "The new one is sent, the old one is not deleted yet")

        await download()
        #expect(shared == 1)
    }

    /// A download that ends while the workouts are read does not vouch for what was read.
    @Test func aDownloadEndingDuringTheReadDeletesNothingYet() async throws {
        var answers = [false, true]
        let first = try log("One")
        try await app.sharing.start()
        await app.sharing.finishWork()
        app.sharing.mayDeleteCopies = { answers.isEmpty ? true : answers.removeFirst() }
        try app.session.delete(first)
        await app.sharing.finishWork()
        #expect(shared == 1)
        app.sharing.sync()
        await app.sharing.finishWork()
        #expect(shared == 0)
    }
}
