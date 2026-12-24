import ChalkCore
import SwiftUI

/// A chart with its value read-out, metric menu and range control.
struct ProgressChartSection: View {
    let history: ExerciseHistory
    let metrics: [ExerciseMetric]
    @Binding var metric: ExerciseMetric

    @Environment(AppSettings.self) private var settings
    @Environment(\.calendar) private var calendar
    @State private var chosenRange: ProgressRange?
    @State private var selectedDate: Date?
    @ScaledMetric private var chartHeight = 220

    var body: some View {
        let now = Date.now
        let range = chosenRange ?? history.suggestedRange(for: metric, now: now, calendar: calendar)
        let quantity = Quantity(kind: metric.quantity, weightUnit: settings.weightUnit)
        let points = history.points(for: metric, range: range, now: now, calendar: calendar)
        let shown = points.nearest(to: selectedDate) ?? points.last

        VStack(alignment: .leading, spacing: 12) {
            if metrics.count > 1 {
                Picker("Metric", selection: $metric) {
                    ForEach(metrics) { Text($0.name).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .padding(.leading, -12) // lines the menu's text up with the rest
            } else {
                Text(metric.name).font(.headline).accessibilityAddTraits(.isHeader)
            }

            if let shown {
                VStack(alignment: .leading, spacing: 2) {
                    Text(quantity.string(shown.value))
                        .font(.title.bold())
                        .contentTransition(.numericText())
                    Text(shown.date, format: .dateTime.day().month().year())
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)

                ProgressChart(
                    name: metric.name, points: points.plotted(as: quantity), quantity: quantity,
                    rangeStart: range.start(now: now, calendar: calendar), now: now, selectedDate: $selectedDate)
                    .frame(height: min(chartHeight, 340))
                    .sensoryFeedback(.selection, trigger: points.nearest(to: selectedDate)?.id)

                if history.sessions.count == 1 {
                    Text("One session so far. The line starts with your next one.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                ContentUnavailableView(
                    "Nothing in This Range", systemImage: "calendar",
                    description: Text("Choose a longer range to see earlier sessions."))
                    .frame(minHeight: min(chartHeight, 340))
            }

            Picker("Range", selection: Binding(get: { range }, set: { chosenRange = $0 })) {
                ForEach(ProgressRange.allCases) {
                    Text($0.name).accessibilityLabel($0.spokenName).tag($0)
                }
            }
            .pickerStyle(.segmented)
        }
        .onChange(of: metric) { selectedDate = nil }
        .onChange(of: chosenRange) { selectedDate = nil }
    }
}
