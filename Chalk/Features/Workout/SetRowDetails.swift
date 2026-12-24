import ChalkCore
import SwiftUI

/// The line under a set: target reps, effort and records. Empty when there is nothing to say.
struct SetRowDetails: View {
    let set: WorkoutSet
    let records: [RecordKind]

    var body: some View {
        if target != nil || set.rpe != nil || !records.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { parts }
                VStack(alignment: .leading) { parts }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.leading, SetRowMetrics.badge + SetRowMetrics.spacing)
        }
    }

    @ViewBuilder private var parts: some View {
        if let target { Text("Target: \(target) reps") }
        if let rpe = set.rpe { Text("RPE \(rpe.formatted())") }
        if !records.isEmpty {
            Text("\(Image(systemName: "trophy.fill")) \(WorkoutRecordBook.names(of: records))")
                .foregroundStyle(.orange)
                .accessibilityLabel("New record: \(WorkoutRecordBook.names(of: records))")
        }
    }

    private var target: String? {
        switch (set.targetRepsLower, set.targetRepsUpper) {
        case let (lower?, upper?) where lower != upper: "\(lower)–\(upper)"
        case let (lower?, _): "\(lower)"
        case let (nil, upper?): "\(upper)"
        case (nil, nil): nil
        }
    }
}
