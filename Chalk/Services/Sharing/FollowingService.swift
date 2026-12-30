import ChalkCore
import Foundation
import Observation
import UIKit

/// The training partners the user follows, and their workouts.
///
/// Partners come from the cache first, so they are there without a connection. Nothing is asked of iCloud when the
/// app becomes active unless the cache shows that the user follows someone.
@Observable
final class FollowingService {
    /// By name.
    private(set) var partners: [FollowedPartner] = []
    /// Partners who stopped sharing with the user, until `forgetFormerPartners()`.
    private(set) var formerPartners: [Partner] = []
    private(set) var lastError: SharingError?
    private(set) var isRefreshing = false

    /// How long partners count as up to date.
    static let minimumInterval: TimeInterval = 60

    @ObservationIgnored private let cloud: any SharingCloud
    @ObservationIgnored private let cache: PartnerCache
    @ObservationIgnored private let appVersion: String
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var hasUnreadFiles = false
    @ObservationIgnored private var refreshing: Task<Void, any Error>?
    /// Ends when all work handed to `enqueue` so far is done.
    @ObservationIgnored private var queue: Task<Void, Never>?
    @ObservationIgnored private var nextRefresh = Date.distantPast

    /// For the app: also refreshes when it becomes active.
    convenience init(cloud: any SharingCloud, folder: URL) {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = ["CFBundleShortVersionString", "CFBundleVersion"].map { info[$0] as? String ?? "" }
        self.init(cloud: cloud, folder: folder, appVersion: version.joined(separator: " ")) { .now }
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    init(cloud: any SharingCloud, folder: URL, appVersion: String, now: @escaping () -> Date) {
        self.cloud = cloud
        self.appVersion = appVersion
        self.now = now
        cache = PartnerCache(folder: folder)
    }

    // MARK: Refreshing

    @objc private func appDidBecomeActive() { Task { await refreshIfFollowing() } }

    /// Shows the cached partners, and asks iCloud for news only if there are any.
    func refreshIfFollowing() async {
        if await loadCache() { await refresh() }
    }

    /// Without `force`, partners fetched a moment ago are not fetched again. Goes on if the caller is cancelled.
    func refresh(force: Bool = false) async {
        if force { nextRefresh = .distantPast }
        let task = refreshing ?? enqueue { [self] in
            defer { refreshing = nil }
            await loadCache()
            if now() >= nextRefresh { await fetch() }
        }
        refreshing = task
        _ = await task.result
    }

    func forgetFormerPartners() { formerPartners = [] }

    // MARK: Following and leaving

    /// Accepts an invitation and fetches the partner's workouts. Only throws if accepting failed: should fetching
    /// fail, `lastError` tells, and it is tried again when the app becomes active.
    func accept(_ invitation: SharingInvitation) async throws {
        try await enqueue { [self] in
            await loadCache()
            try await cloud.accept(invitation)
            // Without this file, which a full disk may prevent, the partner still appears when their screen opens.
            try? cache.expectPartner()
            await fetch()
        }.value
    }

    func leave(_ id: Partner.ID) async throws {
        // Its answer may still list the partner.
        refreshing?.cancel()
        refreshing = nil
        try await enqueue { [self] in
            await loadCache()
            do {
                try await cloud.leave(id)
            } catch SharingError.accessRemoved {
                // Just as well.
            }
            forget(id)
        }.value
    }

    // MARK: Work

    /// One after the other, so that no answer from iCloud overwrites a later one.
    private func enqueue(_ work: @escaping @MainActor () async throws -> Void) -> Task<Void, any Error> {
        let previous = queue
        let task = Task {
            await previous?.value
            try await work()
        }
        queue = Task { _ = await task.result }
        return task
    }

    /// Reads the files once. Returns whether the user follows anyone.
    @discardableResult
    private func loadCache() async -> Bool {
        let task = loading ?? Task {
            let contents = await cache.load()
            partners = contents.partners
            sortPartners()
            hasUnreadFiles = contents.hasUnreadFiles
        }
        loading = task
        await task.value
        return hasUnreadFiles || !partners.isEmpty
    }

    private func fetch() async {
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let account = try await cloud.accountID()
            for partner in partners where partner.accountID != account { forget(partner.id) }
            let current = try await cloud.partners()
            try Task.checkCancellation()
            for partner in partners where !current.contains(where: { $0.id == partner.id }) { didLoseAccess(partner.id) }

            // One partner who cannot be fetched does not keep the others from being fetched.
            var problem: (any Error)?
            for partner in current {
                do {
                    try await update(partner, account: account)
                } catch SharingError.accessRemoved {
                    didLoseAccess(partner.id)
                } catch {
                    try Task.checkCancellation()
                    problem = problem ?? error
                }
            }
            if let problem { throw problem }
            cache.removeAll(except: partners.map(\.id))
            hasUnreadFiles = false
            nextRefresh = now().addingTimeInterval(Self.minimumInterval)
            lastError = nil
        } catch {
            guard !Task.isCancelled else { return }
            let problem = SharingError(error)
            if case .busy(let seconds?) = problem { nextRefresh = now().addingTimeInterval(seconds) }
            lastError = problem
        }
    }

    private func update(_ partner: Partner, account: String) async throws {
        var updated = partners.first { $0.id == partner.id } ?? FollowedPartner(partner, accountID: account)
        let changes = try await cloud.changes(from: partner.id, since: updated.token(for: appVersion))
        try Task.checkCancellation()
        updated.merge(changes, from: partner, at: now(), appVersion: appVersion)
        formerPartners.removeAll { $0.id == partner.id }
        partners.removeAll { $0.id == partner.id }
        partners.append(updated)
        sortPartners()
        // If this fails, the same changes are fetched and merged again after the next launch.
        try? await cache.save(updated)
    }

    private func didLoseAccess(_ id: Partner.ID) {
        if let known = partners.first(where: { $0.id == id }) { formerPartners.append(known.partner) }
        forget(id)
    }

    private func forget(_ id: Partner.ID) {
        partners.removeAll { $0.id == id }
        cache.remove(id)
    }

    private func sortPartners() {
        partners.sort { ($0.name ?? "").localizedStandardCompare($1.name ?? "") == .orderedAscending }
    }
}
