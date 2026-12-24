import SwiftUI

extension View {
    /// A Done button between a form and the keyboard, for number pads, which have none.
    /// Not a keyboard toolbar: that one floats over the form from iOS 26 and covers the field being edited.
    func keyboardDoneBar(isShown: Bool, onDone: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            self
            if isShown {
                HStack {
                    Spacer()
                    Button(action: onDone) { Text("Done").bold().frame(minHeight: 32) }
                        .buttonStyle(.bordered)
                }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .padding(.horizontal)
                .padding(.vertical, 6)
                .background(.bar)
            }
        }
    }
}
