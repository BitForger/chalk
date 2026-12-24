import ChalkCore
import SwiftUI

/// An error to show, and what to do once the user has read it.
///
/// After a `SaveError` the change has happened and only writing it failed. The screen must then carry on
/// as after a success, but not before the alert is closed, because leaving would take the alert away.
struct ErrorThenAction {
    var error: (any Error)?
    private var action: (() -> Void)?

    /// Runs `change`, then `next`. When only saving failed, `next` waits for the alert to close.
    /// After any other error nothing has changed, so `next` never runs.
    mutating func attempt(_ change: () throws -> Void, then next: @escaping () -> Void) {
        do {
            try change()
            next()
        } catch {
            self.error = error
            action = error is SaveError ? next : nil
        }
    }

    mutating func takeAction() -> (() -> Void)? {
        defer { action = nil }
        return action
    }
}

extension View {
    func errorAlert(_ state: Binding<ErrorThenAction>) -> some View {
        errorAlert(state.error)
            .onChange(of: state.wrappedValue.error == nil) { _, isClosed in
                if isClosed { state.wrappedValue.takeAction()?() }
            }
    }
}
