import SwiftUI

extension View {
    /// Selects a number when its field is tapped, so typing replaces it. Put it on the whole screen once.
    /// SwiftUI's own selection needs one more state per field.
    func selectsTappedNumbers() -> some View {
        onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) {
            guard let field = $0.object as? UITextField,
                  [.numberPad, .decimalPad].contains(field.keyboardType) else { return }
            field.selectAll(nil)
        }
    }
}
