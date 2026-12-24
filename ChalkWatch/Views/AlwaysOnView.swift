import SwiftUI

/// The dimmed screen while the wrist is down: only what is worth a glance, nothing bright and no buttons.
struct AlwaysOnView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        if let workout = model.workout {
            VStack(alignment: .leading, spacing: 4) {
                if let (exercise, index) = model.selection {
                    let set = exercise.sets[index]
                    Text(exercise.name).font(.headline).lineLimit(2)
                    Text(set.title(at: index, of: exercise.sets)).font(.caption).foregroundStyle(.secondary)
                    if let summary = model.values.summary(exercise.tracking, workout.units) {
                        Text(summary).font(.title3)
                    }
                }
                if let rest = workout.rest, rest.end > .now { RestCountdown(rest: rest).font(.title2) }
                if let heartRate = model.recorder.heartRate {
                    Label(heartRate.formatted(.number.precision(.fractionLength(0))), systemImage: "heart")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        }
    }
}
