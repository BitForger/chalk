import ChalkCore
import SwiftUI

/// A front and a back body with each muscle shaded by how much it is trained. Give it a height; 80 to 400
/// points read well.
struct MuscleMapView: View {
    private let levels: [Muscle: MuscleLoad.Level]
    private let spoken: String

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// VoiceOver reads the range of each level. With a summary at hand, `init(summary:)` reads the sets.
    init(levels: [Muscle: MuscleLoad.Level]) {
        self.levels = levels
        spoken = levels.filter { $0.value != .none }
            .sorted { ($1.value, $0.key.rawValue) < ($0.value, $1.key.rawValue) }
            .map { "\($0.key.name), \($0.value.rangeWithUnit)" }
            .formatted(.list(type: .and, width: .narrow))
    }

    init(summary: MuscleLoadSummary) {
        levels = summary.levels
        spoken = summary.loads
            .map { "\($0.muscle.name), \(SetCount.sets($0.planned))" }
            .formatted(.list(type: .and, width: .narrow))
    }

    var body: some View {
        let shading = MuscleShading(colorScheme: colorScheme, contrast: contrast)
        ZStack {
            BodyShape(drawing: BodyShapes.body).fill(shading.body)
            ForEach(Muscle.allCases) { muscle in
                BodyShape(drawing: BodyShapes.muscles[muscle] ?? Path())
                    .fill(shading.color(levels[muscle] ?? .none))
            }
        }
        .animation(reduceMotion ? nil : Motion.number, value: levels)
        .aspectRatio(BodyShapes.size, contentMode: .fit)
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel("Muscles trained")
        .accessibilityValue(spoken.isEmpty ? String(localized: "No muscles to show yet") : spoken)
    }
}

extension MuscleLoadSummary {
    var levels: [Muscle: MuscleLoad.Level] {
        Dictionary(uniqueKeysWithValues: loads.map { ($0.muscle, $0.level) })
    }
}

#if DEBUG
/// For previews: five kinds of exercise that together reach every shade.
extension MuscleLoadSummary {
    static func preview(done: Int = 0, skipped: Bool = false) -> MuscleLoadSummary {
        let exercises: [(sets: Int, primary: [Muscle], secondary: [Muscle])] = [
            (9, [.quadriceps], [.glutes, .lowerBack]),
            (6, [.chest, .glutes], [.triceps, .shoulders]),
            (6, [.middleBack], [.biceps, .lats]),
            (3, [.hamstrings, .calves], [.abdominals]),
            (1, [.neck], [.forearms, .traps]),
        ]
        var remaining = done
        return MuscleLoadSummary(exercises: exercises.enumerated().map { index, exercise in
            let completed = min(remaining, exercise.sets)
            remaining -= completed
            return (
                definition: ExerciseDefinition(
                    id: "preview-\(index)", name: "", primaryMuscles: exercise.primary,
                    secondaryMuscles: exercise.secondary),
                sets: (0..<exercise.sets).map { (kind: SetKind.working, isCompleted: $0 < completed) })
        } + (skipped ? [(definition: nil, sets: [(kind: SetKind.working, isCompleted: false)])] : []))
    }

    static let empty = MuscleLoadSummary(exercises: [])
}

#Preview("Large") {
    MuscleMapView(summary: .preview()).frame(height: 400).padding()
}

#Preview("Small, dark") {
    MuscleMapView(summary: .preview()).frame(height: 80).padding().preferredColorScheme(.dark)
}

#Preview("Nothing trained") {
    MuscleMapView(levels: [:]).frame(height: 200).padding()
}

#Preview("All steps") {
    HStack {
        ForEach(MuscleLoad.Level.allCases, id: \.self) { level in
            MuscleMapView(levels: Dictionary(uniqueKeysWithValues: Muscle.allCases.map { ($0, level) }))
        }
    }
    .frame(height: 100)
    .padding()
}
#endif
