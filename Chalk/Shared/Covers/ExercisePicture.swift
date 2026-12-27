import ChalkCore
import SwiftUI

/// An exercise as a picture: its figure, or the muscle it works when nobody has drawn one yet.
/// Decoration, as the name is always next to it.
struct ExercisePicture: View {
    let exerciseID: String
    var style = CoverStyle.plain
    /// 0 is where the movement starts, 1 where it turns.
    var progress = 1.0

    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        if let figure = FigureLibrary.figure(for: exerciseID) {
            FigureCanvas(figure: figure, progress: progress, colors: style.figure)
                .accessibilityHidden(true)
        } else if let muscle = library.definition(for: exerciseID)?.primaryMuscles.first {
            MuscleCloseUp(muscle: muscle, style: style)
        } else {
            Image(systemName: "dumbbell.fill")
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 40)
                .foregroundStyle(style.highlight)
                .accessibilityHidden(true)
        }
    }

    /// A muscle fills its picture to the edges. A figure needs some room around it.
    static func hasFigure(_ exerciseID: String) -> Bool { FigureLibrary.figure(for: exerciseID) != nil }
}

/// The picture as a rounded square, for rows and covers.
struct ExerciseTile: View {
    let exerciseID: String
    var style = CoverStyle.plain
    var size = 52.0

    var body: some View {
        ExercisePicture(exerciseID: exerciseID, style: style)
            .padding(ExercisePicture.hasFigure(exerciseID) ? size * 0.09 : 0)
            .frame(width: size, height: size)
            .background(style.background)
            .clipShape(.rect(cornerRadius: size * 0.24))
    }
}

/// One muscle, large, on the part of the body around it.
struct MuscleCloseUp: View {
    let muscle: Muscle
    var style = CoverStyle.plain

    var body: some View {
        Canvas { context, size in
            guard let closeUp = BodyShapes.closeUps[muscle], closeUp.frame.width > 0 else { return }
            let scale = min(size.width, size.height) / closeUp.frame.width
            var context = context
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -closeUp.frame.midX, y: -closeUp.frame.midY)
            context.fill(closeUp.body, with: .color(style.ink.opacity(0.16)))
            context.fill(closeUp.muscle, with: .color(style.highlight))
        }
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Muscles", traits: .sampleData) {
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 80))]) {
            ForEach(Muscle.allCases) { muscle in
                VStack {
                    MuscleCloseUp(muscle: muscle, style: .lilac)
                        .frame(width: 80, height: 80)
                        .background(CoverStyle.lilac.background)
                    Text(muscle.name).font(.caption)
                }
            }
        }
    }
}
#endif
