import ChalkCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var router = router
        @Bindable var watch = model.watch
        @Bindable var sync = model.sync
        // A stack rather than a group, which would cut from onboarding to the app without the fade.
        ZStack {
            // Not a cover: the tabs would show for a moment before it on the first launch.
            if model.isReopeningStore {
                // The screens hold models of the store that is being replaced. Sheets stay, such as Settings with the
                // switch.
                Color(.systemBackground).ignoresSafeArea()
            } else if settings.hasFinishedOnboarding {
                TabView(selection: $router.tab) {
                    Tab("Home", systemImage: "house", value: AppTab.home) {
                        HomeView().upNextInset()
                    }
                    Tab("History", systemImage: "calendar", value: AppTab.history) {
                        HistoryView().upNextInset()
                    }
                    Tab("Progress", systemImage: "chart.line.uptrend.xyaxis", value: AppTab.progress) {
                        ProgressTabView().upNextInset()
                    }
                    Tab("Exercises", systemImage: "list.bullet", value: AppTab.exercises) {
                        ExercisesView().upNextInset()
                    }
                }
                // On iPad the top bar can also open as a sidebar.
                .tabViewStyle(.sidebarAdaptable)
                .upNextAccessory()
                .accessibilityHidden(router.isWorkoutOpen)
                WorkoutLayer()
            } else {
                OnboardingView()
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: settings.hasFinishedOnboarding)
        // Dark during onboarding, for light text in the status bar. Not with `preferredColorScheme`: a sheet that opens
        // as onboarding closes, for a plan or an import, would stay dark.
        .background { WindowAppearance(appearance: settings.hasFinishedOnboarding ? settings.appearance : .dark) }
        .sheet(isPresented: $router.isSettingsOpen, onDismiss: router.settingsDidClose) {
            SettingsView()
                .confirmationHost()
                // A sheet of this view does not take over its style.
                .toggleStyle(.accented)
        }
        .onOpenURL { router.open($0, hasWorkout: model.session.active != nil) }
        .opensTransferFiles()
        .errorAlert($watch.problem)
        .errorAlert($sync.error)
        // Never over a workout.
        .alert("Update Chalk", isPresented: Binding(
            get: { sync.showsUpdateNotice && !router.isWorkoutOpen },
            set: { if !$0, !router.isWorkoutOpen { sync.showsUpdateNotice = false } })) {
            Button("OK", role: .cancel) {}
        } message: {
            SyncUpdateNotice.text
        }
        .receivesInvitations()
        .confirmationHost()
        .toggleStyle(.accented)
        .providesWorkoutCovers()
    }
}

private extension ToggleStyle where Self == SwitchToggleStyle {
    /// Switches are green unless told otherwise.
    static var accented: SwitchToggleStyle { SwitchToggleStyle(tint: .accentColor) }
}

/// The workout over everything else, like the player of a music app.
///
/// Not a full screen cover: finishing and discarding ask a question first, and iOS 27 opens nothing more once a
/// question has closed together with the screen that asked it.
private struct WorkoutLayer: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if router.isWorkoutOpen {
                WorkoutScreen()
                    // Together with hiding the tabs, this keeps VoiceOver inside the workout.
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
            }
        }
        .animation(reduceMotion ? Motion.fade : Motion.screen, value: router.isWorkoutOpen)
    }
}

#Preview(traits: .sampleData) {
    RootView()
}
