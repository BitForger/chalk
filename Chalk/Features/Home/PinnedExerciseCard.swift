import ChalkCore
import SwiftUI

/// The main metric of a pinned exercise. Opens its full progress.
struct PinnedExerciseCard: View {
    let exerciseID: String
    let history: ExerciseHistory?
    let overview: TrainingOverview

    @Environment(ExerciseLibrary.self) private var library
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let definition = library.definition(for: exerciseID)
        let name = definition.name(orLogged: history?.loggedName)
        let metric = history?.metrics(for: definition?.tracking).first
        let latest = metric.flatMap { metric in history?.sessions.last { $0.values[metric] != nil } }
        NavigationLink(value: HomeRoute.exercise(exerciseID)) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(name).font(.headline).multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                if let history, let metric, let latest, let value = latest.values[metric] {
                    let quantity = Quantity(kind: metric.quantity, weightUnit: settings.weightUnit)
                    let range = history.suggestedRange(for: metric, now: overview.now, calendar: overview.calendar)
                    let points = history.points(
                        for: metric, range: range, now: overview.now, calendar: overview.calendar)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(quantity.string(value)).font(.title2.bold())
                        Text("\(metric.name), \(latest.date.formatted(.dateTime.day().month().year()))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true) // wraps large text instead of cutting it off
                    }
                    ProgressChart(
                        name: metric.name, points: points, quantity: quantity,
                        rangeStart: range.start(now: overview.now, calendar: overview.calendar), now: overview.now,
                        selectedDate: .constant(nil))
                        .frame(height: 140)
                        .allowsHitTesting(false)
                } else {
                    Text("Not done yet").foregroundStyle(.secondary)
                }
            }
            .homeCardBackground()
            .contentShape(.rect(cornerRadius: 16))
            // One element: the full chart behind this card has the spoken values and the audio graph.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(spokenValue(metric: metric, latest: latest))
        }
        .buttonStyle(.plain)
    }

    private func spokenValue(metric: ExerciseMetric?, latest: ExerciseSession?) -> String {
        guard let metric, let latest, let value = latest.values[metric] else {
            return String(localized: "Not done yet")
        }
        let amount = Quantity(kind: metric.quantity, weightUnit: settings.weightUnit).string(value)
        return "\(metric.name), \(amount), \(latest.date.formatted(.dateTime.day().month().year()))"
    }
}

extension ExerciseDefinition? {
    /// The exercise's name, or the logged one when it has been deleted.
    func name(orLogged logged: String?) -> String {
        self?.name ?? logged ?? String(localized: "Deleted Exercise")
    }
}
