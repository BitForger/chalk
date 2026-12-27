import ChalkCore
import Charts
import SwiftUI

/// The exercises the user follows, each with its latest number. Until some are pinned, the ones done most.
struct LiftsSection: View {
    let overview: TrainingOverview
    let columns: Int

    @Environment(AppSettings.self) private var settings
    @State private var isEditing = false

    var body: some View {
        let pinned = settings.pinnedExerciseIDs
        let shown = pinned.isEmpty ? overview.mostTrained(3, excluding: []).map(\.exerciseID) : pinned
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Lifts").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(pinned.isEmpty ? "Choose" : "Edit") { isEditing = true }
                    .fontWeight(.semibold)
                    .frame(minHeight: 44)
                    .accessibilityLabel(pinned.isEmpty ? "Pin Exercises" : "Edit Pinned Exercises")
            }
            if pinned.isEmpty {
                Text("The ones you do most. Choose which to follow.").font(.subheadline).foregroundStyle(.secondary)
            }
            EqualColumns(count: columns, spacing: columns > 1 ? 24 : 0) {
                ForEach(shown, id: \.self) { id in
                    LiftRow(exerciseID: id, history: overview.exercises[id], overview: overview)
                }
            }
        }
        .sheet(isPresented: $isEditing) { PinnedExercisesEditor(overview: overview) }
    }
}

/// The main number of an exercise and its last months as a line. Opens its full progress.
private struct LiftRow: View {
    let exerciseID: String
    let history: ExerciseHistory?
    let overview: TrainingOverview

    @Environment(ExerciseLibrary.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let definition = library.definition(for: exerciseID)
        let name = definition.name(orLogged: history?.loggedName)
        let metric = history?.metrics(for: definition?.tracking).first
        let latest = metric.flatMap { metric in history?.sessions.last { $0.values[metric] != nil } }
        let value = metric.flatMap { latest?.values[$0] }
        let amount = metric.flatMap { metric in
            value.map { Quantity(kind: metric.quantity, weightUnit: settings.weightUnit).string($0) }
        }
        NavigationLink(value: ProgressRoute.exercise(exerciseID)) {
            HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize { ExerciseTile(exerciseID: exerciseID) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.headline).multilineTextAlignment(.leading).lineLimit(2)
                    if let metric, let latest {
                        Text("\(metric.name), \(latest.date.recentDay)").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text("Not done yet").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if typeSize.isAccessibilitySize, let amount { Text(amount).bold() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize {
                    if let history, let metric { Sparkline(values: points(history, metric)) }
                    if let amount { Text(amount).font(.headline).monospacedDigit() }
                }
            }
            .padding(.vertical, 9)
            .overlay(alignment: .bottom) { Divider().padding(.leading, typeSize.isAccessibilitySize ? 0 : 64) }
            .contentShape(.rect)
            // One element: the full chart behind this row has the spoken values and the audio graph.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(spoken(metric, latest, amount))
        }
        .buttonStyle(.plain)
    }

    private func points(_ history: ExerciseHistory, _ metric: ExerciseMetric) -> [Double] {
        let range = history.suggestedRange(for: metric, now: overview.now, calendar: overview.calendar)
        return history.points(for: metric, range: range, now: overview.now, calendar: overview.calendar).map(\.value)
    }

    private func spoken(_ metric: ExerciseMetric?, _ latest: ExerciseSession?, _ amount: String?) -> String {
        guard let metric, let latest, let amount else { return String(localized: "Not done yet") }
        return "\(metric.name), \(amount), \(latest.date.formatted(.dateTime.day().month().year()))"
    }
}

/// Only the shape of a line, for a row. The numbers are next to it.
private struct Sparkline: View {
    let values: [Double]

    var body: some View {
        // One point has no direction.
        if values.count > 1, let low = values.min(), let high = values.max() {
            Chart(Array(values.enumerated()), id: \.offset) { index, value in
                LineMark(x: .value("Session", index), y: .value("Value", value))
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                if index == values.count - 1 {
                    PointMark(x: .value("Session", index), y: .value("Value", value)).symbolSize(40)
                }
            }
            .foregroundStyle(.tint)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartXScale(domain: 0...values.count)
            .chartYScale(domain: low...max(high, low + 1), range: .plotDimension(padding: 5))
            .frame(width: 64, height: 34)
            .accessibilityHidden(true)
        }
    }
}

extension ExerciseDefinition? {
    /// The exercise's name, or the logged one when it has been deleted.
    func name(orLogged logged: String?) -> String {
        self?.name ?? logged ?? String(localized: "Deleted Exercise")
    }
}
