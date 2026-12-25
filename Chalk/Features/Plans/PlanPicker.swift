import SwiftUI

/// A menu picker row. At accessibility text sizes the choices get their own screen,
/// because a menu's value is cut off in the middle.
struct PlanPicker<Value: Hashable, Options: View>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    @ViewBuilder let options: Options

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            Picker(title, selection: $selection) { options }
                .pickerStyle(.navigationLink)
        } else {
            Picker(title, selection: $selection) { options }
        }
    }
}
