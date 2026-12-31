import ChalkCore
import Foundation
import Testing
@testable import Chalk

@MainActor @Suite struct FollowingServiceTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "chalk-partners-\(UUID())", directoryHint: .isDirectory)
    let cloud = FakeSharingCloud()
    let time = Time()
    let following: FollowingService

    @MainActor final class Time {
        var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    }

    static let alex = Partner(id: .init(zoneName: "Workouts", ownerName: "_alex/1"), name: "Alex")
    static let kim = Partner(id: .init(zoneName: "Workouts", ownerName: "_kim"), name: "Kim")

    init() {
        following = FollowingService(cloud: cloud, folder: folder, appVersion: "1", now: { [time] in time.now })
    }

    /// Chalk after a relaunch, or after an update.
    private func relaunched(version: String = "1") -> FollowingService {
        FollowingService(cloud: cloud, folder: folder, appVersion: version, now: { [time] in time.now })
    }

    private func workout(_ title: String, day: Double, id: UUID = UUID()) -> SharedWorkout {
        let start = Date(timeIntervalSinceReferenceDate: day * 86_400)
        return SharedWorkout(id: id, title: title, startedAt: start, endedAt: start + 60, exercises: [])
    }

    private func follow(_ entries: [FakeSharingCloud.Sharer.Entry], partner: Partner = alex) async throws {
        cloud.sharers.append(.init(partner: partner, history: entries))
        try await following.accept(.sample(partner))
    }

    private func titles(_ service: FollowingService) -> [String]? { service.partners.first?.workouts.map(\.title) }

    private var files: [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    // MARK: No calls without a reason

    @Test func nothingIsAskedOfICloudUnlessFollowing() async throws {
        await following.refreshIfFollowing()
        #expect(cloud.calls.isEmpty)

        try await follow([.workout(workout("One", day: 1))])
        let calls = cloud.calls.count
        await relaunched().refreshIfFollowing()
        #expect(cloud.calls.count > calls)
    }

    // MARK: Fetching

    @Test func acceptingShowsWorkoutsNewestFirst() async throws {
        try await follow([.workout(workout("Old", day: 1)), .workout(workout("New", day: 2))])
        #expect(titles(following) == ["New", "Old"])
        let partner = try #require(following.partners.first)
        #expect(partner.name == "Alex" && partner.refreshedAt == time.now && !partner.needsNewerChalk)
        // Once more changes nothing.
        try await following.accept(.sample(Self.alex))
        #expect(following.partners.count == 1 && following.partners[0].workouts.count == 2)
    }

    @Test func aFailedAcceptIsThrown() async throws {
        cloud.failures[.accept] = .ownInvitation
        await #expect(throws: SharingError.ownInvitation) { try await following.accept(.sample(Self.alex)) }
        #expect(files.isEmpty)
    }

    @Test func anAcceptedPartnerIsFetchedLaterIfThatFailedAtFirst() async throws {
        cloud.failures[.partners] = .offline
        try await follow([.workout(workout("One", day: 1))])
        #expect(following.partners.isEmpty && following.lastError == .offline)
        cloud.failures = [:]
        let next = relaunched()
        await next.refreshIfFollowing()
        #expect(titles(next) == ["One"])
        #expect(files.count == 1)
    }

    @Test func anAcceptedPartnerIsLookedForUntilICloudListsThem() async throws {
        cloud.unlisted = [Self.alex.id]
        try await follow([.workout(workout("One", day: 1))])
        #expect(following.partners.isEmpty && following.lastError == nil)

        // Also after a relaunch.
        let next = relaunched()
        await next.refreshIfFollowing()
        #expect(next.partners.isEmpty)
        // Without waiting for the interval.
        cloud.unlisted = []
        await next.refreshIfFollowing()
        #expect(titles(next) == ["One"])

        let fetches = cloud.count(.partners)
        await next.refreshIfFollowing()
        #expect(cloud.count(.partners) == fetches && files.count == 1)
    }

    @Test func otherPartnersDoNotEndTheSearchForAnAcceptedOne() async throws {
        try await follow([.workout(workout("K", day: 1))], partner: Self.kim)
        cloud.unlisted = [Self.alex.id]
        try await follow([.workout(workout("A", day: 1))])
        #expect(following.partners.map(\.name) == ["Kim"])
        cloud.unlisted = []
        await following.refresh()
        #expect(following.partners.map(\.name) == ["Alex", "Kim"])
    }

    /// They may have ended sharing before iCloud ever listed them.
    @Test func theSearchForAnAcceptedPartnerEnds() async throws {
        cloud.unlisted = [Self.alex.id]
        try await follow([])
        time.now += FollowingService.patience + 1
        await relaunched().refreshIfFollowing()
        let calls = cloud.calls
        await relaunched().refreshIfFollowing()
        #expect(cloud.calls == calls && files.isEmpty)
    }

    @Test func laterChangesAreMerged() async throws {
        let edited = UUID(), deleted = UUID()
        try await follow([
            .workout(workout("Before", day: 1, id: edited)), .workout(workout("Gone", day: 2, id: deleted)),
            .workout(workout("Same", day: 3)),
        ])
        cloud.sharers[0].history += [
            .workout(workout("After", day: 1, id: edited)), .deleted(deleted), .workout(workout("New", day: 4)),
        ]
        await following.refresh(force: true)
        #expect(titles(following) == ["New", "Same", "After"])
        #expect(cloud.tokens == [nil, Data("3".utf8)])
        // Carries on from there after a relaunch.
        let next = relaunched()
        await next.refreshIfFollowing()
        #expect(titles(next) == ["New", "Same", "After"])
        #expect(cloud.tokens.last == Data("6".utf8))
    }

    @Test func afterAnExpiredTokenOnlyWhatStillExistsStays() async throws {
        let deleted = UUID()
        try await follow([.workout(workout("Gone", day: 1, id: deleted)), .workout(workout("Kept", day: 2))])
        cloud.sharers[0].history.append(.deleted(deleted))
        cloud.hasExpiredTokens = true
        await following.refresh(force: true)
        #expect(titles(following) == ["Kept"])
    }

    @Test func onlyForcedRefreshesRunRightAfterOneAnother() async throws {
        try await follow([])
        let fetches = cloud.count(.partners)
        await following.refresh()
        #expect(cloud.count(.partners) == fetches)
        await following.refresh(force: true)
        #expect(cloud.count(.partners) == fetches + 1)
        time.now += FollowingService.minimumInterval
        await following.refresh()
        #expect(cloud.count(.partners) == fetches + 2)
    }

    @Test func twoRefreshesAtOnceFetchOnce() async throws {
        cloud.sharers = [.init(partner: Self.alex)]
        cloud.stall(.partners)
        async let first: Void = following.refresh()
        await cloud.waitUntilStalled(.partners)
        #expect(following.isRefreshing)
        async let second: Void = following.refresh(force: true)
        cloud.release(.partners)
        _ = await (first, second)
        #expect(cloud.count(.changes) == 1 && !following.isRefreshing)
    }

    @Test func cachedWorkoutsStayWithoutAConnection() async throws {
        try await follow([.workout(workout("One", day: 1))])
        cloud.failures[.accountID] = .offline
        let next = relaunched()
        await next.refreshIfFollowing()
        #expect(titles(next) == ["One"])
        #expect(next.lastError == .offline)
    }

    @Test func oneFailingPartnerDoesNotStopTheOthers() async throws {
        try await follow([.workout(workout("A", day: 1))])
        try await follow([.workout(workout("K", day: 1))], partner: Self.kim)
        #expect(following.partners.map(\.name) == ["Alex", "Kim"])
        // Kim ends sharing between the list of partners and the changes.
        cloud.stall(.changes)
        async let refresh: Void = following.refresh(force: true)
        await cloud.waitUntilStalled(.changes)
        cloud.sharers.removeLast()
        cloud.release(.changes)
        await refresh
        #expect(following.partners.map(\.name) == ["Alex"])
        #expect(following.formerPartners == [Self.kim])
    }

    // MARK: Newer Chalk

    @Test func workoutsOfANewerChalkAreFetchedAgainAfterAnUpdate() async throws {
        try await follow([.workout(workout("One", day: 1)), .newer(workout("Two", day: 2))])
        #expect(titles(following) == ["One"])
        #expect(following.partners[0].needsNewerChalk)

        // Not before the update.
        let same = relaunched()
        await same.refreshIfFollowing()
        #expect(cloud.tokens.last != .some(nil) && same.partners[0].needsNewerChalk)

        cloud.readsNewer = true
        let updated = relaunched(version: "2")
        await updated.refreshIfFollowing()
        #expect(titles(updated) == ["Two", "One"])
        #expect(!updated.partners[0].needsNewerChalk)
    }

    // MARK: Ending

    @Test func aPartnerWhoRemovedTheUserDisappears() async throws {
        try await follow([.workout(workout("One", day: 1))])
        cloud.sharers = []
        await following.refresh(force: true)
        #expect(following.partners.isEmpty && following.formerPartners == [Self.alex])
        following.forgetFormerPartners()
        #expect(following.formerPartners.isEmpty && files.isEmpty)
    }

    @Test func aFormerPartnerIsRememberedUntilTheUserWasTold() async throws {
        try await follow([.workout(workout("Secret", day: 1))])
        cloud.sharers = []
        await following.refresh(force: true)
        // Nothing of the workouts is kept.
        for file in files { #expect(!String(decoding: try Data(contentsOf: file), as: UTF8.self).contains("Secret")) }

        let next = relaunched()
        let calls = cloud.calls
        await next.refreshIfFollowing()
        #expect(next.formerPartners == [Self.alex])
        // A former partner is no reason to ask iCloud.
        #expect(cloud.calls == calls)
        next.forgetFormerPartners()
        let last = relaunched()
        await last.refreshIfFollowing()
        #expect(last.formerPartners.isEmpty)
    }

    @Test func aFormerPartnerWhoSharesAgainIsNotNamed() async throws {
        try await follow([])
        cloud.sharers = []
        await following.refresh(force: true)
        let next = relaunched()
        try await next.accept(.sample(Self.alex))
        #expect(next.partners.map(\.id) == [Self.alex.id] && next.formerPartners.isEmpty)
        let last = relaunched()
        await last.refreshIfFollowing()
        #expect(last.formerPartners.isEmpty)
    }

    @Test func leavingRemovesThePartnerWithoutAMessage() async throws {
        try await follow([.workout(workout("One", day: 1))])
        // An answer that still lists the partner must not bring them back.
        cloud.stall(.changes)
        async let refresh: Void = following.refresh(force: true)
        await cloud.waitUntilStalled(.changes)
        try await following.leave(Self.alex.id)
        await refresh
        #expect(cloud.sharers.isEmpty)
        #expect(following.partners.isEmpty && following.formerPartners.isEmpty && files.isEmpty)
        #expect(following.lastError == nil)
    }

    @Test func ifLeavingFailsThePartnerStays() async throws {
        try await follow([.workout(workout("One", day: 1))])
        cloud.failures[.leave] = .offline
        await #expect(throws: SharingError.offline) { try await following.leave(Self.alex.id) }
        #expect(titles(following) == ["One"] && files.count == 1)
    }

    // MARK: The cache

    @Test func aDamagedFileIsFetchedAgain() async throws {
        try await follow([.workout(workout("One", day: 1))])
        try Data("{".utf8).write(to: try #require(files.first))
        // Not lost when the first try fails.
        cloud.failures[.partners] = .offline
        let offline = relaunched()
        await offline.refreshIfFollowing()
        #expect(offline.partners.isEmpty)

        cloud.failures = [:]
        let next = relaunched()
        await next.refreshIfFollowing()
        #expect(titles(next) == ["One"] && cloud.tokens.last == .some(nil))
        #expect(files.count == 1)
    }

    @Test func anotherAccountSeesNothingOfTheFirst() async throws {
        try await follow([.workout(workout("One", day: 1))])
        cloud.account = "someone else"
        cloud.sharers = []
        let next = relaunched()
        await next.refreshIfFollowing()
        // Nobody stopped sharing, so nobody is named.
        #expect(next.partners.isEmpty && next.formerPartners.isEmpty && files.isEmpty)
    }

    @Test func theCacheStaysOutOfBackups() async throws {
        try await follow([])
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}
