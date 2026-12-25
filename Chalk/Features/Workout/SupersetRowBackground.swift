import SwiftUI

/// The usual row background, lightly tinted once a set is done, with a stripe down the side that ties the
/// exercises of a superset together.
struct SupersetRowBackground: View {
    let isGrouped: Bool
    var isCompleted = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Rectangle()
            .fill(Color(uiColor: .secondarySystemGroupedBackground))
            .overlay {
                // The light strength is hard to see on a dark row.
                Rectangle().fill(.tint).opacity(isCompleted ? (colorScheme == .dark ? 0.12 : 0.08) : 0)
            }
            .overlay(alignment: .leading) {
                if isGrouped { Rectangle().fill(.tint).frame(width: 4) }
            }
    }
}
