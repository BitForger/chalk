import SwiftUI

/// A menu picker row. At accessibility text sizes the value goes below the title,
/// because iOS 18 otherwise cuts both off.
struct SettingsPicker<Value: Hashable, Options: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    let color: Color
    @Binding var selection: Value
    @ViewBuilder let options: Options

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading) {
                Text(title)
                    .accessibilityHidden(true)
                Picker(title, selection: $selection) { options }
                    .labelsHidden()
            }
        } else {
            Picker(selection: $selection) {
                options
            } label: {
                SettingsLabel(title, systemImage: systemImage, color: color)
            }
        }
    }
}
