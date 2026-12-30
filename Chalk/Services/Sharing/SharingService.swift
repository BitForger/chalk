import ChalkCore
import Foundation
import Observation
import SwiftData
import UIKit

/// Keeps the copies of the user's finished workouts in iCloud up to date for their training partners.
///
/// There is no queue of changes. Every sync compares the stored workouts with what this device has uploaded, and
/// sends the difference, so a sync that was missed or cut short is made up for by the next one.
///
/// Without a record this device does not share, and nothing here calls iCloud unless the user asks.
@Observable
final class SharingService: WorkoutObserver {
    enum State {
        /// iCloud has not been asked yet.
        case unknown
        case off
        /// Another device of the user shares. This one uploads nothing until sharing is started here too.
        case onOtherDevice(OwnShare)
        /// `nil` until iCloud has told who takes part.
        case on(OwnShare?)
    }

    private enum Lookup {
        case notYet, nothing
        case share(OwnShare)
    }

    var state: State {
        switch (record, lookup) {
        case (.some, .share(let share)): .on(share)
        case (.some, _): .on(nil)
        case (nil, .notYet): .unknown
        case (nil, .nothing): .off
        case (nil, .share(let share)): .onOtherDevice(share)
        }
    }

    /// When something last arrived in iCloud.
    var lastUpload: Date? { record?.lastUpload }
    /// `.notShared` after sharing ended without the user ending it here. Other errors go once things work again.
    private(set) var lastError: SharingError?
    var isWorking: Bool { activities > 0 }

    private var record: SharingRecord?
    private var lookup = Lookup.notYet
    private var activities = 0

    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let cloud: any SharingCloud
    @ObservationIgnored private let file: SharingRecordFile
    @ObservationIgnored private let wait: (TimeInterval) async -> Void
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var isSyncNeeded = false
    @ObservationIgnored private var isStopping = false
    /// Whether `record` is newer than its file.
    @ObservationIgnored private var isRecordUnsaved = false
    /// Goes up when sharing starts or ends, which makes an answer still on its way outdated.
    @ObservationIgnored private var generation = 0

    /// For the app: also syncs when it becomes active.
    convenience init(container: ModelContainer, cloud: any SharingCloud, folder: URL) {
        self.init(container: container, cloud: cloud, folder: folder) { try? await Task.sleep(for: .seconds($0)) }
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// `wait` passes the time iCloud asks for.
    init(
        container: ModelContainer, cloud: any SharingCloud, folder: URL,
        wait: @escaping (TimeInterval) async -> Void
    ) {
        self.container = container
        self.cloud = cloud
        self.wait = wait
        file = SharingRecordFile(folder: folder)
        record = file.load()
    }

    // MARK: Sharing

    /// Asks iCloud whether the user shares, and with whom. For when the settings open.
    func refresh() async {
        activities += 1
        defer { activities -= 1 }
        let before = generation
        do {
            let account = try await cloud.accountID()
            let share = try await cloud.ownShare()
            guard generation == before else { return }
            if let record, record.ledger.accountID != account || share == nil {
                endHere()
                lastError = .notShared
            }
            lookup = share.map(Lookup.share) ?? .nothing
            // The user has to hear about that one, even if they open the settings much later.
            if lastError != .notShared { lastError = nil }
            sync()
        } catch {
            if generation == before, !Task.isCancelled { lastError = SharingError(error) }
        }
    }

    /// Turns sharing on, or returns the share if it is on. The uploads go on in the background.
    @discardableResult
    func start() async throws -> OwnShare {
        activities += 1
        defer { activities -= 1 }
        let account = try await cloud.accountID()
        if let record, record.ledger.accountID == account, let share = try await cloud.ownShare() {
            lookup = .share(share)
            sync()
            return share
        }
        // The old record would claim that copies are there which went with the old zone or account.
        if record != nil { endHere() }
        await worker?.value
        // Saved first: should Chalk quit right after the zone exists, this device still knows that it shares.
        let started = SharingRecord(ledger: SharingLedger(accountID: account))
        try file.save(started)
        do {
            let share = try await cloud.startSharing()
            generation += 1
            record = started
            lookup = .share(share)
            lastError = nil
            sync()
            return share
        } catch {
            file.remove()
            throw error
        }
    }

    /// Ends sharing on all devices of the user, and deletes every copy from iCloud.
    func stop() async throws {
        activities += 1
        isStopping = true
        defer {
            activities -= 1
            isStopping = false
            // If it failed, sharing goes on.
            sync()
        }
        worker?.cancel()
        await worker?.value
        // With another account signed in, this would delete what that one shares.
        let account = try await cloud.accountID()
        if record == nil || record?.ledger.accountID == account {
            do {
                try await cloud.stopSharing()
            } catch SharingError.notShared {
                // Another device was faster.
            }
        }
        endHere()
        lastError = nil
    }

    /// This device no longer shares. Whatever is in iCloud stays as it is.
    private func endHere() {
        generation += 1
        worker?.cancel()
        record = nil
        isRecordUnsaved = false
        file.remove()
        lookup = .nothing
    }

    // MARK: Uploading

    func workoutDidFinish(_ workout: Workout) { sync() }
    func finishedWorkoutDidChange(_ workout: Workout) { sync() }
    func finishedWorkoutDidDelete(id: UUID, healthKitID: UUID?) { sync() }

    @objc func appDidBecomeActive() {
        // iOS can start Chalk before the device was first unlocked, when files cannot be read yet.
        if record == nil, activities == 0 { record = file.load() }
        sync()
    }

    /// Uploads what has changed. Returns at once. Does nothing while this device does not share.
    /// During a sync, any number of calls lead to one more.
    func sync() {
        guard record != nil, !isStopping else { return }
        isSyncNeeded = true
        guard worker == nil else { return }
        worker = Task {
            while isSyncNeeded, !Task.isCancelled {
                isSyncNeeded = false
                var delay: TimeInterval?
                await withBackgroundTime { delay = await upload() }
                if let delay, !Task.isCancelled {
                    isSyncNeeded = true
                    await wait(delay)
                }
            }
            worker = nil
        }
    }

    /// Waits until everything that can be uploaded now is uploaded.
    func finishWork() async { await worker?.value }

    /// Returns the seconds to wait if iCloud wants to be asked again later.
    private func upload() async -> TimeInterval? {
        guard let ledger = record?.ledger else { return nil }
        activities += 1
        defer { activities -= 1 }
        do {
            try saveRecord()
            let difference = ledger.changes(to: try await SharedCopy.all(in: container))
            if !difference.isEmpty {
                guard try await cloud.accountID() == ledger.accountID else { throw SharingError.notShared }
                try Task.checkCancellation()
                try await cloud.upload(difference.saves, deleting: difference.deletions) { [weak self] saved, deleted in
                    await self?.didStore(saved, deleted)
                }
                try saveRecord()
            }
            if !Task.isCancelled { lastError = nil }
        } catch {
            guard !Task.isCancelled else { return nil }
            let problem = SharingError(error)
            lastError = problem
            switch problem {
            // Ended on another device, or the account is another one. Never start again without the user.
            case .notShared: endHere()
            case .busy(let seconds?): return max(seconds, 1)
            default: break
            }
        }
        return nil
    }

    private func didStore(_ saved: [SharedCopy], _ deleted: [UUID]) {
        guard record != nil else { return }
        record?.ledger.didStore(saved: saved, deleted: deleted)
        record?.lastUpload = .now
        isRecordUnsaved = true
        // `upload` tries again at the end, and reports it.
        try? saveRecord()
    }

    private func saveRecord() throws {
        guard isRecordUnsaved, let record else { return }
        try file.save(record)
        isRecordUnsaved = false
    }
}
