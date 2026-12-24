import SwiftUI

/// Changes the icon on the Home Screen. The system remembers the choice.
struct AppIconView: View {
    @State private var selected = AppIcon(assetName: UIApplication.shared.alternateIconName)
    @State private var error: (any Error)?
    @ScaledMetric(relativeTo: .body) private var size = 60

    var body: some View {
        List {
            Section {
                ForEach(AppIcon.allCases) { icon in
                    Button { select(icon) } label: { row(icon) }
                        .accessibilityAddTraits(icon == selected ? .isSelected : [])
                }
            } footer: {
                Text("The icon on Apple Watch is always cobalt.")
            }
        }
        .navigationTitle("App Icon")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($error)
    }

    private func row(_ icon: AppIcon) -> some View {
        HStack(spacing: 16) {
            ChalkMark(ring: icon.ring, block: icon.block)
                .frame(width: iconSize * 0.94, height: iconSize * 0.94)
                .frame(width: iconSize, height: iconSize)
                .background(icon.background, in: shape)
                // Keeps the white icon visible on a white row.
                .overlay { shape.strokeBorder(.separator) }
                .accessibilityHidden(true)
            Text(icon.title)
                .foregroundStyle(Color.primary)
            Spacer(minLength: 0)
            if icon == selected {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
    }

    /// Large text needs the room more than the icon does.
    private var iconSize: Double { min(size, 90) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: iconSize * 0.23) }

    private func select(_ icon: AppIcon) {
        guard icon != selected else { return }
        let previous = selected
        selected = icon
        Task {
            do {
                try await UIApplication.shared.setAlternateIconName(icon.assetName)
            } catch {
                selected = previous
                self.error = error
            }
        }
    }
}

#Preview {
    NavigationStack { AppIconView() }
}
