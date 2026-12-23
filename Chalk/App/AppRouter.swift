import Foundation
import Observation

enum AppTab: String, Hashable, CaseIterable {
    case home, history, workout, exercises, settings
}

/// Lets any feature switch tabs, for example after starting a routine.
@Observable
final class AppRouter {
    var tab: AppTab = .workout

    /// Handles links from widgets and the Live Activity, such as `chalk://workout`.
    func open(_ url: URL) {
        guard url.scheme == "chalk", let host = url.host(), let tab = AppTab(rawValue: host) else { return }
        self.tab = tab
    }
}
