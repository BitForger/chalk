import ChalkCore
import SwiftUI

/// Takes the place of the workout once it is finished.
struct WorkoutSummaryView: View {
    let summary: FinishedWorkoutSummary
    let onView: () -> Void
    let onDone: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isRevealed = false

    var body: some View {
        let shows = isRevealed || reduceMotion
        List {
            if summary.saveError == nil {
                Section {
                    VStack(spacing: 12) {
                        CompletionMark(isDrawn: shows)
                        Text("Workout Saved").font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            Section {
                SummaryFigure(
                    name: "Duration", value: summary.duration.workoutLength,
                    start: TimeInterval(0).workoutLength, shows: shows)
                SummaryFigure(name: "Sets", value: summary.setCount.formatted(), start: 0.formatted(), shows: shows)
                if summary.volumeKilograms > 0 {
                    SummaryFigure(
                        name: "Volume", value: settings.weightUnit.volume(fromKilograms: summary.volumeKilograms),
                        start: settings.weightUnit.volume(fromKilograms: 0), shows: shows)
                }
            } footer: {
                if let saveError = summary.saveError {
                    Label(saveError.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
            if summary.saveError == nil {
                Section { Button("View Workout", systemImage: "list.bullet.rectangle", action: onView) }
            }
            if !summary.records.isEmpty {
                Section("New Records") {
                    ForEach(Array(summary.records.enumerated()), id: \.element.id) { index, record in
                        Label {
                            VStack(alignment: .leading) {
                                Text(record.exerciseName)
                                Text(WorkoutRecordBook.names(of: record.kinds))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "trophy.fill")
                                .foregroundStyle(.orange)
                                .scaleEffect(shows ? 1 : 0.4)
                                .opacity(shows ? 1 : 0)
                                .animation(
                                    .spring(duration: 0.4, bounce: 0.4).delay(0.45 + 0.08 * Double(min(index, 5))),
                                    value: shows)
                        }
                    }
                }
            }
        }
        .navigationTitle(summary.title.isEmpty ? String(localized: "Workout") : summary.title)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
        }
        // Never celebrates a workout that is not stored.
        .sensoryFeedback(.success, trigger: isRevealed) { _, new in new && summary.saveError == nil }
        .task {
            // The first layout has to be on screen before anything can animate from it.
            try? await Task.sleep(for: .milliseconds(120))
            isRevealed = true
        }
    }
}

/// One total, which rolls up from zero.
private struct SummaryFigure: View {
    let name: LocalizedStringKey
    let value: String
    let start: String
    let shows: Bool

    var body: some View {
        LabeledContent(name) {
            Text(shows ? value : start)
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(Motion.number.delay(0.1), value: shows)
                // VoiceOver reads the total, even while zero is showing.
                .accessibilityLabel(value)
        }
    }
}
