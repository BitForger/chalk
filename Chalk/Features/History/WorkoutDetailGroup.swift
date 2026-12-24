import ChalkCore
import SwiftUI

/// One exercise with its sets, or a superset sharing one card.
struct WorkoutDetailGroup: View {
    let group: WorkoutDetail.Group
    let records: [UUID: [RecordKind]]
    let distanceUnit: DistanceUnit

    var body: some View {
        Section {
            ForEach(group.exercises) { exercise in
                VStack(alignment: .leading, spacing: 4) {
                    Text(exercise.name)
                        .font(.headline)
                    if !exercise.notes.isEmpty {
                        Text(exercise.notes)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                ForEach(exercise.sets) { line in
                    WorkoutDetailSetRow(
                        line: line, style: exercise.style, records: records[line.id] ?? [],
                        distanceUnit: distanceUnit)
                }
            }
        } header: {
            if group.isSuperset { Label("Superset", systemImage: "link") }
        }
    }
}

private struct WorkoutDetailSetRow: View {
    @Environment(AppSettings.self) private var settings
    let line: WorkoutDetail.Line
    let style: TrackingStyle
    let records: [RecordKind]
    let distanceUnit: DistanceUnit

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(line.number.map { String(localized: "Set \($0)") } ?? SetKind.warmUp.name)
                .foregroundStyle(.secondary)
            Spacer()
            VStack(alignment: .trailing) {
                HStack(alignment: .firstTextBaseline) {
                    if !records.isEmpty {
                        Image(systemName: "trophy.fill")
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Personal record")
                    }
                    Text(line.values.text(
                        style: style, weightUnit: settings.weightUnit, distanceUnit: distanceUnit))
                        .monospacedDigit()
                }
                if let captions = line.captions(records: records) {
                    Text(captions)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if !line.isCompleted {
                    Text("Not completed")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
