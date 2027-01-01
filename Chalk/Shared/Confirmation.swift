import SwiftUI

/// A question to answer before something is deleted, ended or changed in many places.
struct Confirmation {
    let title: Text
    var message: Text?
    let button: LocalizedStringKey
    var role: ButtonRole? = .destructive
    var cancel: LocalizedStringKey = "Cancel"
    let action: () -> Void
}

struct ConfirmAction {
    fileprivate let ask: (Confirmation) -> Void

    func callAsFunction(
        _ title: Text, message: Text? = nil, button: LocalizedStringKey, role: ButtonRole? = .destructive,
        cancel: LocalizedStringKey = "Cancel", action: @escaping () -> Void
    ) {
        ask(Confirmation(title: title, message: message, button: button, role: role, cancel: cancel, action: action))
    }
}

extension EnvironmentValues {
    /// Asks the user. The question belongs to the nearest `confirmationHost()`, not to the view that asks.
    @Entry var confirm = ConfirmAction { _ in assertionFailure("Add confirmationHost() to this sheet") }
}

extension View {
    /// Shows the questions asked with `confirm` anywhere inside. The app has one, and so has every sheet that asks.
    ///
    /// A dialog attached to a row or screen that its own button removes is torn down while it is closing.
    /// On iOS 27 no sheet, alert or menu opens after that until the app is started again.
    func confirmationHost() -> some View { modifier(ConfirmationHost()) }
}

private struct ConfirmationHost: ViewModifier {
    @State private var question: Confirmation?

    func body(content: Content) -> some View {
        content
            .environment(\.confirm, ConfirmAction { question = $0 })
            // An alert, because an action sheet would need the view that asked to point at on iPad.
            .alert(
                question?.title ?? Text(verbatim: ""),
                isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }), presenting: question
            ) { question in
                Button(question.button, role: question.role, action: question.action)
                Button(question.cancel, role: .cancel) {}
            } message: { question in
                question.message
            }
    }
}
