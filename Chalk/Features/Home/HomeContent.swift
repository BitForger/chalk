import ChalkCore
import SwiftUI

struct HomeContent: View {
    let overview: TrainingOverview

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    private var columns: EqualColumns {
        EqualColumns(count: sizeClass == .regular && !typeSize.isAccessibilitySize ? 2 : 1, spacing: 16)
    }

    var body: some View {
        VStack(spacing: 16) {
            ThisWeekCard(overview: overview)
            ActivityCalendarCard(overview: overview)
            columns {
                WeeklyWorkoutsCard(weeks: overview.weeks, calendar: overview.calendar)
                MuscleBalanceCard(muscles: overview.muscles)
            }
            PinnedExercisesSection(overview: overview, columns: columns)
        }
        .padding()
    }
}
