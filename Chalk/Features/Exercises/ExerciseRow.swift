import ChalkCore
import SwiftUI

/// Names, main muscle and equipment. Used by the tab, the picker and the hidden list.
struct ExerciseRow: View {
    let exercise: ExerciseDefinition
    let isFavorite: Bool

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 12) {
            // The largest text needs the whole width. The muscle is written below the name anyway.
            if !textSize.isAccessibilitySize { ExerciseTile(exerciseID: exercise.id, size: 48) }
            VStack(alignment: .leading, spacing: 1) {
                Text(exercise.name)
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                Text(details)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                if let alsoCalled = exercise.alsoCalled {
                    Text(alsoCalled)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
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
        return parts.joined(separator: ", ")
    }
}
