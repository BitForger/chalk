import ChalkCore
import SwiftUI

/// Applies the appearance setting to the whole window. `preferredColorScheme` is not enough:
/// a sheet that is already open keeps its old colors when the setting changes.
struct WindowAppearance: UIViewRepresentable {
    let appearance: Appearance

    func makeUIView(context: Context) -> StyleView { StyleView() }

    func updateUIView(_ view: StyleView, context: Context) {
        view.style = switch appearance {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    final class StyleView: UIView {
        var style = UIUserInterfaceStyle.unspecified {
            didSet { window?.overrideUserInterfaceStyle = style }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            window?.overrideUserInterfaceStyle = style
        }
    }
}
