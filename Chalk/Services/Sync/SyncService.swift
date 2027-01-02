import ChalkCore
import CloudKit
import Combine
import Foundation
import Observation
import SwiftData
import WidgetKit

/// Follows iCloud Sync: what it is doing, and what has to happen after it brought changes from another device.
///
/// SwiftData does the syncing itself. While the store does not sync, nothing here runs or calls iCloud.
@Observable
final class SyncService {
    enum State: Equatable {
        case off
        /// The switch was changed, and the store is being opened anew.
        case switching(turningOn: Bool)
        /// Something still holds the store that synced. Only closing the app is sure to end that.
        case waitingForRelaunch(turningOn: Bool)
        case syncing
        /// With the time of the last download or upload.
        case upToDate(Date)
        case problem(SyncProblem)
    }

    /// The switch. `isRunning` follows once `AppModel` has opened the store anew.
    var isTurnedOn: Bool {
        get { settings.syncsWithICloud }
        set {
            guard newValue != settings.syncsWithICloud else { return }
            settings.syncsWithICloud = newValue
            switchChanged()
        }
    }

    /// Set by `AppModel`.
    @ObservationIgnored var switchChanged: () -> Void = {}

    /// While the store is opened anew.
    var isSwitching = false
    /// Whether the store that synced is still held although it should be gone.
    var needsRelaunch = false

    /// Whether replacing all data here can replace it on the user's other devices: the store syncs, or may later
    /// upload what changed.
    var reachesOtherDevices: Bool { isRunning || isTurnedOn || needsRelaunch }

    /// Posted once changes from iCloud are taken in. CloudKit's import posts no `ModelContext.didSave`.
    static let didTakeIn = Notification.Name("SyncService.didTakeIn")

    /// Whether the store syncs.
    private(set) var isRunning: Bool

    var state: State {
        if isSwitching { return .switching(turningOn: isTurnedOn) }
        if needsRelaunch { return .waitingForRelaunch(turningOn: isTurnedOn) }
        guard isRunning else { return isTurnedOn ? .problem(.notStarted) : .off }
        if let accountProblem { return .problem(.iCloud(accountProblem)) }
        if !runningEvents.isEmpty { return .syncing }
        if let error = SharingError.mostTelling(of: Array(problems.values), zone: .own) as? SharingError {
            return .problem(.iCloud(error))
        }
        return lastSync.map(State.upToDate) ?? .syncing
    }

    /// Whether another device syncs with a newer version of the store. Its new values do not arrive here.
    private(set) var needsUpdate = false
    /// Set once per launch when `needsUpdate` is found out. `RootView` shows it.
    var showsUpdateNotice = false

    /// What went wrong while taking in changes from iCloud. `RootView` shows it.
    var error: (any Error)?

    /// Set while a backup replaces all data. What arrives meanwhile is taken in afterwards.
    var isReplacingData = false { didSet { takeInIfNeeded() } }

    /// After signing in to iCloud again, the store is empty until the first download is done. Until then a missing
    /// workout says nothing, and no copy that training partners have may be deleted for it.
    var mayDeleteSharedCopies: Bool { !isRunning || hasDownloaded }

    private var runningEvents: Set<UUID> = []
    /// The latest failure of each kind of step that has not succeeded since.
    private var problems: [SyncEvent.Kind: SharingError] = [:]
    private var accountProblem: SharingError?
    private var lastSync: Date?

    @ObservationIgnored private var hasShownUpdateNotice = false
    @ObservationIgnored private var hasDownloaded = false
    @ObservationIgnored private var isTakingInNeeded = false
    @ObservationIgnored private var takingIn: Task<Void, Never>?
    @ObservationIgnored private var following: Task<Void, Never>?

    @ObservationIgnored private let session: WorkoutSessionStore
    @ObservationIgnored private let library: ExerciseLibrary
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let accountStatus: () async throws -> CKAccountStatus
    @ObservationIgnored private let exchangeVersion: (Int) async throws -> Int
    @ObservationIgnored private let wait: (TimeInterval) async -> Void
    @ObservationIgnored private let reloadWidgets: () -> Void
    @ObservationIgnored private let share: () -> Void

    /// `exchangeVersion` tells the other devices the version of this one, and returns the newest (see `SyncVersion`).
    /// `wait` passes the time in which the downloads of one burst arrive.
    init(
        session: WorkoutSessionStore, library: ExerciseLibrary, settings: AppSettings, isRunning: Bool,
        accountStatus: @escaping () async throws -> CKAccountStatus,
        exchangeVersion: @escaping (Int) async throws -> Int,
        wait: @escaping (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
        reloadWidgets: @escaping () -> Void = { WidgetCenter.shared.reloadAllTimelines() },
        share: @escaping () -> Void
    ) {
        self.session = session
        self.library = library
        self.settings = settings
        self.isRunning = isRunning
        self.accountStatus = accountStatus
        self.exchangeVersion = exchangeVersion
        self.wait = wait
        self.reloadWidgets = reloadWidgets
        self.share = share
    }

    static func iCloudAccountStatus() async throws -> CKAccountStatus {
        try await CKContainer(identifier: ChalkStore.cloudContainer).accountStatus()
    }

    /// Asks about the account now, and handles what the system reports from here on.
    func follow(_ notices: AsyncStream<SyncNotice>) {
        guard isRunning else { return }
        Task {
            await checkAccount()
            await checkVersion()
        }
        following = Task { [weak self] in
            for await notice in notices { await self?.handle(notice) }
        }
    }

    /// Starts over with a store that was opened anew. What was known about the last one's sync says nothing about it.
    func restart(isRunning: Bool, following notices: AsyncStream<SyncNotice>?) {
        following?.cancel()
        following = nil
        self.isRunning = isRunning
        hasDownloaded = false
        lastSync = nil
        runningEvents = []
        problems = [:]
        accountProblem = nil
        needsUpdate = false
        if let notices { follow(notices) }
    }

    /// Puts the switch back to what the store does, after it could not be opened anew.
    func revertSwitch() { settings.syncsWithICloud = isRunning }

    func handle(_ notice: SyncNotice) async {
        guard isRunning else { return }
        switch notice {
        case .event(let event):
            handle(event)
        case .accountChanged:
            hasDownloaded = false
            lastSync = nil
            problems = [:]
            needsUpdate = false
            await checkAccount()
            await checkVersion()
        }
    }

    private func handle(_ event: SyncEvent) {
        switch event.stage {
        case .started:
            runningEvents.insert(event.id)
            return
        case .succeeded(let date):
            runningEvents.remove(event.id)
            problems[event.kind] = nil
            problems[.setup] = nil
            if event.kind != .setup { lastSync = date }
            if event.kind == .download { hasDownloaded = true }
        case .failed(let problem):
            runningEvents.remove(event.id)
            problems[event.kind] = problem
        }
        // A download that failed may have brought part of the changes.
        if event.kind == .download {
            isTakingInNeeded = true
            takeInIfNeeded()
        }
    }

    private func checkAccount() async {
        // If iCloud cannot be asked, the events still tell.
        guard let status = try? await accountStatus() else { return }
        accountProblem = switch status {
        case .noAccount: .noAccount
        case .restricted: .restricted
        case .temporarilyUnavailable: .busy(retryAfter: nil)
        default: nil
        }
    }

    private func checkVersion() async {
        // If iCloud cannot be asked now, the next download asks again.
        guard isRunning, !needsUpdate, let newest = try? await exchangeVersion(SyncVersion.own),
              isRunning, newest > SyncVersion.own, !needsUpdate else { return }
        needsUpdate = true
        guard !hasShownUpdateNotice else { return }
        hasShownUpdateNotice = true
        showsUpdateNotice = true
    }

    // MARK: Taking in changes

    private func takeInIfNeeded() {
        guard isTakingInNeeded, !isReplacingData, takingIn == nil else { return }
        takingIn = Task {
            await wait(1)
            takingIn = nil
            guard !isReplacingData else { return }
            isTakingInNeeded = false
            takeIn()
            // What arrived may come from a device that was just updated.
            await checkVersion()
        }
    }

    /// Waits until what has arrived is taken in.
    func finishWork() async {
        while let takingIn { await takingIn.value }
    }

    private func takeIn() {
        // Each on its own: after a failed save the screens still have to show what arrived.
        attempt { try session.tidy() }
        attempt { try session.reload() }
        attempt { try library.reload() }
        StoreChanges.show()
        NotificationCenter.default.post(name: Self.didTakeIn, object: self)
        reloadWidgets()
        share()
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error }
    }
}

extension NotificationCenter {
    /// For screens that read the store by themselves: saves, and what iCloud brought.
    var storeChanges: some Combine.Publisher<Notification, Never> {
        publisher(for: ModelContext.didSave).merge(with: publisher(for: SyncService.didTakeIn))
    }
}
