import QuickLook
import SwiftUI

/// Shows a plan file in Quick Look. Messages opens a file only if it has a preview, so without this one tapping a plan
/// there does nothing. Adding the plan is left to the app, which the preview opens.
final class PreviewViewController: UIViewController, QLPreviewingController {
    func preparePreviewOfFile(at url: URL) async throws {
        // `nil` is a file with the ending of a plan that holds something else, such as a backup.
        guard let file = await TransferFileLoader.plan(at: url) else { throw CocoaError(.fileReadCorruptFile) }
        show(try PlanPreview(file: file, link: PlanLink.url(for: await TransferFileLoader.data(at: url))))
    }

    private func show(_ preview: PlanPreview) {
        let controller = UIHostingController(rootView: preview)
        addChild(controller)
        controller.view.frame = view.bounds
        controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(controller.view)
        controller.didMove(toParent: self)
    }
}
