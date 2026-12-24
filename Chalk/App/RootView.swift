import ChalkCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var router = router
        @Bindable var watch = model.watch
        Group {
            // Not a cover: the tabs would show for a moment before it on the first launch.
            if settings.hasFinishedOnboarding {
                TabView(selection: $router.tab) {
                    Tab("Home", systemImage: "house", value: AppTab.home) { HomeView() }
                    Tab("History", systemImage: "calendar", value: AppTab.history) { HistoryView() }
                    Tab("Workout", systemImage: "dumbbell", value: AppTab.workout) { WorkoutTabView() }
                    Tab("Exercises", systemImage: "list.bullet", value: AppTab.exercises) { ExercisesView() }
                    Tab("Settings", systemImage: "gearshape", value: AppTab.settings) { SettingsView() }
                }
            } else {
                OnboardingView()
            }
        }
        // Switches are green unless told otherwise.
        .toggleStyle(SwitchToggleStyle(tint: .accentColor))
        .background { WindowAppearance(appearance: settings.appearance) }
        .onOpenURL(perform: router.open)
        .opensTransferFiles()
        .errorAlert($watch.problem)
        .confirmationHost()
    }
}

#Preview(traits: .sampleData) {
    RootView()
}
