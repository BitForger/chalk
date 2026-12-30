import CloudKit
import UIKit

/// Only here to receive sharing invitations, for which SwiftUI has nothing.
final class ChalkAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowApplication { configuration.delegateClass = ChalkSceneDelegate.self }
        return configuration
    }
}

/// SwiftUI still makes the window and handles links. It passes on to this what it does not handle itself.
final class ChalkSceneDelegate: NSObject, UIWindowSceneDelegate {
    /// The invitation started the app.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let metadata = options.cloudKitShareMetadata { receive(metadata) }
    }

    /// The app was already running.
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        receive(metadata)
    }

    private func receive(_ metadata: CKShare.Metadata) {
        InvitationInbox.shared.pending = .cloudKit(metadata)
    }
}
