import Foundation
import UserNotifications
import WatchKit

/// Tells the user that the rest is over, also while the wrist is down.
final class RestAlert {
    private var end: Date?
    private var hasSession = false
    private var haptic: Task<Void, Never>?
    private var generation = 0
    private static let notificationID = "rest"

    /// - Parameter hasSession: whether a workout session keeps the app running in the background.
    ///   Without one the app sleeps when the wrist is down, so a notification has to do it.
    func update(end: Date?, hasSession: Bool, onEnd: @escaping () -> Void) {
        guard end != self.end || hasSession != self.hasSession else { return }
        self.end = end
        self.hasSession = hasSession
        generation += 1
        haptic?.cancel()
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        guard let end, end > .now else { return }

        haptic = Task {
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            // Waking up much later means the app was asleep and the notification has already been shown.
            if end.timeIntervalSinceNow > -5 { WKInterfaceDevice.current().play(.notification) }
            onEnd()
        }
        if !hasSession { notify(at: end) }
    }

    private func notify(at end: Date) {
        #if DEBUG
        // The question would cover the App Store pictures, and a script cannot answer it.
        if WatchDebugScript.isForStorePictures { return }
        #endif
        let generation = generation
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            // The rest may have changed while the user was asked.
            guard generation == self.generation, end.timeIntervalSinceNow > 0 else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Rest Is Over")
            content.body = String(localized: "Time for your next set.")
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: end.timeIntervalSinceNow, repeats: false)
            try? await center.add(
                UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: trigger))
        }
    }
}
