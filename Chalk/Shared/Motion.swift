import SwiftUI

/// The app's few animations, so that the same kind of change always moves the same way.
enum Motion {
    /// One screen taking the place of another.
    static let screen = Animation.spring(duration: 0.42, bounce: 0.12)
    /// Rows and bars making room for each other.
    static let row = Animation.snappy(duration: 0.28)
    /// Numbers rolling to a new value.
    static let number = Animation.snappy(duration: 0.4)
    /// What is left of all of them with Reduce Motion on.
    static let fade = Animation.easeInOut(duration: 0.2)
}

extension AnyTransition {
    /// For the screens of the Workout tab. The old one leaves at once, never animated: it may show a workout
    /// that was just deleted, and drawing that again can crash iOS 18.
    static func screen(reduceMotion: Bool) -> AnyTransition {
        .asymmetric(
            insertion: reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 32)),
            removal: .identity)
    }
}
