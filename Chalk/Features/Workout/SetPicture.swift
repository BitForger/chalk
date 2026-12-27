import ChalkCore
import SwiftUI

/// The large picture of the exercise on screen. In a superset, the one to go straight on to stands beside it.
/// Gives its height to whatever else needs it.
struct SetPicture: View {
    let exerciseID: String
    let name: String
    let nextExerciseID: String?

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .topLeading) {
                CoverStyle.stage.background
                picture
            }
            .clipShape(.rect(cornerRadius: 28))
            if let nextExerciseID {
                ZStack(alignment: .topLeading) {
                    CoverStyle.plain.background
                    ExercisePicture(exerciseID: nextExerciseID)
                        .padding(ExercisePicture.hasFigure(nextExerciseID) ? 12 : 0)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    caption("Then", .plain)
                }
                .clipShape(.rect(cornerRadius: 28))
                .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.32, 180) }
                .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder private var picture: some View {
        if let figure = FigureLibrary.figure(for: exerciseID) {
            if reduceMotion {
                FigureCanvas(figure: figure, progress: 1, colors: CoverStyle.stage.figure)
                    .padding(12)
                    .accessibilityHidden(true)
            } else {
                MovingFigure(figure: figure, name: name, colors: CoverStyle.stage.figure, still: 1)
                    .padding(12)
                    .id(exerciseID)
            }
        } else {
            ExercisePicture(exerciseID: exerciseID, style: .stage)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let muscle = library.definition(for: exerciseID)?.primaryMuscles.first {
                caption(LocalizedStringKey(muscle.name), .stage)
            }
        }
    }

    private func caption(_ text: LocalizedStringKey, _ style: CoverStyle) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(style.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}
