import ChalkCore
import SwiftUI

/// Names, main muscle and equipment. Used by the tab, the picker and the hidden list.
struct ExerciseRow: View {
    let exercise: ExerciseDefinition
    let isFavorite: Bool

    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .body) private var iconWidth = 28

    var body: some View {
        HStack {
            // The largest text needs the whole width. The equipment is written below the name anyway.
            if !textSize.isAccessibilitySize {
                Image(systemName: exercise.equipment.exerciseSymbol)
                    .foregroundStyle(.tint)
                    .frame(width: iconWidth)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading) {
                Text(exercise.name)
                    .foregroundStyle(Color.primary)
                if let alsoCalled = exercise.alsoCalled {
                    Text(alsoCalled)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
                Text(details)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                if isFavorite && textSize.isAccessibilitySize { favoriteMark }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if isFavorite && !textSize.isAccessibilitySize { favoriteMark }
        }
        .accessibilityElement(children: .combine)
    }

    private var favoriteMark: some View {
        Image(systemName: "heart.fill")
            .font(.footnote)
            .foregroundStyle(.pink)
            .accessibilityLabel("Favorite")
    }

    private var details: String {
        var parts = [exercise.equipment.name]
        if let muscle = exercise.primaryMuscles.first { parts.insert(muscle.name, at: 0) }
        if exercise.isCustom { parts.append(String(localized: "Custom")) }
        return parts.joined(separator: " · ")
    }
}
