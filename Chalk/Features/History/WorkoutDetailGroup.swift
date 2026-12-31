import ChalkCore
import SwiftUI

/// One exercise with its sets, or a superset sharing one card.
struct WorkoutDetailGroup: View {
    let group: WorkoutDetail.Group
    let records: [UUID: [RecordKind]]
    let distanceUnit: DistanceUnit

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if group.isSuperset {
                Label("Superset", systemImage: "link").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            ForEach(group.exercises) { exercise in
                HStack(spacing: 12) {
                    if !typeSize.isAccessibilitySize { ExercisePictureTile(picture: exercise.picture) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(exercise.name).font(.headline)
                        let broken = Set(exercise.sets.flatMap { records[$0.id] ?? [] })
                        if !broken.isEmpty {
                            Text("New record: \(WorkoutRecordBook.names(of: RecordKind.allCases.filter(broken.contains)))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if !exercise.notes.isEmpty {
                            Text(exercise.notes).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                EqualColumns(count: columns(for: exercise.style), spacing: 8) {
                    ForEach(exercise.sets) { line in
                        SetTile(
                            line: line, style: exercise.style, records: records[line.id] ?? [],
                            distanceUnit: distanceUnit)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: .rect(cornerRadius: 24))
    }

    private func columns(for style: TrackingStyle) -> Int {
        if typeSize.isAccessibilitySize { return 1 }
        return style == .distanceAndDuration || typeSize >= .xLarge ? 2 : 3
    }
}

private struct ExercisePictureTile: View {
    let picture: WorkoutDetail.Picture

    var body: some View {
        switch picture {
        case .exercise(let id):
            ExerciseTile(exerciseID: id)
        case .muscle(let muscle?):
            // As `ExerciseTile` draws an exercise without a figure.
            MuscleCloseUp(muscle: muscle)
                .frame(width: 52, height: 52)
                .background(CoverStyle.plain.background)
                .clipShape(.rect(cornerRadius: 52 * 0.24))
        case .muscle(nil):
            CoverView(cover: WorkoutCover())
        }
    }
}

/// The numbers of one set, and whatever was special about it.
private struct SetTile: View {
    let line: WorkoutDetail.Line
    let style: TrackingStyle
    let records: [RecordKind]
    let distanceUnit: DistanceUnit

    @Environment(AppSettings.self) private var settings

    var body: some View {
        let values = line.values.text(style: style, weightUnit: settings.weightUnit, distanceUnit: distanceUnit)
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                if !records.isEmpty {
                    Image(systemName: "trophy.fill").font(.caption).foregroundStyle(.orange)
                }
                Text(values)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Group {
                if line.number == nil { Text(SetKind.warmUp.name) }
                if let captions = line.captions(records: []) { Text(captions) }
                if !line.isCompleted { Text("Not completed") }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(Color(.tertiarySystemBackground), in: .rect(cornerRadius: 12))
        .opacity(line.isCompleted ? 1 : 0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.number.map { String(localized: "Set \($0)") } ?? SetKind.warmUp.name)
        .accessibilityValue(spoken(values))
    }

    private func spoken(_ values: String) -> String {
        var parts = [values]
        if !records.isEmpty { parts.append(String(localized: "Personal record")) }
        if let captions = line.captions(records: records) { parts.append(captions) }
        if !line.isCompleted { parts.append(String(localized: "Not completed")) }
        return parts.joined(separator: ", ")
    }
}
