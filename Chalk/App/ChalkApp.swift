import ChalkCore
import SwiftData
import SwiftUI

@main
struct ChalkApp: App {
    @UIApplicationDelegateAdaptor private var delegate: ChalkAppDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var launch: Result<AppModel, any Error>

    /// Launches here, not in the property's default value, which SwiftUI only evaluates once a scene appears.
    /// A Live Activity button starts the app without one.
    init() {
        _launch = State(initialValue: Result { try AppModel.launch() })
    }

    var body: some Scene {
        WindowGroup {
            switch launch {
            #if DEBUG
            case .success where ProcessInfo.processInfo.arguments.contains("-figure-gallery"):
                FigureGalleryView()
            #endif
            case .success(let model):
                RootView()
                    .environment(model)
                    .environment(model.session)
                    .environment(model.library)
                    .environment(model.settings)
                    .environment(model.plates)
                    .environment(model.restTimer)
                    .environment(model.router)
                    .modelContainer(model.container)
                    .onChange(of: scenePhase) {
                        // The user was told when the change first failed to save.
                        if scenePhase != .active { try? model.session.saveIfNeeded() }
                    }
            case .failure(let error):
                // Never delete the store to recover. The user's history may still be in it.
                ContentUnavailableView {
                    Label("Chalk Couldn’t Open Your Workouts", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("Your data has not been changed. \(error.localizedDescription)")
                } actions: {
                    Button("Try Again") { launch = Result { try AppModel.launch() } }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}
