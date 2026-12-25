import ChalkCore
import SwiftUI

/// Recent months with training days filled in. Wide screens show up to three months at once.
struct ActivityCalendarCard: View {
    let overview: TrainingOverview

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var monthsAgo = 0
    @State private var visibleCount = 1
    /// Which way the months last moved.
    @State private var isGoingBack = true

    var body: some View {
        let months = MonthGrid.months(
            visibleCount, endingMonthsAgo: monthsAgo, before: overview.now, calendar: overview.calendar)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Activity").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Earlier Month", systemImage: "chevron.backward", action: showEarlier)
                    .disabled(!canShowEarlier(than: months.first))
                    .frame(minWidth: 44, minHeight: 44)
                Button("Later Month", systemImage: "chevron.forward", action: showLater)
                    .disabled(monthsAgo == 0)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .labelStyle(.iconOnly)
            HStack(alignment: .top, spacing: 32) {
                ForEach(months) { month in
                    ActivityMonthView(month: month, overview: overview)
                        .transition(reduceMotion ? .opacity : .push(from: isGoingBack ? .leading : .trailing))
                }
            }
            // Keeps the moving months inside the card.
            .clipped()
        }
        .onGeometryChange(for: Int.self) { proxy in
            max(1, min(3, Int(proxy.size.width / 280)))
        } action: { visibleCount = $0 }
        .homeCardBackground()
    }

    private func canShowEarlier(than month: MonthGrid?) -> Bool {
        guard let month, let first = overview.firstWorkoutDate else { return false }
        return first < month.start
    }

    private func showEarlier() { show(monthsAgo + 1) }
    private func showLater() { show(monthsAgo - 1) }

    private func show(_ new: Int) {
        isGoingBack = new > monthsAgo
        withAnimation(reduceMotion ? Motion.fade : Motion.row) { monthsAgo = new }
    }
}
