import SwiftUI

extension View {
    /// Keeps the navigation bar on screen while a list scrolls. iPhone Duo hides it by default, and with it
    /// the button that finishes what the screen is for.
    @ViewBuilder
    func navigationBarStays() -> some View {
        if #available(iOS 27, *) {
            toolbarMinimizationBehavior(.never, for: .navigationBar)
        } else {
            self
        }
    }
}
