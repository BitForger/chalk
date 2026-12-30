import Foundation
import Observation

enum AppTab: String, Hashable, CaseIterable {
    case home, history, progress, exercises
}

enum PartnersPage: Hashable {
    case all
    case partner(Partner.ID)
}

/// Which screen the app shows. Lets any feature switch tabs or open the workout.
@Observable
final class AppRouter {
    var tab: AppTab = .home
    /// The pages open on Home.
    var homePath: [HomeRoute] = []
    /// What History shows of training partners. `nil` for the user's own workouts.
    var partners: PartnersPage?
    /// The partner opened from the list of all. Kept here, like the workout, so that `open` can close it.
    var chosenPartner: Partner.ID? {
        didSet { if chosenPartner != oldValue { partnerWorkout = nil } }
    }
    /// The partner's workout open in History.
    var partnerWorkout: PartnerWorkout.ID?
    /// Whether the workout covers the tabs. Closing it leaves the workout running.
    var isWorkoutOpen = false
    var isSettingsOpen = false {
        didSet { if isSettingsOpen { isSettingsOnScreen = true } }
    }
    /// Stays true until Settings has slid away. No other sheet can open before that.
    var isSettingsOnScreen = false

    /// Whether Settings shows its Import & Backup screen.
    var isImportOpen = false

    func openImport() {
        isImportOpen = true
        isSettingsOpen = true
    }

    func settingsDidClose() {
        isSettingsOnScreen = false
        isImportOpen = false
    }

    /// Shows a routine's page on Home.
    func openRoutine(_ id: UUID) {
        tab = .home
        homePath = [.routine(id)]
    }

    /// Shows training partners in History.
    func open(_ partners: PartnersPage) {
        tab = .history
        closePartners()
        self.partners = partners
        isSettingsOpen = false
    }

    func closePartners() {
        partners = nil
        chosenPartner = nil
        partnerWorkout = nil
    }

    /// Back to the first screens, for when all data is replaced.
    func reset() {
        homePath = []
        closePartners()
        isWorkoutOpen = false
        isSettingsOpen = false
    }

    /// Handles links from widgets and the Live Activity, such as `chalk://workout`.
    /// - Parameter hasWorkout: Without a workout in progress, that link leads to Home, where one is started.
    func open(_ url: URL, hasWorkout: Bool) {
        guard url.scheme == "chalk", let host = url.host() else { return }
        switch host {
        case "workout":
            tab = .home
            isWorkoutOpen = hasWorkout
            isSettingsOpen = false
        case "settings":
            isSettingsOpen = true
        default:
            guard let tab = AppTab(rawValue: host) else { return }
            self.tab = tab
            isWorkoutOpen = false
            isSettingsOpen = false
        }
    }
}
