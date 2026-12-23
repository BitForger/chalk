import SwiftUI

/// A row title with a white symbol on a colored tile, as in the Settings app.
struct SettingsLabel: View {
    private let title: LocalizedStringKey
    private let systemImage: String
    private let color: Color
    @ScaledMetric(relativeTo: .body) private var size = 29
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: LocalizedStringKey, systemImage: String, color: Color) {
        self.title = title
        self.systemImage = systemImage
        self.color = color
    }

    var body: some View {
        // Large text needs the room more than the symbol does.
        if dynamicTypeSize.isAccessibilitySize { Text(title) } else { label }
    }

    private var label: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.58, height: size * 0.58)
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(color.gradient, in: .rect(cornerRadius: size * 0.24))
                .accessibilityHidden(true)
        }
    }
}
