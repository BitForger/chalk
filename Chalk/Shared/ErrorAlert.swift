import SwiftUI

extension View {
    /// Shows an error to the user. Set `error` from a `catch` block; dismissing clears it.
    func errorAlert(_ error: Binding<(any Error)?>) -> some View {
        alert(
            "Something Went Wrong",
            isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } }),
            presenting: error.wrappedValue
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.localizedDescription)
        }
    }
}
