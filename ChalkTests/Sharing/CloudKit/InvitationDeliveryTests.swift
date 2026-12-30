import Testing
import UIKit
@testable import Chalk

/// Unit tests run inside the app, so its scene is there.
@MainActor @Suite struct InvitationDeliveryTests {
    /// Without `ChalkAppDelegate`, nothing receives the invitation and SwiftUI drops it silently.
    @Test func theSceneTakesInvitations() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first { $0 is UIWindowScene })
        let delegate = try #require(scene.delegate as? NSObject)
        #expect(delegate.responds(to: #selector(UIWindowSceneDelegate.windowScene(_:userDidAcceptCloudKitShareWith:))))
    }

    @Test func iOSMayOpenInvitationsInChalk() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "CKSharingSupported") as? Bool == true)
    }
}
