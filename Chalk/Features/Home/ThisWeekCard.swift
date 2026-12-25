import ChalkCore
import SwiftUI

/// This week's totals next to last week's, and the weekly streak.
struct ThisWeekCard: View {
    let overview: TrainingOverview

    @Environment(AppSettings.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HomeCard(title: "This Week") {
            if let now = overview.thisWeek, let last = overview.lastWeek {
                let volume = Quantity(kind: .volume, weightUnit: settings.weightUnit)
                EqualColumns(count: typeSize.isAccessibilitySize ? 1 : 2, spacing: 16) {
                    WeekFigure(name: "Workouts", value: now.workouts.formatted(), last: last.workouts.formatted())
                    WeekFigure(name: "Time", value: now.trainingSeconds.workoutLength, last: last.trainingSeconds.workoutLength)
                    WeekFigure(name: "Sets", value: now.sets.formatted(), last: last.sets.formatted())
                    WeekFigure(
                        name: "Volume", value: volume.string(now.volumeKilograms),
                        last: volume.string(last.volumeKilograms))
                }
            }
            Divider()
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(streakTitle).font(.subheadline.weight(.semibold))
                    Text("Longest: \(overview.streak.longest.inflected(.week))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "flame.fill")
                    .foregroundStyle(overview.streak.current > 0 ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var streakTitle: String {
        overview.streak.current > 0
            ? String(localized: "\(overview.streak.current.inflected(.week)) in a row")
            : String(localized: "Train this week to start a streak")
    }
}

private struct WeekFigure: View {
    let name: LocalizedStringKey
    let value: String
    let last: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.title2.bold())
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : Motion.number, value: value)
            Text("Last week: \(last)").font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
