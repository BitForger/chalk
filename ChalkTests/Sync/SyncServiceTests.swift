@testable import ChalkCore
import CloudKit
import Foundation
import SwiftData
import Testing
@testable import Chalk

@MainActor @Suite struct SyncServiceTests {
    let container: ModelContainer
    let library: ExerciseLibrary
    let settings = AppSettings(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())"))
    let system = System()

    /// What the service is told by the system, and what it does to it.
    @MainActor final class System {
        var status = CKAccountStatus.available
        var statusChecks = 0
        /// The newest version in iCloud. `nil` when iCloud cannot be asked.
        var newestVersion: Int? = SyncVersion.own
        var waits: [TimeInterval] = []
        var duringWait: (() async -> Void)?
        var widgetReloads = 0
        var shares = 0
        var failsSaving = false
    }

    struct DiskFull: Error {}

    init() throws {
        container = try ChalkStore.inMemory()
        library = try ExerciseLibrary(context: container.mainContext)
    }

    private func service(isRunning: Bool = true, isTurnedOn: Bool = true) throws -> SyncService {
        settings.syncsWithICloud = isTurnedOn
        let session = try WorkoutSessionStore(context: container.mainContext, defaults: nil) { [system] context in
            if system.failsSaving { throw DiskFull() }
            try context.save()
        }
        return SyncService(
            session: session, library: library, settings: settings, isRunning: isRunning,
            accountStatus: { [system] in
                system.statusChecks += 1
                return system.status
            },
            exchangeVersion: { [system] own in
                guard let newest = system.newestVersion else { throw CKError(.networkUnavailable) }
                system.newestVersion = max(newest, own)
                return max(newest, own)
            },
            wait: { [system] seconds in
                system.waits.append(seconds)
                let during = system.duringWait
                system.duringWait = nil
                await during?()
            },
            reloadWidgets: { [system] in system.widgetReloads += 1 },
            share: { [system] in system.shares += 1 })
    }

    private let date = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func start(_ sync: SyncService, _ kind: SyncEvent.Kind, id: UUID = UUID()) async {
        await sync.handle(.event(SyncEvent(id: id, kind: kind, stage: .started)))
    }

    private func end(
        _ sync: SyncService, _ kind: SyncEvent.Kind, _ stage: SyncEvent.Stage? = nil, id: UUID = UUID()
    ) async {
        await sync.handle(.event(SyncEvent(id: id, kind: kind, stage: stage ?? .succeeded(date))))
    }

    /// A workout as another device would send it.
    private func arrive(_ title: String, id: UUID = UUID(), startedAt: Date? = nil) throws {
        let context = ModelContext(container)
        let start = startedAt ?? date
        let workout = Workout(title: title, startedAt: start, endedAt: start.addingTimeInterval(600))
        workout.id = id
        context.insert(workout)
        try context.save()
    }

    private func storedTitles() throws -> [String] {
        try ModelContext(container).fetch(FetchDescriptor<Workout>()).map(\.title).sorted()
    }

    // MARK: Versions

    @Test func aNewerVersionElsewhereAsksForAnUpdateOnce() async throws {
        let sync = try service()
        system.newestVersion = SyncVersion.own + 1
        await sync.handle(.accountChanged)
        #expect(sync.needsUpdate && sync.showsUpdateNotice)
        sync.showsUpdateNotice = false
        await end(sync, .download)
        await sync.finishWork()
        await sync.handle(.accountChanged)
        #expect(sync.needsUpdate && !sync.showsUpdateNotice)
    }

    @Test(arguments: [nil, SyncVersion.own - 1, SyncVersion.own])
    func otherwiseNothingIsAsked(newest: Int?) async throws {
        let sync = try service()
        system.newestVersion = newest
        await sync.handle(.accountChanged)
        #expect(!sync.needsUpdate && !sync.showsUpdateNotice)
        #expect(system.newestVersion == newest.map { _ in SyncVersion.own })
    }

    /// The other device is updated while this one runs.
    @Test func whatArrivesMakesItAskAgain() async throws {
        let sync = try service()
        await sync.handle(.accountChanged)
        system.newestVersion = SyncVersion.own + 1
        await end(sync, .download)
        await sync.finishWork()
        #expect(sync.needsUpdate)
        // Another account, or sync turned off, says nothing about a newer device any more.
        system.newestVersion = SyncVersion.own
        await sync.handle(.accountChanged)
        #expect(!sync.needsUpdate)
    }

    @Test func withoutSyncNoVersionIsExchanged() async throws {
        let sync = try service(isRunning: false)
        system.newestVersion = SyncVersion.own + 1
        await sync.handle(.accountChanged)
        #expect(!sync.needsUpdate)
    }

    // MARK: State

    @Test(arguments: [
        (false, false, SyncService.State.off), (false, true, .problem(.notStarted)), (true, true, .syncing),
    ])
    func withoutASwitchOverTheStateIsWhatRuns(isRunning: Bool, isTurnedOn: Bool, state: SyncService.State) throws {
        #expect(try service(isRunning: isRunning, isTurnedOn: isTurnedOn).state == state)
    }

    @Test func changingTheSwitchIsStoredAndToldOnce() throws {
        let sync = try service(isRunning: false, isTurnedOn: false)
        var changes = 0
        sync.switchChanged = { changes += 1 }
        sync.isTurnedOn = true
        sync.isTurnedOn = true
        #expect(settings.syncsWithICloud && !sync.isRunning && changes == 1)
        sync.isSwitching = true
        #expect(sync.state == .switching(turningOn: true))
        sync.isSwitching = false
        sync.needsRelaunch = true
        #expect(sync.state == .waitingForRelaunch(turningOn: true))
    }

    /// What was known about the store before says nothing about the one opened anew.
    @Test func aRestartForgetsTheLastSync() async throws {
        let sync = try service()
        await end(sync, .download)
        #expect(sync.state == .upToDate(date) && sync.mayDeleteSharedCopies)
        sync.restart(isRunning: true, following: nil)
        #expect(sync.state == .syncing && !sync.mayDeleteSharedCopies)
    }

    /// Running with the switch off still uploads until the store is opened anew.
    @Test(arguments: [(false, false, false), (false, true, true), (true, false, true), (true, true, true)])
    func aReplaceCanReachOtherDevicesUnlessSyncIsOffAllOver(isRunning: Bool, isTurnedOn: Bool, reaches: Bool) throws {
        #expect(try service(isRunning: isRunning, isTurnedOn: isTurnedOn).reachesOtherDevices == reaches)
    }

    @Test func aFailedStartIsAProblemUntilTheSwitchIsOff() throws {
        let sync = try service(isRunning: false)
        #expect(sync.state == .problem(.notStarted))
        sync.isTurnedOn = false
        #expect(sync.state == .off)
    }

    @Test func itIsUpToDateOnceNothingRuns() async throws {
        let sync = try service()
        let (setup, upload) = (UUID(), UUID())
        await start(sync, .setup, id: setup)
        await end(sync, .setup, id: setup)
        #expect(sync.state == .syncing, "Nothing has been downloaded or uploaded yet")
        await end(sync, .download, .succeeded(date))
        #expect(sync.state == .upToDate(date))
        await start(sync, .upload, id: upload)
        #expect(sync.state == .syncing)
        await end(sync, .upload, .succeeded(date + 60), id: upload)
        #expect(sync.state == .upToDate(date + 60))
    }

    @Test func aProblemStaysUntilThatStepSucceeds() async throws {
        let sync = try service()
        await end(sync, .download)
        await end(sync, .upload, .failed(.offline))
        #expect(sync.state == .problem(.iCloud(.offline)))
        await end(sync, .download)
        #expect(sync.state == .problem(.iCloud(.offline)))
        await end(sync, .upload, .succeeded(date + 60))
        #expect(sync.state == .upToDate(date + 60))
    }

    @Test func aCancelledStepIsNoProblem() async throws {
        let sync = try service()
        await end(sync, .download)
        await end(sync, .upload, .failed(nil))
        #expect(sync.state == .upToDate(date))
    }

    @Test(arguments: [(CKAccountStatus.noAccount, SharingError.noAccount), (.restricted, .restricted)])
    func anAccountThatCannotSyncIsAProblem(status: CKAccountStatus, problem: SharingError) async throws {
        let sync = try service()
        await end(sync, .download)
        system.status = status
        await sync.handle(.accountChanged)
        #expect(sync.state == .problem(.iCloud(problem)))
        system.status = .available
        await sync.handle(.accountChanged)
        // What was synced belonged to the earlier account.
        #expect(sync.state == .syncing)
    }

    @Test func copiesForPartnersWaitForADownloadSinceTheLastAccountChange() async throws {
        let sync = try service()
        #expect(!sync.mayDeleteSharedCopies)
        await end(sync, .setup)
        await end(sync, .upload)
        await end(sync, .download, .failed(.offline))
        #expect(!sync.mayDeleteSharedCopies)
        await end(sync, .download)
        #expect(sync.mayDeleteSharedCopies)
        await sync.handle(.accountChanged)
        #expect(!sync.mayDeleteSharedCopies)
        await end(sync, .download)
        #expect(sync.mayDeleteSharedCopies)
    }

    @Test func withSyncOffNothingIsAskedOrDone() async throws {
        let sync = try service(isRunning: false, isTurnedOn: false)
        sync.follow(AsyncStream { $0.yield(.accountChanged); $0.finish() })
        await end(sync, .download)
        await sync.handle(.accountChanged)
        await sync.finishWork()
        #expect(system.statusChecks == 0 && system.waits.isEmpty && system.widgetReloads == 0 && system.shares == 0)
        #expect(sync.mayDeleteSharedCopies && sync.state == .off)
    }

    // MARK: Taking in changes

    @Test func aBurstOfDownloadsIsTakenInOnce() async throws {
        let sync = try service()
        let id = UUID()
        try arrive("Twice", id: id, startedAt: date + 0.001)
        try arrive("Twice", id: id, startedAt: date + 0.002)
        system.duringWait = { await end(sync, .download) }
        await end(sync, .download)
        await end(sync, .download)
        await sync.finishWork()
        #expect(system.waits == [1])
        #expect(system.widgetReloads == 1 && system.shares == 1)
        #expect(try storedTitles() == ["Twice"])

        await end(sync, .download, .failed(.offline))
        await sync.finishWork()
        #expect(system.widgetReloads == 2 && system.shares == 2)
    }

    @Test func uploadsAndSetupAreNotTakenIn() async throws {
        let sync = try service()
        await end(sync, .setup)
        await end(sync, .upload)
        await start(sync, .download)
        await sync.finishWork()
        #expect(system.widgetReloads == 0)
    }

    @Test func aDownloadedExercisePreferenceAppears() async throws {
        let sync = try service()
        let context = ModelContext(container)
        let preference = ExercisePreference(exerciseID: "Plank")
        preference.note = "Elbows"
        context.insert(preference)
        try context.save()
        #expect(library.note(for: "Plank") == "")
        await end(sync, .download)
        await sync.finishWork()
        #expect(library.note(for: "Plank") == "Elbows")
    }

    @Test func nothingIsTakenInWhileABackupReplacesTheData() async throws {
        let sync = try service()
        sync.isReplacingData = true
        await end(sync, .download)
        await sync.finishWork()
        #expect(system.widgetReloads == 0)
        sync.isReplacingData = false
        await sync.finishWork()
        #expect(system.widgetReloads == 1)
    }

    @Test func aReplaceThatBeginsDuringTheWaitPutsItOff() async throws {
        let sync = try service()
        system.duringWait = { sync.isReplacingData = true }
        await end(sync, .download)
        await sync.finishWork()
        #expect(system.widgetReloads == 0)
        sync.isReplacingData = false
        await sync.finishWork()
        #expect(system.widgetReloads == 1)
    }

    @Test func aFailedSaveIsReportedAndTheRestStillHappens() async throws {
        let sync = try service()
        let id = UUID()
        try arrive("Twice", id: id, startedAt: date + 0.001)
        try arrive("Twice", id: id, startedAt: date + 0.002)
        system.failsSaving = true
        await end(sync, .download)
        await sync.finishWork()
        #expect(sync.error is SaveError)
        #expect(system.widgetReloads == 1 && system.shares == 1)
    }
}
