import ChalkCore
import Foundation
import Observation
import SwiftData

/// Creates the long-lived objects and connects them. Views read these from the environment.
@Observable
final class AppModel {
    let container: ModelContainer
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
    let unsavedRoutines: UnsavedRoutineStore
    /// What was being edited when the app was closed. The Workout tab opens it once.
    var routineToResume: UnsavedRoutine.Source?

    /// Without a `cycleReader`, cycle data is read from Apple Health.
    /// Without `unsavedRoutines`, a temporary store gets a folder of its own for them.
    /// Unit tests turn the Live Activity off. One that outlives them makes iOS start the app at the next install,
    /// and a test run that starts at that moment gets the wrong copy of the app and hangs.
    init(
        container: ModelContainer, settings: AppSettings, cycleReader: (any CycleReading)? = nil,
        showsLiveActivity: Bool = true, unsavedRoutines: UnsavedRoutineStore? = nil
    ) throws {
        self.container = container
        self.settings = settings
        session = try WorkoutSessionStore(context: container.mainContext)
        library = try ExerciseLibrary(context: container.mainContext)
        // A temporary store must not mix its timer and counters with those of the real one.
        let isTemporary = container.configurations.contains(where: \.isStoredInMemoryOnly)
        restTimer = isTemporary
            ? RestTimer(settings: settings, defaults: UserDefaults(suiteName: "chalk.temporary.\(UUID())"))
            : RestTimer(settings: settings)
        plates = PlateSettings(defaults: isTemporary ? UserDefaults(suiteName: "chalk.temporary.\(UUID())") : .standard)
        router = AppRouter()
        self.unsavedRoutines = unsavedRoutines ?? (isTemporary
            ? UnsavedRoutineStore(folder: .temporaryDirectory.appending(path: "Unsaved Routines \(UUID())"))
            : UnsavedRoutineStore())
        // During a workout the tab shows that instead. The draft stays, and opens where it was started.
        routineToResume = session.active == nil ? self.unsavedRoutines.newest()?.source : nil
        health = HealthService(session: session, settings: settings)
        cycle = CycleService(
            settings: settings, reader: cycleReader ?? HealthKitCycleReader(),
            defaults: isTemporary ? nil : .standard)
        cyclePrompt = CyclePrompt(cycle: cycle)
        liveActivity = showsLiveActivity
            ? LiveActivityService(session: session, restTimer: restTimer, settings: settings) : nil
        watch = WatchService(session: session, library: library, restTimer: restTimer, settings: settings, health: health)
        session.add(observer: restTimer)
        session.add(observer: watch)
        session.add(observer: health)
        if let liveActivity { session.add(observer: liveActivity) }
        session.add(observer: cyclePrompt)
    }

    /// Debug launch arguments:
    /// `-in-memory` starts empty and saves nothing, `-sample-data` fills an empty store,
    /// `-sample-plan` adds a plan with a workout already done,
    /// `-skip-onboarding` goes straight to the app,
    /// `-figure-gallery` shows every exercise figure instead of the app (see `ChalkApp`),
    /// `-unsaved-routines <name>`, with `-in-memory`, keeps routines being edited for the next launch with that name,
    /// `-cycle-sample period` or `soon`, with `-in-memory`, turns cycle suggestions on with made-up data.
    static func launch() throws -> AppModel {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let isTemporary = arguments.contains("-in-memory")
        let container = isTemporary ? try ChalkStore.inMemory() : try ChalkStore.shared()
        if arguments.contains("-sample-data") { try SampleData.fill(container.mainContext) }
        if arguments.contains("-sample-plan") { try SampleData.fillPlan(container.mainContext) }
        try PlanReviewSample.fillIfAsked(container.mainContext)
        let settings = isTemporary
            ? AppSettings(defaults: UserDefaults(suiteName: "chalk.temporary.\(UUID())"))
            : AppSettings()
        if arguments.contains("-skip-onboarding") { settings.hasFinishedOnboarding = true }
        // Never with the real store, whose settings and Health data are the user's.
        let cycleReader = isTemporary ? CycleSampleReader(arguments: arguments) : nil
        if cycleReader != nil { settings.usesCycleData = true }
        var unsavedRoutines: UnsavedRoutineStore?
        if isTemporary, let index = arguments.firstIndex(of: "-unsaved-routines"), index + 1 < arguments.count {
            unsavedRoutines = UnsavedRoutineStore(
                folder: .temporaryDirectory.appending(path: "Unsaved Routines \(arguments[index + 1])"))
        }
        return try AppModel(
            container: container, settings: settings, cycleReader: cycleReader, unsavedRoutines: unsavedRoutines)
        #else
        return try AppModel(container: ChalkStore.shared(), settings: AppSettings())
        #endif
    }
}
