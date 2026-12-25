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
    let restTimer: RestTimer
    let router: AppRouter
    let health: HealthService
    let liveActivity: LiveActivityService
    let watch: WatchService

    init(container: ModelContainer, settings: AppSettings) throws {
        self.container = container
        self.settings = settings
        session = try WorkoutSessionStore(context: container.mainContext)
        library = try ExerciseLibrary(context: container.mainContext)
        restTimer = RestTimer(settings: settings)
        router = AppRouter()
        health = HealthService(session: session, settings: settings)
        liveActivity = LiveActivityService(session: session, restTimer: restTimer, settings: settings)
        watch = WatchService(session: session, library: library, restTimer: restTimer, settings: settings, health: health)
        session.add(observer: restTimer)
        session.add(observer: watch)
        session.add(observer: health)
        session.add(observer: liveActivity)
    }

    /// Debug launch arguments:
    /// `-in-memory` starts empty and saves nothing, `-sample-data` fills an empty store,
    /// `-sample-plan` adds a plan with a workout already done,
    /// `-skip-onboarding` goes straight to the app.
    static func launch() throws -> AppModel {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let isTemporary = arguments.contains("-in-memory")
        let container = isTemporary ? try ChalkStore.inMemory() : try ChalkStore.shared()
        if arguments.contains("-sample-data") { try SampleData.fill(container.mainContext) }
        if arguments.contains("-sample-plan") { try SampleData.fillPlan(container.mainContext) }
        let settings = isTemporary
            ? AppSettings(defaults: UserDefaults(suiteName: "chalk.temporary.\(UUID())"))
            : AppSettings()
        if arguments.contains("-skip-onboarding") { settings.hasFinishedOnboarding = true }
        return try AppModel(container: container, settings: settings)
        #else
        return try AppModel(container: ChalkStore.shared(), settings: AppSettings())
        #endif
    }
}
