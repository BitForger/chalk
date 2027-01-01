@testable import ChalkCore
import Foundation
import SwiftData
import Testing
@testable import Chalk

/// Turning sync on and off while the app runs, on a store in a temporary folder that never reaches iCloud.
@MainActor @Suite struct SyncSwitchTests {
    private struct Failure: Error {}

    /// What was opened, and what should go wrong.
    private final class Log {
        var opened: [Bool] = []
        var fails = false
        weak var syncing: ModelContainer?
        /// As a task that still reads the old store would.
        var leak: ModelContainer?
    }

    private let log = Log()
    private let app: AppModel

    init() throws {
        let url = URL.temporaryDirectory.appending(path: "Sync Switch \(UUID()).store")
        let log = log
        app = try AppModel(
            container: ChalkStore.container(at: url),
            settings: AppSettings(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())")),
            sharingCloud: FakeSharingCloud()
        ) { settings, _ in
            if log.fails { throw Failure() }
            let syncs = settings.syncsWithICloud
            if syncs { #expect(log.syncing == nil, "Two containers would sync one file") }
            let container = try ChalkStore.container(at: url)
            if syncs { log.syncing = container }
            log.opened.append(syncs)
            return (LaunchStore(container: container, isSyncing: syncs), nil)
        }
    }

    private func turn(_ on: Bool) async {
        app.sync.isTurnedOn = on
        #expect(app.sync.state == .switching(turningOn: on))
        await app.finishSwitching()
    }

    private func stored() throws -> [Workout] {
        try ModelContext(app.container).fetch(FetchDescriptor<Workout>())
    }

    @Test func aWorkoutInProgressCarriesOnInTheNewStore() async throws {
        let workout = try app.session.startEmpty(title: "Legs")
        let exercise = try app.session.addExercise(try #require(ExerciseCatalog.bundled["Barbell_Squat"]), to: workout)
        #expect(exercise.orderedSets.count == 1)
        try app.library.setFavorite(true, for: "Barbell_Squat")
        let old = app.container

        await turn(true)

        #expect(app.sync.isRunning && app.container !== old)
        let active = try #require(app.session.active)
        #expect(active !== workout && active.id == workout.id)
        #expect(active.modelContext === app.container.mainContext && app.session.context === app.container.mainContext)
        // From the new store, not from what was kept of the old one.
        let moved = try #require(active.orderedExercises.first)
        #expect(moved !== exercise && moved.modelContext === app.container.mainContext)
        #expect(moved.orderedSets.allSatisfy { $0.modelContext === app.container.mainContext })

        try app.session.setCompleted(true, moved.orderedSets[0])
        try app.session.finish()
        try app.library.setHidden(true, for: "Barbell_Squat")
        #expect(app.library.isFavorite("Barbell_Squat"))
        #expect(try stored().map(\.isActive) == [false])
    }

    @Test func turningOffLetsGoOfTheStoreThatSynced() async throws {
        await turn(true)
        try app.session.startEmpty(title: "Legs")
        _ = app.session.active?.orderedExercises
        await turn(false)
        #expect(log.syncing == nil)
        #expect(app.sync.state == .off && !app.isReopeningStore)
        #expect(app.session.active?.title == "Legs")
    }

    @Test func whatStillHoldsTheStoreThatSyncedAsksForARelaunch() async throws {
        app.releaseTimeout = .milliseconds(100)
        await turn(true)
        log.leak = app.container
        await turn(false)
        #expect(app.sync.state == .waitingForRelaunch(turningOn: false) && app.sync.reachesOtherDevices)
        await turn(true)
        #expect(app.sync.state == .waitingForRelaunch(turningOn: true) && log.opened == [true, false])

        log.leak = nil
        await turn(false)
        #expect(app.sync.state == .off)
        await turn(true)
        #expect(app.sync.isRunning && app.sync.state == .syncing)
    }

    @Test func switchedBackAtOnceNothingIsOpened() async throws {
        await turn(true)
        app.sync.isTurnedOn = false
        app.sync.isTurnedOn = true
        await app.finishSwitching()
        #expect(log.opened == [true] && app.sync.isRunning)
    }

    @Test func aStoreThatCannotBeOpenedLeavesEverythingAsItWas() async throws {
        let workout = try app.session.startEmpty(title: "Legs")
        let old = app.container
        log.fails = true
        await turn(true)
        #expect(app.sync.state == .off && !app.sync.isTurnedOn && app.sync.error is Failure)
        #expect(app.container === old && app.session.active === workout)
        try app.session.edit(workout) { $0.title = "Arms" }
        #expect(try stored().map(\.title) == ["Arms"])
    }
}
