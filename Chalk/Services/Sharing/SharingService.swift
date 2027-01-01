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
/// While this device does not share, nothing here calls iCloud unless the user asks.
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
        switch (memory.current, lookup) {
        case (.some, .share(let share)): .on(share)
        case (.some, _): .on(nil)
        case (nil, .notYet): .unknown
        case (nil, .nothing): .off
        case (nil, .share(let share)): .onOtherDevice(share)
        }
    }

    /// When something last arrived in iCloud.
    var lastUpload: Date? { memory.current?.lastUpload }
    /// Why sharing ended without the user ending it here, until `forgetEnding()` or until they share again.
    var ending: SharingEnding? { memory.ending }
    /// What went wrong last. Goes once things work again.
    private(set) var lastError: SharingError?
    var isWorking: Bool { activities > 0 }
    /// Whether a copy may be deleted because its workout is not stored. Only `false` while the store may be
    /// incomplete, as when iCloud Sync has not brought everything yet. What is held back goes with a later `sync()`.
    @ObservationIgnored var mayDeleteCopies: () -> Bool = { true }

    private var memory = SharingMemory()
    private var lookup = Lookup.notYet
    private var activities = 0

    /// `AppModel` replaces it when the store is opened anew.
    @ObservationIgnored var container: ModelContainer
    @ObservationIgnored private let cloud: any SharingCloud
    @ObservationIgnored private let file: SharingFile
    @ObservationIgnored private let wait: (TimeInterval) async -> Void
    /// Whether `memory` is newer than its file.
    @ObservationIgnored private var isUnsaved = false
    /// For what creates or deletes the zone. At the same time, one could delete what another has just created.
    @ObservationIgnored private let zoneChanges = TaskQueue()
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var isSyncNeeded = false
    @ObservationIgnored private var isUploadingPaused = false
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
        file = SharingFile(folder: folder)
        memory = file.load() ?? SharingMemory()
    }

    // MARK: Sharing

    /// Asks iCloud whether the user shares, and with whom. For when the settings open.
    func refresh() async {
        activities += 1
        defer { activities -= 1 }
        var before = generation
        do {
            let account = try await cloud.accountID()
            let zone = try await cloud.ownZone()
            guard generation == before else { return }
            let isOtherAccount = pause(unlessSharingFrom: account)
            before = generation

            let isSharing = memory[account] != nil
            switch zone {
            case .shared(let share):
                if isSharing, memory.account == nil {
                    // Back in an earlier account. If the one in between shares too, the user still has to hear of that.
                    turnOn {
                        $0.share(from: account)
                        if !isOtherAccount { $0.ending = nil }
                    }
                }
                lookup = .share(share)
            case .withoutShare:
                lookup = .nothing
                if isSharing { try await deleteLeftovers(of: account) }
            case .missing:
                if isSharing { end(account, because: .notShared) }
                lookup = .nothing
            }
            lastError = nil
            sync()
        } catch {
            if generation == before, !Task.isCancelled { lastError = SharingError(error) }
        }
    }

    /// Turns sharing on, or returns the share if it is on. The uploads go on in the background.
    /// Throws `.otherAccount` if this device shared from another account until now. Then nothing is shared from this one
    /// unless the user asks again.
    @discardableResult
    func start() async throws -> OwnShare {
        activities += 1
        defer { activities -= 1 }
        return try await zoneChanges.add { [self] in
            let account = try await cloud.accountID()
            guard !pause(unlessSharingFrom: account) else { throw SharingError.otherAccount }
            let share: OwnShare
            if memory[account] != nil, case .shared(let existing) = try await cloud.ownZone() {
                share = existing
                turnOn {
                    $0.share(from: account)
                    $0.ending = nil
                }
            } else {
                share = try await createShare(for: account)
            }
            lookup = .share(share)
            lastError = nil
            sync()
            return share
        }.value
    }

    /// Ends sharing on all devices of the user, and deletes every copy from iCloud.
    /// Throws `.otherAccount` if this device shares from another account, whose copies cannot be deleted now.
    func stop() async throws {
        activities += 1
        defer { activities -= 1 }
        try await zoneChanges.add { [self] in
            // If it fails, sharing goes on.
            try await withoutUploads {
                let account = try await cloud.accountID()
                guard !pause(unlessSharingFrom: account) else { throw SharingError.otherAccount }
                try await cloud.stopSharing()
                end(account, because: nil)
            }
        }.value
    }

    /// Call once the user has seen why sharing ended.
    func forgetEnding() {
        if ending != nil { change { $0.ending = nil } }
    }

    private func createShare(for account: String) async throws -> OwnShare {
        try await withoutUploads {
            // An old record would claim that copies are there which went with the old zone.
            var started = memory
            started.forget(account)
            started.share(from: account)
            started.ending = nil
            // Saved first: should Chalk quit right after the zone exists, this device still knows that it shares.
            try file.save(started)
            do {
                let share = try await cloud.startSharing()
                turnOn { $0 = started }
                return share
            } catch {
                // Back to what it was. An old record is needed to delete what is left of the old zone.
                change { _ in }
                throw error
            }
        }
    }

    /// Ending sharing was cut short. If this fails too, the record stays, so that the next refresh tries again.
    private func deleteLeftovers(of account: String) async throws {
        let before = generation
        try await zoneChanges.add { [self] in
            try await withoutUploads {
                // Otherwise sharing was started or stopped in the meantime.
                guard generation == before else { return }
                try await cloud.stopSharing()
                end(account, because: .notShared)
            }
        }.value
    }

    /// Ends the upload under way, and catches up once `work` is done.
    private func withoutUploads<Answer>(_ work: () async throws -> Answer) async throws -> Answer {
        isUploadingPaused = true
        defer {
            isUploadingPaused = false
            sync()
        }
        worker?.cancel()
        await worker?.value
        return try await work()
    }

    // MARK: What this device remembers

    private func turnOn(_ edit: (inout SharingMemory) -> Void) {
        generation += 1
        change(edit)
    }

    /// Stops uploading if this device shares from another account than the one signed in, and returns whether it did.
    /// The copies stay in the earlier account, so the user has to hear about it.
    @discardableResult
    private func pause(unlessSharingFrom account: String) -> Bool {
        guard let current = memory.account, current != account else { return false }
        turnOff {
            $0.pause()
            $0.ending = .otherAccount
        }
        return true
    }

    /// For when nothing is shared from this account any more.
    private func end(_ account: String, because reason: SharingEnding?) {
        turnOff {
            $0.forget(account)
            $0.ending = reason
        }
    }

    private func turnOff(_ edit: (inout SharingMemory) -> Void) {
        generation += 1
        worker?.cancel()
        lookup = .nothing
        lastError = nil
        change(edit)
    }

    private func change(_ edit: (inout SharingMemory) -> Void) {
        edit(&memory)
        isUnsaved = true
        // Tried again before every upload, which reports it, and when the app becomes active.
        try? save()
    }

    private func save() throws {
        guard isUnsaved else { return }
        try file.save(memory)
        isUnsaved = false
    }

    // MARK: Uploading

    func workoutDidFinish(_ workout: Workout) { sync() }
    func finishedWorkoutDidChange(_ workout: Workout) { sync() }
    func finishedWorkoutDidDelete(id: UUID, healthKitID: UUID?) { sync() }

    @objc func appDidBecomeActive() {
        if isUnsaved {
            try? save()
        } else if memory.isEmpty, activities == 0 {
            // iOS can start Chalk before the device was first unlocked, when files cannot be read yet.
            memory = file.load() ?? SharingMemory()
        }
        sync()
    }

    /// Uploads what has changed. Returns at once. Does nothing while this device does not share.
    /// During a sync, any number of calls lead to one more.
    func sync() {
        guard memory.account != nil, !isUploadingPaused else { return }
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
            // Sharing may have been turned on again while this one was being cancelled.
            if isSyncNeeded { sync() }
        }
    }

    /// Waits until everything that can be uploaded now is uploaded.
    func finishWork() async {
        while let worker { await worker.value }
    }

    /// Returns the seconds to wait if iCloud wants to be asked again later.
    private func upload() async -> TimeInterval? {
        guard let account = memory.account, let ledger = memory.current?.ledger else { return nil }
        activities += 1
        defer { activities -= 1 }
        do {
            try save()
            // Asked before and after reading: a download that ends in between does not vouch for what was read.
            let couldDelete = mayDeleteCopies()
            var difference = ledger.changes(to: try await SharedCopy.all(in: container))
            if !couldDelete || !mayDeleteCopies() { difference.deletions = [] }
            if !difference.isEmpty {
                let signedIn = try await cloud.accountID()
                try Task.checkCancellation()
                guard !pause(unlessSharingFrom: signedIn) else { return nil }
                change { $0.update(account) { $0.ledger.willSend(difference) } }
                try save()
                try await cloud.upload(difference.saves, deleting: difference.deletions) { [weak self] saved, deleted in
                    await self?.didStore(saved, deleted, in: account)
                }
                try save()
            }
            if !Task.isCancelled { lastError = nil }
        } catch {
            guard !Task.isCancelled else { return nil }
            switch SharingError(error) {
            // Ended on another device. Never start again without the user.
            case .notShared: end(account, because: .notShared)
            case let problem:
                lastError = problem
                if case .busy(let seconds?) = problem { return max(seconds, 1) }
            }
        }
        return nil
    }

    private func didStore(_ saved: [SharedCopy], _ deleted: [UUID], in account: String) {
        change {
            $0.update(account) {
                $0.ledger.didStore(saved: saved, deleted: deleted)
                $0.lastUpload = .now
            }
        }
    }
}
