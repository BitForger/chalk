import ChalkCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var router = router
        @Bindable var watch = model.watch
        // A stack rather than a group, which would cut from onboarding to the app without the fade.
        ZStack {
            // Not a cover: the tabs would show for a moment before it on the first launch.
            if settings.hasFinishedOnboarding {
                TabView(selection: $router.tab) {
                    Tab("Home", systemImage: "house", value: AppTab.home) {
                        HomeView().runningWorkoutInset()
                    }
                    Tab("History", systemImage: "calendar", value: AppTab.history) {
                        HistoryView().runningWorkoutInset()
                    }
                    Tab("Workout", systemImage: "dumbbell", value: AppTab.workout) {
                        WorkoutTabView()
                    }
                    Tab("Exercises", systemImage: "list.bullet", value: AppTab.exercises) {
                        ExercisesView().runningWorkoutInset()
                    }
                    Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                        SettingsView().runningWorkoutInset()
                    }
                }
                // On iPad the top bar can also open as a sidebar.
                .tabViewStyle(.sidebarAdaptable)
                .runningWorkoutAccessory()
            } else {
                OnboardingView()
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: settings.hasFinishedOnboarding)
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
