@testable import ChalkCore
import Foundation
import SwiftData
import Testing
@testable import Chalk

@MainActor @Suite struct SharingServiceTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "chalk-sharing-\(UUID())", directoryHint: .isDirectory)
    let container: ModelContainer
    let session: WorkoutSessionStore
    let cloud = FakeSharingCloud()
    let clock = Clock()
    let sharing: SharingService

    /// Records what iCloud asked to wait instead of waiting.
    @MainActor final class Clock {
        var waits: [TimeInterval] = []
        var duringWait: (() -> Void)?
        func wait(_ seconds: TimeInterval) async {
            waits.append(seconds)
            duringWait?()
        }
    }

    init() throws {
        container = try ChalkStore.inMemory()
        session = try WorkoutSessionStore(context: container.mainContext)
        sharing = SharingService(container: container, cloud: cloud, folder: folder, wait: clock.wait)
        session.add(observer: sharing)
    }

    /// Chalk after a relaunch.
    private func relaunched() -> SharingService {
        SharingService(container: container, cloud: cloud, folder: folder, wait: clock.wait)
    }

    @discardableResult
    private func log(_ title: String) throws -> Workout {
        let workout = try session.startEmpty(title: title, at: .now.addingTimeInterval(-600))
        let exercise = try session.addExercise(try #require(ExerciseCatalog.bundled["Barbell_Squat"]), to: workout)
        try session.setCompleted(true, exercise.orderedSets[0])
        return try session.finish()
    }

    private func start() async throws {
        try await sharing.start()
        await sharing.finishWork()
    }

    /// What a partner would see.
    private var sharedTitles: [String]? {
        get throws { try cloud.copies?.values.map { try SharedWorkout(data: $0).title }.sorted() }
    }

    private func isOn(_ service: SharingService) -> Bool { if case .on = service.state { true } else { false } }
    private func isOff(_ service: SharingService) -> Bool { if case .off = service.state { true } else { false } }

    // MARK: No calls without a reason

    @Test func nothingIsAskedOfICloudUnlessSharing() async throws {
        let workout = try log("Legs")
        try session.edit(workout) { $0.title = "Arms" }
        sharing.appDidBecomeActive()
        sharing.sync()
        try session.delete(workout)
        await sharing.finishWork()
        #expect(cloud.calls.isEmpty)
        guard case .unknown = sharing.state else { return #expect(Bool(false), "Nothing was looked up yet") }
    }

    @Test func becomingActiveWithNothingNewAsksNothing() async throws {
        try log("Legs")
        try await start()
        let calls = cloud.calls
        sharing.appDidBecomeActive()
        await sharing.finishWork()
        #expect(cloud.calls == calls)
    }

    // MARK: Uploading

    @Test func startingUploadsEverythingInTheBackground() async throws {
        try log("One")
        try log("Two")
        cloud.stall(.upload)
        let share = try await sharing.start()
        #expect(share.participants.map(\.name) == ["Sam"])
        await cloud.waitUntilStalled(.upload)
        #expect(sharing.isWorking && isOn(sharing) && sharing.lastUpload == nil)
        cloud.release(.upload)
        await sharing.finishWork()
        #expect(try sharedTitles == ["One", "Two"])
        #expect(sharing.lastUpload != nil && !sharing.isWorking && sharing.lastError == nil)
    }

    @Test func finishingEditingAndDeletingSendOnlyThatWorkout() async throws {
        let first = try log("One")
        try await start()
        let second = try log("Two")
        await sharing.finishWork()
        #expect(cloud.uploads.last?.saved == [second.id] && cloud.uploads.last?.deleted == [])

        try session.edit(first) { $0.title = "Uno" }
        await sharing.finishWork()
        #expect(cloud.uploads.last?.saved == [first.id])
        #expect(try sharedTitles == ["Two", "Uno"])

        let id = second.id
        try session.delete(second)
        await sharing.finishWork()
        #expect(cloud.uploads.last?.saved == [] && cloud.uploads.last?.deleted == [id])
        #expect(try sharedTitles == ["Uno"])
    }

    @Test func startingAgainReturnsTheShareAndUploadsNothing() async throws {
        try log("One")
        try await start()
        try await start()
        #expect(cloud.count(.upload) == 1 && cloud.count(.start) == 1)
    }

    @Test func aFailedStartLeavesSharingOff() async throws {
        cloud.failures[.start] = .storageFull
        await #expect(throws: SharingError.storageFull) { try await sharing.start() }
        #expect(!isOn(sharing) && !isOn(relaunched()))
    }

    @Test func requestsDuringASyncLeadToExactlyOneMore() async throws {
        try log("One")
        cloud.stall(.upload)
        try await sharing.start()
        await cloud.waitUntilStalled(.upload)
        try log("Two")
        try log("Three")
        sharing.appDidBecomeActive()
        cloud.release(.upload)
        await sharing.finishWork()
        #expect(cloud.uploads.map(\.saved.count) == [1, 2])
        #expect(try sharedTitles == ["One", "Three", "Two"])
    }

    @Test func restoringOtherHistoryReplacesTheCopies() async throws {
        try log("Kept")
        let transfer = TransferStore(container: container, safetyCopies: SafetyCopies(folder: folder.appending(path: "Copies")))
        let backup = try await transfer.backup()
        try session.delete(try #require(try container.mainContext.fetch(FetchDescriptor<Workout>()).first))
        try log("Old 1")
        try log("Old 2")
        try await start()
        #expect(try sharedTitles == ["Old 1", "Old 2"])

        _ = try await transfer.restore(backup, mode: .replace)
        try session.reload()
        sharing.sync()
        await sharing.finishWork()
        #expect(try sharedTitles == ["Kept"])
    }

    // MARK: Failures

    @Test func aFailureBetweenBatchesContinuesWhereItStopped() async throws {
        for number in 1...5 { try log("\(number)") }
        cloud.batchSize = 2
        cloud.failsAfterBatches = (1, .offline)
        try await start()
        #expect(cloud.copies?.count == 2 && sharing.lastError == .offline && isOn(sharing))

        cloud.failsAfterBatches = nil
        sharing.appDidBecomeActive()
        await sharing.finishWork()
        #expect(cloud.uploads.map(\.saved.count) == [2, 2, 1])
        #expect(Set(cloud.uploads.flatMap(\.saved)).count == 5)
        #expect(sharing.lastError == nil)
    }

    @Test func aRelaunchContinuesWhereItStopped() async throws {
        for number in 1...2 { try log("\(number)") }
        let newest = try log("3")
        cloud.batchSize = 2
        cloud.failsAfterBatches = (1, .offline)
        try await start()
        cloud.failsAfterBatches = nil
        #expect(try sharedTitles == ["2", "3"])
        // Knows only what was stored by the time the upload failed.
        let next = relaunched()
        #expect(isOn(next) && next.lastUpload != nil)
        // One that did arrive is deleted.
        cloud.failures[.accountID] = .offline
        try session.delete(newest)
        await sharing.finishWork()
        cloud.failures = [:]

        next.appDidBecomeActive()
        await next.finishWork()
        #expect(try sharedTitles == ["1", "2"])
        // "2" was not sent again.
        #expect(cloud.uploads.last?.saved.count == 1)
    }

    @Test func waitsAsLongAsICloudAsksAndThenGoesOn() async throws {
        try log("One")
        cloud.failures[.upload] = .busy(retryAfter: 30)
        clock.duringWait = { [cloud] in cloud.failures = [:] }
        try await start()
        #expect(clock.waits == [30])
        #expect(try sharedTitles == ["One"])
        #expect(sharing.lastError == nil)
    }

    @Test func withoutATimeItWaitsForTheAppToBecomeActive() async throws {
        try log("One")
        cloud.failures[.upload] = .busy(retryAfter: nil)
        try await start()
        #expect(clock.waits.isEmpty && cloud.count(.upload) == 1 && sharing.lastError == .busy(retryAfter: nil))
        cloud.failures = [:]
        sharing.appDidBecomeActive()
        await sharing.finishWork()
        #expect(try sharedTitles == ["One"])
    }

    // MARK: Ending

    @Test func stoppingDeletesTheCopiesAndEndsTheUploadUnderWay() async throws {
        try log("One")
        cloud.stall(.upload)
        try await sharing.start()
        await cloud.waitUntilStalled(.upload)
        try await sharing.stop()
        #expect(cloud.copies == nil && cloud.uploads.isEmpty)
        #expect(isOff(sharing) && sharing.lastError == nil && !isOn(relaunched()))

        // From here on it is as if sharing had never been on.
        let calls = cloud.calls
        try log("Two")
        await sharing.finishWork()
        #expect(cloud.calls == calls)
    }

    @Test func ifStoppingFailsSharingGoesOn() async throws {
        try await start()
        cloud.failures[.stop] = .offline
        await #expect(throws: SharingError.offline) { try await sharing.stop() }
        #expect(isOn(sharing))
        try log("One")
        await sharing.finishWork()
        #expect(try sharedTitles == ["One"])
    }

    @Test func startingAfterStoppingUploadsEverythingAgain() async throws {
        try log("One")
        try await start()
        try await sharing.stop()
        try await start()
        #expect(try sharedTitles == ["One"])
    }

    @Test func endedOnAnotherDeviceTurnsItOffHere() async throws {
        try await start()
        cloud.copies = nil
        try log("One")
        await sharing.finishWork()
        #expect(isOff(sharing) && sharing.lastError == .notShared && !isOn(relaunched()))
        // The zone was not made again.
        #expect(cloud.copies == nil && cloud.count(.start) == 1)
        // Still told when the settings open.
        await sharing.refresh()
        #expect(isOff(sharing) && sharing.lastError == .notShared)
    }

    /// The old record must not claim that the copies are there.
    @Test func startingAfterItEndedElsewhereUploadsEverythingAgain() async throws {
        try log("One")
        try await start()
        cloud.copies = nil
        try await start()
        #expect(isOn(sharing))
        #expect(try sharedTitles == ["One"])
    }

    @Test func anotherAccountGetsNothing() async throws {
        try log("One")
        try await start()
        cloud.account = "someone else"
        cloud.copies = [:]
        try log("Two")
        await sharing.finishWork()
        #expect(cloud.copies == [:] && isOff(sharing) && !isOn(relaunched()))
    }

    @Test func stoppingLeavesAnotherAccountAlone() async throws {
        try await start()
        cloud.account = "someone else"
        cloud.copies = [:]
        try await sharing.stop()
        #expect(cloud.copies == [:] && isOff(sharing))
    }

    // MARK: Looking up

    @Test func anotherDeviceSharesButThisOneDoesNot() async throws {
        try log("One")
        cloud.copies = [:]
        await sharing.refresh()
        guard case .onOtherDevice(let share) = sharing.state else { return #expect(Bool(false), "Wrong state") }
        #expect(share.participants.count == 1)
        await sharing.finishWork()
        #expect(cloud.copies == [:])

        try await start()
        #expect(isOn(sharing))
        #expect(try sharedTitles == ["One"])
    }

    @Test func refreshTellsWhetherItIsOff() async throws {
        cloud.failures[.accountID] = .noAccount
        await sharing.refresh()
        #expect(!isOff(sharing) && sharing.lastError == .noAccount)
        cloud.failures = [:]
        await sharing.refresh()
        #expect(isOff(sharing) && sharing.lastError == nil)
    }

    @Test func anOldAnswerDoesNotTurnOffWhatWasJustStarted() async throws {
        cloud.stall(.ownShare)
        async let refresh: Void = sharing.refresh()
        await cloud.waitUntilStalled(.ownShare)
        try await start()
        cloud.copies = nil
        cloud.release(.ownShare)
        await refresh
        #expect(isOn(sharing))
    }
}
