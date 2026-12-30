import CloudKit
import SwiftUI

/// The system's sheet to invite people, see who has access, remove them, or stop sharing. Show it in a `.sheet`,
/// which also works on iPad.
struct InviteSheet: UIViewControllerRepresentable {
    let share: OwnShare
    /// After someone was invited or removed.
    let onSave: () -> Void
    /// iCloud has deleted the share, but not the copies: `stopSharing()` still has to delete the zone.
    let onStop: () -> Void
    let onFail: (any Error) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(sheet: self) }

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share.share, container: CloudKitSharing.container)
        controller.availablePermissions = [.allowPrivate, .allowReadOnly]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {
        context.coordinator.sheet = self
    }

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        var sheet: InviteSheet

        init(sheet: InviteSheet) { self.sheet = sheet }

        func itemTitle(for controller: UICloudSharingController) -> String? { CloudKitSharing.title }

        func cloudSharingControllerDidSaveShare(_ controller: UICloudSharingController) { sheet.onSave() }

        func cloudSharingControllerDidStopSharing(_ controller: UICloudSharingController) { sheet.onStop() }

        func cloudSharingController(_ controller: UICloudSharingController, failedToSaveShareWithError error: any Error) {
            sheet.onFail(SharingError.mapped(error, zone: .own))
        }
    }
}
