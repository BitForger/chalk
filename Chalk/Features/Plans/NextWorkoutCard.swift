import ChalkCore
import SwiftUI

/// The next workout of a plan on its cover, with a button that starts it.
struct NextWorkoutCard: View {
    /// The plan's name, where that is not on screen already.
    var planName: String?
    let routine: Routine
    /// The plan's length of a workout, when it has one.
    let minutes: Int?
    let openHint: LocalizedStringKey
    let onOpen: () -> Void
    let onStart: () -> Void

    @Environment(\.workoutCovers) private var covers
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let exerciseIDs = routine.orderedExercises.map(\.exerciseID)
        let cover = covers.cover(routineID: routine.id, exerciseIDs: exerciseIDs)
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let planName {
                            Text(planName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(cover.style.secondaryInk)
                        }
                        Text("Next: \(routine.name)")
                            .font(.title2.bold())
                        Text(RoutineLength.text(exercises: exerciseIDs.count, minutes: minutes))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(cover.style.secondaryInk)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    // The largest text needs the whole width.
                    if let exerciseID = cover.exerciseID, !typeSize.isAccessibilitySize {
                        ExercisePicture(exerciseID: exerciseID, style: cover.style)
                            .frame(width: 104, height: 104)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text(openHint))
            Button(action: onStart) {
                Label("Start", systemImage: "play.fill")
                    .font(.headline)
                    .foregroundStyle(Brand.cobalt)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(.white, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start \(routine.name)")
            .accessibilityInputLabels(["Start \(routine.name)", "Start"])
        }
        .foregroundStyle(cover.style.ink)
        .padding(18)
        .background(cover.style.background, in: .rect(cornerRadius: 28))
    }
}

enum RoutineLength {
    /// `5 exercises, 45 min`
    static func text(exercises: Int, minutes: Int?) -> String {
        let count = String(AttributedString(localized: "^[\(exercises) exercise](inflect: true)").characters)
        guard let minutes else { return count }
        return "\(count), \(String(localized: "\(minutes) min"))"
    }
}
