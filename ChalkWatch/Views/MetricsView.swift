import SwiftUI

/// Time, heart rate and energy.
struct MetricsView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if let workout = model.workout {
                    Text(timerInterval: workout.startedAt...Date.distantFuture, countsDown: false)
                        .font(.title.monospacedDigit())
                        .foregroundStyle(.yellow)
                        .accessibilityLabel("Elapsed time")
                    if let rest = workout.rest, rest.end > .now { RestCountdown(rest: rest).font(.title3) }
                }
                if model.recorder.isRunning {
                    metric(model.recorder.heartRate, unit: "BPM", image: "heart.fill", color: .red, name: "Heart rate")
                    metric(model.recorder.activeCalories, unit: "CAL", image: "flame.fill", color: .pink, name: "Active calories")
                } else if let problem = model.recordingProblem {
                    Text(problem.text).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        }
    }

    private func metric(
        _ value: Double?, unit: LocalizedStringKey, image: String, color: Color, name: LocalizedStringKey
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: image).foregroundStyle(color)
            Text(value?.formatted(.number.precision(.fractionLength(0))) ?? "--").font(.title2.monospacedDigit())
            Text(unit).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(value?.formatted(.number.precision(.fractionLength(0))) ?? String(localized: "No reading"))
    }
}

extension WatchModel.RecordingProblem {
    fileprivate var text: LocalizedStringKey {
        switch self {
        case .failed:
            "Heart rate is not being recorded. Check that Chalk may use Health in Settings on your watch. Your sets are still logged."
        case .abandoned: "Recording stopped because nothing happened for a long time. Your sets are still logged."
        }
    }
}
