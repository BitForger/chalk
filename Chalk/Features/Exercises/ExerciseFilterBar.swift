import ChalkCore
import SwiftUI

/// Filter buttons above the exercise list. A filter in use is filled in and shows its value.
struct ExerciseFilterBar: View {
    @Binding var filter: ExerciseFilter

    var body: some View {
        ScrollView(.horizontal) {
            buttons
        }
        .scrollIndicators(.hidden)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var buttons: some View {
        HStack {
            if filter.hasFilters {
                Button { filter.clearFilters() } label: {
                    Label("Clear Filters", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                        .filterChipLabel(isActive: false)
                }
                .filterChipBackground(isActive: false)
            }
            Button { filter.favoritesOnly.toggle() } label: {
                Label("Favorites", systemImage: filter.favoritesOnly ? "heart.fill" : "heart")
                    .filterChipLabel(isActive: filter.favoritesOnly)
            }
            .filterChipBackground(isActive: filter.favoritesOnly)
            .accessibilityAddTraits(filter.favoritesOnly ? .isSelected : [])
            Menu {
                Picker("Muscle", selection: $filter.muscle) {
                    Text("All Muscles").tag(Muscle?.none)
                    ForEach(Muscle.allCases) { Text($0.name).tag(Optional($0)) }
                }
            } label: {
                FilterMenuLabel(title: "Muscle", value: filter.muscle?.name)
            }
            .filterChipBackground(isActive: filter.muscle != nil)
            Menu {
                Picker("Equipment", selection: $filter.equipment) {
                    Text("All Equipment").tag(Equipment?.none)
                    ForEach(Equipment.allCases) { Text($0.name).tag(Optional($0)) }
                }
            } label: {
                FilterMenuLabel(title: "Equipment", value: filter.equipment?.name)
            }
            .filterChipBackground(isActive: filter.equipment != nil)
        }
        .buttonStyle(.plain)
        .padding(.horizontal)
    }
}

private struct FilterMenuLabel: View {
    let title: LocalizedStringKey
    let value: String?

    var body: some View {
        HStack {
            if let value { Text(value) } else { Text(title) }
            Image(systemName: "chevron.down")
                .imageScale(.small)
                .accessibilityHidden(true)
        }
        .filterChipLabel(isActive: value != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value ?? String(localized: "All"))
    }
}

private extension View {
    func filterChipLabel(isActive: Bool) -> some View {
        font(.subheadline)
            .foregroundStyle(isActive ? AnyShapeStyle(.background) : AnyShapeStyle(Color.primary))
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
    }

    /// Goes on the control itself, because a menu draws its label twice and a translucent fill would darken.
    func filterChipBackground(isActive: Bool) -> some View {
        background {
            Capsule()
                .fill(isActive ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.1)))
                .padding(.vertical, 4)
        }
    }
}
