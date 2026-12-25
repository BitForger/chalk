import SwiftUI

/// A list row that opens a menu wherever it is tapped.
struct PlanOptionsRow<Options: View, Label: View>: View {
    @ViewBuilder let options: Options
    @ViewBuilder let label: Label

    var body: some View {
        Menu {
            options
        } label: {
            HStack {
                label
                    .foregroundStyle(Color.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "ellipsis.circle")
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .accessibilityHint("Shows options")
    }
}
