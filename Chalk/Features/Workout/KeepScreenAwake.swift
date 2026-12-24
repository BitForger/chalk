import ChalkCore
import SwiftUI
import UIKit

/// Stops the screen from locking while the view is visible, if the user asked for it.
struct KeepScreenAwake: ViewModifier {
    @Environment(AppSettings.self) private var settings
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .onAppear { isVisible = true }
            .onDisappear {
                isVisible = false
                UIApplication.shared.isIdleTimerDisabled = false
            }
            .onChange(of: isVisible && settings.keepsScreenAwake, initial: true) { _, isAwake in
                UIApplication.shared.isIdleTimerDisabled = isAwake
            }
    }
}
