import ChalkCore
import SwiftUI

/// Everything about a finished workout, to put in a scroll view. `actions` go below the totals.
struct WorkoutDetailContent<Actions: View>: View {
    let detail: WorkoutDetail
    var records: [UUID: [RecordKind]] = [:]
    @ViewBuilder let actions: Actions

    @State private var isShowingMuscles = false

    private let distanceUnit = DistanceUnit.preferred()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            WorkoutDetailHeader(detail: detail, recordCount: records.count)
            actions
            ForEach(detail.groups) { group in
                WorkoutDetailGroup(group: group, records: records, distanceUnit: distanceUnit)
            }
            if detail.muscles.plannedSets > 0 {
                MuscleSummaryCard(summary: detail.muscles, showsProgress: false) { isShowingMuscles = true }
                    .padding(16)
                    .background(.fill.quaternary, in: .rect(cornerRadius: 24))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 24)
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $isShowingMuscles) { MuscleSheet(summary: detail.muscles, showsProgress: false) }
    }
}
