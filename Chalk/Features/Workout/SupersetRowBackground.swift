import SwiftUI

/// The usual row background, with a stripe down the side that ties the exercises of a superset together.
struct SupersetRowBackground: View {
    let isGrouped: Bool

    var body: some View {
        Rectangle()
            .fill(Color(uiColor: .secondarySystemGroupedBackground))
            .overlay(alignment: .leading) {
                if isGrouped { Rectangle().fill(.tint).frame(width: 4) }
            }
    }
}
