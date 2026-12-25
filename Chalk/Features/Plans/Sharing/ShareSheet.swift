import LinkPresentation
import SwiftUI
import UIKit

/// Opens the system's share sheet from a place on screen. `ShareLink` cannot say when the sheet is up.
final class ShareSheet {
    fileprivate weak var anchor: UIView?
    private weak var screen: UIViewController?

    /// Notes the sheet or window the anchor is in. Call it at the tap: a list can take the row away afterwards.
    func prepare() {
        var controller = anchor.flatMap {
            sequence(first: $0 as UIResponder, next: \.next).lazy.compactMap { $0 as? UIViewController }.first
        }
        while let parent = controller?.parent { controller = parent }
        screen = controller
    }

    /// Returns once the share sheet is on screen, which can take seconds. Does nothing if the screen is gone.
    func present(_ file: URL, title: String) async {
        // Presenting fails without a word otherwise, and the caller would wait forever.
        guard let screen, let view = screen.viewIfLoaded, view.window != nil,
              !screen.isBeingDismissed, screen.presentedViewController == nil
        else { return }

        let activity = UIActivityViewController(
            activityItems: [SharedFile(url: file, title: title)], applicationActivities: nil)
        // iPad shows it as a popover, which must point at something.
        let source = anchor.flatMap { $0.window == nil ? nil : $0 } ?? view
        activity.popoverPresentationController?.sourceView = source
        activity.popoverPresentationController?.sourceRect = source.bounds
        await withCheckedContinuation { continuation in
            screen.present(activity, animated: true) { continuation.resume() }
        }
    }

    /// Put behind the view the share sheet should open from.
    struct Anchor: UIViewRepresentable {
        let sheet: ShareSheet

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = false
            return view
        }

        func updateUIView(_ view: UIView, context: Context) {
            sheet.anchor = view
        }
    }
}

/// A file that the share sheet shows under a title of its own. The system asks for it off the main thread.
private nonisolated final class SharedFile: NSObject, UIActivityItemSource {
    let url: URL
    let title: String

    init(url: URL, title: String) {
        self.url = url
        self.title = title
    }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { url }

    func activityViewController(
        _ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?
    ) -> Any? { url }

    func activityViewController(
        _ controller: UIActivityViewController, subjectForActivityType type: UIActivity.ActivityType?
    ) -> String { title }

    func activityViewControllerLinkMetadata(_ controller: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        return metadata
    }
}
