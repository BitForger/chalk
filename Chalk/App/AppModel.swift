import ChalkCore
import Foundation
import Observation
import OSLog
import SwiftData
import UIKit

/// Creates the long-lived objects and connects them. Views read these from the environment.
@Observable
final class AppModel {
    private(set) var container: ModelContainer
    /// The tabs make way while the store is opened anew (see `applySyncSwitch`).
    private(set) var isReopeningStore = false
    let session: WorkoutSessionStore
    let library: ExerciseLibrary
    let settings: AppSettings
    let plates: PlateSettings
    let restTimer: RestTimer
    let router: AppRouter
    let health: HealthService
    let cycle: CycleService
    let cyclePrompt: CyclePrompt
    let liveActivity: LiveActivityService?
    let watch: WatchService
    let sync: SyncService
    let sharing: SharingService
    let following: FollowingService
    let unsavedRoutines: UnsavedRoutineStore
    /// What was being edited when the app was closed. Home opens it once.
    var routineToResume: UnsavedRoutine.Source?
    /// Set when the last workout was discarded but that is not stored yet. Home says so.
    var discardError: (any Error)?

    /// Without a `cycleReader`, cycle data is read from Apple Health.
    /// Without `unsavedRoutines`, a temporary store gets a folder of its own for them.
    /// Without a `sharingCloud`, workouts are shared through iCloud, but never those of a temporary store.
    /// `isSyncing` says that `container` syncs with iCloud, and `syncNotices` then tells what the sync does.
    /// Without `reopenStore`, a changed switch opens the same file without iCloud, and only acts as if it synced.
    /// The Live Activity is off unless asked for, and tests must not ask. On a new simulator iOS starts an app that
    /// uses them once more, to hand it a push token. A test that launches the app at that moment gets that copy
    /// of it, without its arguments, or hangs.
    init(
        container: ModelContainer, settings: AppSettings, cycleReader: (any CycleReading)? = nil,
        showsLiveActivity: Bool = false, unsavedRoutines: UnsavedRoutineStore? = nil,
        sharingCloud: (any SharingCloud)? = nil, isSyncing: Bool = false,
        syncNotices: AsyncStream<SyncNotice>? = nil, reopenStore: StoreOpener? = nil
    ) throws {
        self.container = container
        self.settings = settings
        openStore = reopenStore ?? Self.reopenWithoutICloud
        // A temporary store must not mix its timer and counters with those of the real one.
        let isTemporary = container.configurations.contains {
            $0.isStoredInMemoryOnly || $0.url.path().hasPrefix(URL.temporaryDirectory.path())
        }
        // With sync, the store also holds the workouts other devices have in progress. This one remembers its own.
        session = try WorkoutSessionStore(context: container.mainContext, defaults: isTemporary ? nil : .standard)
        library = try ExerciseLibrary(context: container.mainContext)
        restTimer = isTemporary
            ? RestTimer(settings: settings, defaults: UserDefaults(suiteName: "chalk.temporary.\(UUID())"))
            : RestTimer(settings: settings)
        plates = PlateSettings(defaults: isTemporary ? UserDefaults(suiteName: "chalk.temporary.\(UUID())") : .standard)
        router = AppRouter()
        self.unsavedRoutines = unsavedRoutines ?? (isTemporary
            ? UnsavedRoutineStore(folder: .temporaryDirectory.appending(path: "Unsaved Routines \(UUID())"))
            : UnsavedRoutineStore())
        // Straight back to the set after iOS closed the app during a workout.
        router.isWorkoutOpen = session.active != nil
        // Not over a workout. The draft stays, and opens where it was started.
        routineToResume = session.active == nil ? self.unsavedRoutines.newest()?.source : nil
        health = HealthService(session: session, settings: settings)
        cycle = CycleService(
            settings: settings, reader: cycleReader ?? HealthKitCycleReader(),
            defaults: isTemporary ? nil : .standard)
        cyclePrompt = CyclePrompt(cycle: cycle)
        liveActivity = showsLiveActivity
            ? LiveActivityService(session: session, restTimer: restTimer, settings: settings, library: library) : nil
        watch = WatchService(session: session, library: library, restTimer: restTimer, settings: settings, health: health)
        let cloud: any SharingCloud = sharingCloud ?? (isTemporary ? SignedOutCloud() : CloudKitSharing())
        let sharingFolder = isTemporary
            ? URL.temporaryDirectory.appending(path: "Sharing \(UUID())", directoryHint: .isDirectory)
            : URL.applicationSupportDirectory.appending(path: "Sharing", directoryHint: .isDirectory)
        sharing = SharingService(container: container, cloud: cloud, folder: sharingFolder)
        following = FollowingService(
            cloud: cloud, folder: sharingFolder.appending(path: "Partners", directoryHint: .isDirectory))
        sync = SyncService(
            session: session, library: library, settings: settings, isRunning: isSyncing,
            // A temporary store only pretends to sync, and has no account to ask about.
            accountStatus: isTemporary ? { .available } : SyncService.iCloudAccountStatus,
            exchangeVersion: isTemporary ? Self.pretendToExchangeVersion : { try await SyncVersion.exchangeWithICloud($0) },
            share: { [sharing, watch] in
                watch.storeDidChange()
                sharing.sync()
            })
        sharing.mayDeleteCopies = { [weak sync] in sync?.mayDeleteSharedCopies ?? true }
        session.add(observer: restTimer)
        session.add(observer: watch)
        session.add(observer: health)
        if let liveActivity { session.add(observer: liveActivity) }
        session.add(observer: cyclePrompt)
        session.add(observer: sharing)
        sync.switchChanged = { [weak self] in self?.applySyncSwitch() }
        if let syncNotices { sync.follow(syncNotices) }
    }

    private static func pretendToExchangeVersion(_ own: Int) async throws -> Int {
        #if DEBUG
        if SyncSample.mode == "outdated" { return own + 1 }
        #endif
        return own
    }

    // MARK: Turning sync on and off

    /// Opens the store for what the switch says now, with what iCloud reports about it. Gets the container in use.
    typealias StoreOpener = (AppSettings, ModelContainer) throws -> (LaunchStore, AsyncStream<SyncNotice>?)

    @ObservationIgnored private let openStore: StoreOpener
    @ObservationIgnored private var switching: Task<Void, Never>?
    /// The container that synced last. It goes on syncing until nothing holds it any more.
    @ObservationIgnored private weak var lastSyncing: ModelContainer?
    /// How long work that still reads the old store may take to finish.
    @ObservationIgnored var releaseTimeout = Duration.seconds(5)

    /// Opens the store anew, with or without iCloud, whenever it does not match the switch. SwiftData cannot change that
    /// for an open store. The services stay, so the watch, the rest timer and a workout in progress carry on.
    private func applySyncSwitch() {
        guard !sync.isSwitching else { return } // `followSyncSwitch` sees the change.
        sync.isSwitching = true
        switching = Task {
            await followSyncSwitch()
            sync.isSwitching = false
        }
    }

    private func followSyncSwitch() async {
        var wanted: Bool
        repeat {
            wanted = sync.isTurnedOn
            // Two containers must never sync one file.
            if wanted, await !isLastSyncGone() { return sync.needsRelaunch = true }
            if wanted != sync.isRunning { await reopenStore() }
            // Signing out of iCloud would still empty the store as long as the old one syncs.
            let isGone = await isLastSyncGone()
            sync.needsRelaunch = !sync.isRunning && !isGone
        } while sync.isTurnedOn != wanted
    }

    /// Waits until the store is what the switch says.
    func finishSwitching() async { await switching?.value }

    private func reopenStore() async {
        isReopeningStore = true
        defer { isReopeningStore = false }
        // Lets SwiftUI take the tabs down, which show models of the old store. A backup that replaces all data ends first.
        repeat { try? await Task.sleep(for: .milliseconds(300)) } while sync.isReplacingData
        // Switched back meanwhile. Opening now would make a second container that syncs.
        guard sync.isTurnedOn != sync.isRunning else { return }
        // From here on without a pause, so that nothing is saved to the old store any more.
        do {
            try session.saveIfNeeded()
            let old = container
            let (store, notices) = try openStore(settings, old)
            try session.move(to: store.container)
            do { try library.move(to: store.container) } catch {
                try session.move(to: old)
                throw error
            }
            lastSyncing = sync.isRunning && store.container !== old ? old : nil
            sharing.container = store.container
            container = store.container
            sync.restart(isRunning: store.isSyncing, following: notices)
        } catch {
            sync.revertSwitch()
            sync.error = error
        }
    }

    private func isLastSyncGone() async -> Bool {
        let deadline = ContinuousClock.now + releaseTimeout
        while lastSyncing != nil, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(50)) }
        return lastSyncing == nil
    }

    private static func reopenWithoutICloud(
        _ settings: AppSettings, _ current: ModelContainer
    ) throws -> (LaunchStore, AsyncStream<SyncNotice>?) {
        // One in memory would come back empty.
        let file = current.configurations.first { !$0.isStoredInMemoryOnly }?.url
        let container = try file.map(ChalkStore.container(at:)) ?? current
        var notices: AsyncStream<SyncNotice>?
        #if DEBUG
        if settings.syncsWithICloud, SyncSample.mode != nil { notices = SyncSample.notices(changing: container) }
        #endif
        return (LaunchStore(container: container, isSyncing: settings.syncsWithICloud), notices)
    }

    // MARK: Starting a workout

    func start(_ routine: Routine) throws { try startAndOpen { try session.start(routine) } }

    func startEmpty() throws { try startAndOpen { try session.startEmpty(title: WorkoutTitle.byTime(of: .now)) } }

    /// Starts a workout with the exercises and sets of a finished one.
    func startAgain(_ workout: Workout) throws { try startAndOpen { try session.startRepeat(of: workout) } }

    /// Opens the workout's screen even if saving it failed, because the session keeps it and tries again.
    private func startAndOpen(_ start: () throws -> Void) throws {
        let before = session.active?.id
        defer {
            if let started = session.active?.id, started != before {
                discardError = nil
                router.isWorkoutOpen = true
            }
        }
        try start()
    }

    /// Debug launch arguments:
    /// `-in-memory` starts empty and saves nothing, `-sample-data` fills an empty store,
    /// `-store-sample-data` fills it with the data in the App Store pictures instead,
    /// `-sample-plan` adds a plan with a workout already done,
    /// `-skip-onboarding` goes straight to the app,
    /// `-ui-testing` turns off UIKit's animations and the Live Activity,
    /// `-figure-gallery` shows every exercise figure instead of the app (see `ChalkApp`),
    /// `-unsaved-routines <name>`, with `-in-memory`, keeps routines being edited for the next launch with that name,
    /// `-cycle-sample period` or `soon`, with `-in-memory`, turns cycle suggestions on with made-up data,
    /// `-sharing-sample`, with `-in-memory`, follows a made-up training partner and shares without iCloud,
    /// `-sync-sample`, with `-in-memory`, acts as if iCloud Sync ran and changes arrive (see `SyncSample`),
    /// `-initialize-cloud-schema` creates the CloudKit record types and quits (see `CloudSchema`).
    static func launch() throws -> AppModel {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-initialize-cloud-schema") { CloudSchema.initializeAndExit() }
        let isUITesting = arguments.contains("-ui-testing")
        if isUITesting { UIView.setAnimationsEnabled(false) }
        // Unit tests run inside the app, which has no arguments then.
        let isUnitTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let isTemporary = arguments.contains("-in-memory")
        let settings = isTemporary
            ? AppSettings(defaults: UserDefaults(suiteName: "chalk.temporary.\(UUID())"))
            : AppSettings()
        // Tests and previews must stay out of iCloud, whatever the switch says.
        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != nil
        var store: LaunchStore
        var syncNotices: AsyncStream<SyncNotice>?
        var reopenStore: StoreOpener?
        if isTemporary {
            store = LaunchStore(container: try SyncSample.isOnDisk
                ? SyncSample.onDiskContainer() : ChalkStore.inMemory())
        } else if isUITesting || isUnitTesting || isPreview {
            store = LaunchStore(container: try ChalkStore.shared())
        } else {
            (store, syncNotices) = try openStore(settings)
            reopenStore = { settings, _ in try openStore(settings) }
        }
        let container = store.container
        if isTemporary, SyncSample.mode != nil {
            settings.syncsWithICloud = true
            store.isSyncing = true
            syncNotices = SyncSample.notices(changing: container)
        }
        if arguments.contains("-sample-data") { try SampleData.fill(container.mainContext) }
        if arguments.contains("-store-sample-data") { try SampleData.fillForStore(container.mainContext) }
        if arguments.contains("-sample-plan") { try SampleData.fillPlan(container.mainContext) }
        try PlanReviewSample.fillIfAsked(container.mainContext)
        if arguments.contains("-skip-onboarding") { settings.hasFinishedOnboarding = true }
        // Never with the real store, whose settings and Health data are the user's.
        let cycleReader = isTemporary ? CycleSampleReader(arguments: arguments) : nil
        if cycleReader != nil { settings.usesCycleData = true }
        var unsavedRoutines: UnsavedRoutineStore?
        if isTemporary, let index = arguments.firstIndex(of: "-unsaved-routines"), index + 1 < arguments.count {
            unsavedRoutines = UnsavedRoutineStore(
                folder: .temporaryDirectory.appending(path: "Unsaved Routines \(arguments[index + 1])"))
        }
        // The store is the real one in unit tests, but iCloud must stay out of them.
        var sharingCloud: (any SharingCloud)? = isUnitTesting ? SignedOutCloud() : nil
        let isSharingSample = isTemporary && arguments.contains("-sharing-sample")
        if isSharingSample { sharingCloud = SampleSharingCloud() }
        let model = try AppModel(
            container: container, settings: settings, cycleReader: cycleReader,
            showsLiveActivity: !isUITesting && !isUnitTesting, unsavedRoutines: unsavedRoutines,
            sharingCloud: sharingCloud, isSyncing: store.isSyncing, syncNotices: syncNotices,
            reopenStore: reopenStore)
        // As if the partner had been followed for a while.
        if isSharingSample { Task { await model.following.refresh() } }
        return model
        #else
        let settings = AppSettings()
        let (store, syncNotices) = try openStore(settings)
        return try AppModel(
            container: store.container, settings: settings, showsLiveActivity: true, isSyncing: store.isSyncing,
            syncNotices: syncNotices, reopenStore: { settings, _ in try openStore(settings) })
        #endif
    }

    /// The user's store, synced with iCloud when they want that.
    private static func openStore(_ settings: AppSettings) throws -> (LaunchStore, AsyncStream<SyncNotice>?) {
        let syncNotices = settings.syncsWithICloud ? SyncNotice.fromCloudKit() : nil
        let store = try LaunchStore.open(settings: settings, container: ChalkStore.shared(syncs:)) {
            try ChalkStore.prepareForSync($0, stampsDates: $1, plateSettings: PlateSettings().record)
        }
        if let failure = store.failure {
            Logger(subsystem: "dev.bitforger.chalk", category: "Sync").error("Opened without sync: \(failure)")
        }
        return (store, syncNotices)
    }
}
