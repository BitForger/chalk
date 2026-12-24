import ChalkCore
import SwiftUI

struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab("Home", systemImage: "house", value: AppTab.home) { HomeView() }
            Tab("History", systemImage: "calendar", value: AppTab.history) { HistoryView() }
            Tab("Workout", systemImage: "dumbbell", value: AppTab.workout) { WorkoutTabView() }
            Tab("Exercises", systemImage: "list.bullet", value: AppTab.exercises) { ExercisesView() }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) { SettingsView() }
        }
        .preferredColorScheme(settings.appearance.colorScheme)
        .onOpenURL(perform: router.open)
        .opensTransferFiles()
        .fullScreenCover(isPresented: .constant(!settings.hasFinishedOnboarding)) { OnboardingView() }
    }
}

extension Appearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

#Preview(traits: .sampleData) {
    RootView()
}
