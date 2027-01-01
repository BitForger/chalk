import ChalkCore
import CloudKit
import Combine
import Foundation
import Observation
import SwiftData
import WidgetKit

/// Follows iCloud Sync: what it is doing, and what has to happen after it brought changes from another device.
///
/// SwiftData does the syncing itself. While this launch does not sync, nothing here runs or calls iCloud.
@Observable
final class SyncService {
    enum State: Equatable {
        case off
        /// The switch was changed, which applies at the next launch.
        case waitingForRelaunch(turningOn: Bool)
        case syncing
        /// With the time of the last download or upload.
        case upToDate(Date)
        case problem(SyncProblem)
    }

    /// The switch. `isRunning` only follows at the next launch.
    var isTurnedOn: Bool {
        get { settings.syncsWithICloud }
        set { settings.syncsWithICloud = newValue }
    }

    /// Whether replacing all data here can replace it on the user's other devices: this launch syncs, or a later
    /// one may upload what changed.
    var reachesOtherDevices: Bool { isRunning || isTurnedOn }

    /// Posted once changes from iCloud are taken in. CloudKit's import posts no `ModelContext.didSave`.
    static let didTakeIn = Notification.Name("SyncService.didTakeIn")

    /// Whether this launch syncs.
    let isRunning: Bool

    var state: State {
        guard isRunning else {
            if !isTurnedOn { return .off }
            return didFailToStart ? .problem(.notStarted) : .waitingForRelaunch(turningOn: true)
        }
        if !isTurnedOn { return .waitingForRelaunch(turningOn: false) }
        if let accountProblem { return .problem(.iCloud(accountProblem)) }
        if !runningEvents.isEmpty { return .syncing }
        if let error = SharingError.mostTelling(of: Array(problems.values), zone: .own) as? SharingError {
            return .problem(.iCloud(error))
        }
        return lastSync.map(State.upToDate) ?? .syncing
    }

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

    @ObservationIgnored private var hasDownloaded = false
    @ObservationIgnored private var isTakingInNeeded = false
    @ObservationIgnored private var takingIn: Task<Void, Never>?

    @ObservationIgnored private let session: WorkoutSessionStore
    @ObservationIgnored private let library: ExerciseLibrary
    @ObservationIgnored private let settings: AppSettings
    private let didFailToStart: Bool
    @ObservationIgnored private let accountStatus: () async throws -> CKAccountStatus
    @ObservationIgnored private let wait: (TimeInterval) async -> Void
    @ObservationIgnored private let reloadWidgets: () -> Void
    @ObservationIgnored private let share: () -> Void

    /// `wait` passes the time in which the downloads of one burst arrive.
    init(
        session: WorkoutSessionStore, library: ExerciseLibrary, settings: AppSettings, isRunning: Bool,
        didFailToStart: Bool = false,
        accountStatus: @escaping () async throws -> CKAccountStatus,
        wait: @escaping (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
        reloadWidgets: @escaping () -> Void = { WidgetCenter.shared.reloadAllTimelines() },
        share: @escaping () -> Void
    ) {
        self.session = session
        self.library = library
        self.settings = settings
        self.isRunning = isRunning
        self.didFailToStart = didFailToStart
        self.accountStatus = accountStatus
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
        Task { await checkAccount() }
        Task { [weak self] in
            for await notice in notices { await self?.handle(notice) }
        }
    }

    func handle(_ notice: SyncNotice) async {
        guard isRunning else { return }
        switch notice {
        case .event(let event):
            handle(event)
        case .accountChanged:
            hasDownloaded = false
            lastSync = nil
            problems = [:]
            await checkAccount()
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

    // MARK: Taking in changes

    private func takeInIfNeeded() {
        guard isTakingInNeeded, !isReplacingData, takingIn == nil else { return }
        takingIn = Task {
            await wait(1)
            takingIn = nil
            guard !isReplacingData else { return }
            isTakingInNeeded = false
            takeIn()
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
