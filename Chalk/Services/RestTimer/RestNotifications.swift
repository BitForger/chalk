import AudioToolbox
import ChalkCore
import OSLog
import UIKit
import UserNotifications

/// A local notification for when rest ends, or a sound and haptic if the app is open at that moment.
final class RestNotifications: NSObject, RestAlerts, UNUserNotificationCenterDelegate {
    enum Action: Equatable {
        case add(TimeInterval)
        case stop

        init?(identifier: String) {
            switch identifier {
            case "rest.add": self = .add(30)
            case "rest.stop": self = .stop
            default: return nil
            }
        }
    }

    var onAction: ((Action) -> Void)?

    private nonisolated static let identifier = "rest"
    private static let logger = Logger(subsystem: "dev.bitforger.chalk", category: "RestTimer")
    /// Removing a notification blocks its thread until the system answers, which can take minutes. Setting the
    /// categories meanwhile blocks as well. Both froze the app on the main thread, so they take turns here.
    private static let queue = DispatchQueue(label: "dev.bitforger.chalk.rest-notifications", qos: .userInitiated)

    private let center = UNUserNotificationCenter.current()
    /// When the alert should fire. Only the latest value counts, however slowly the system answers.
    private var wanted: Date?
    private var work: Task<Void, Never>?
    private var needsWork = false
    private let settings: AppSettings
    private var sounds: [RestSound: SystemSoundID] = [:]

    init(settings: AppSettings) {
        self.settings = settings
        super.init()
        // Set while the app launches, so an action that launches it is delivered.
        center.delegate = self
        // Ready before the first notification, because `apply` waits for the same queue.
        Self.queue.async {
            UNUserNotificationCenter.current().setNotificationCategories([
                UNNotificationCategory(
                    identifier: Self.identifier,
                    actions: [
                        UNNotificationAction(identifier: "rest.add", title: String(localized: "Add 30 Seconds")),
                        UNNotificationAction(identifier: "rest.stop", title: String(localized: "Stop")),
                    ],
                    intentIdentifiers: [])
            ])
        }
        for sound in RestSound.allCases {
            guard let url = Bundle.main.url(forResource: sound.fileName, withExtension: nil) else { continue }
            var id: SystemSoundID = 0
            AudioServicesCreateSystemSoundID(url as CFURL, &id)
            sounds[sound] = id
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    isolated deinit { sounds.values.forEach { AudioServicesDisposeSystemSoundID($0) } }

    func schedule(at end: Date) {
        wanted = end
        update()
    }

    func cancel() {
        wanted = nil
        update()
    }

    func restDidEnd(at end: Date) {
        wanted = nil
        // Coming back to the app long after the end is not the moment to make noise.
        guard UIApplication.shared.applicationState != .background, end.timeIntervalSinceNow > -2 else { return }
        playSound()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func playSound() {
        if let id = sounds[settings.restSound] { AudioServicesPlaySystemSound(id) }
    }

    /// Does not wait for the permission question, which can stay open for as long as the user likes.
    func finishScheduling() async { await work?.value }

    // MARK: Scheduling

    /// One update runs at a time and repeats if something changed meanwhile, so an older request can never win.
    private func update() {
        needsWork = true
        guard work == nil else { return }
        work = Task {
            await withBackgroundTime {
                while needsWork {
                    needsWork = false
                    await apply()
                }
                work = nil
            }
        }
    }

    private func apply() async {
        guard wanted != nil else { return await remove(includingPending: true) }
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: return askForPermission()
        case .denied: return
        default: break
        }
        // First, because it can take a while, and the time that is left is counted after it.
        await remove(includingPending: false)
        guard let end = wanted, end > .now else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Rest Over")
        content.body = String(localized: "Time for your next set.")
        content.sound = UNNotificationSound(named: UNNotificationSoundName(settings.restSound.fileName))
        content.categoryIdentifier = Self.identifier
        content.interruptionLevel = .timeSensitive // people often train with a Focus on
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(end.timeIntervalSinceNow, 0.1), repeats: false)
        // The same identifier replaces the earlier request.
        do {
            try await center.add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger))
        } catch {
            Self.logger.error("Could not schedule the rest notification: \(error)")
        }
    }

    private func remove(includingPending: Bool) async {
        await withCheckedContinuation { continuation in
            Self.queue.async {
                let center = UNUserNotificationCenter.current()
                if includingPending { center.removePendingNotificationRequests(withIdentifiers: [Self.identifier]) }
                center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
                continuation.resume()
            }
        }
    }

    private func askForPermission() {
        // In the background the question would appear out of nowhere. It is asked at the next start instead.
        guard UIApplication.shared.applicationState != .background else { return }
        Task {
            do {
                if try await center.requestAuthorization(options: [.alert, .sound]) { update() }
            } catch {
                Self.logger.error("Could not ask for notification permission: \(error)")
            }
        }
    }

    @objc private func appDidBecomeActive() {
        // An alert the user has answered by opening the app is only clutter.
        Task { await remove(includingPending: false) }
    }

    // MARK: UNUserNotificationCenterDelegate

    /// `restDidEnd` already plays a sound and haptic in the open app, with or without permission.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let action = Action(identifier: response.actionIdentifier) {
            onAction?(action)
        } else if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
                  let url = URL(string: "chalk://workout") {
            UIApplication.shared.open(url)
        }
        // The app may be suspended as soon as the handler is called.
        Task {
            await finishScheduling()
            completionHandler()
        }
    }
}
