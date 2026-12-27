import ChalkCore
import SwiftUI

/// A month with the days trained in the colors of their workouts. A tap on a day shows what was done.
struct HistoryMonthView: View {
    let days: [Date: [WorkoutSummary]]
    let streak: WeeklyStreak?
    @Binding var selection: WorkoutSummary.ID?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var monthsAgo = 0
    /// Which way the months last moved.
    @State private var isGoingBack = true
    @State private var chosenDay: Date?

    private let calendar = Calendar.current

    var body: some View {
        if let month = MonthGrid.months(1, endingMonthsAgo: monthsAgo, before: .now, calendar: calendar).first {
            // Without a choice, the last day trained in the month.
            let trained = month.days.filter { days[$0] != nil }
            let shownDay = chosenDay.flatMap { trained.contains($0) ? $0 : nil } ?? trained.last
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(month, count: trained.reduce(0) { $0 + (days[$1]?.count ?? 0) })
                    ZStack {
                        MonthDays(month: month, days: days, calendar: calendar, shownDay: shownDay) { chosenDay = $0 }
                            .id(month.id)
                            .transition(reduceMotion ? .opacity : .push(from: isGoingBack ? .leading : .trailing))
                    }
                    .clipped()
                    .gesture(DragGesture(minimumDistance: 30).onEnded(swipe))
                    if let shownDay, let workouts = days[shownDay] {
                        ForEach(workouts) { workout in
                            Button { selection = workout.id } label: { MonthWorkoutCard(workout: workout) }
                                .buttonStyle(.plain)
                                .accessibilityHint("Shows the workout")
                        }
                    } else {
                        Text("No workouts this month.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 80)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .sensoryFeedback(.selection, trigger: shownDay)
        }
    }

    private func header(_ month: MonthGrid, count: Int) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(month.start, format: .dateTime.month(.wide).year())
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(facts(count)).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Earlier Month", systemImage: "chevron.backward") { show(monthsAgo + 1) }
                .disabled(!canGoBack(from: month))
                .frame(minWidth: 44, minHeight: 44)
            Button("Later Month", systemImage: "chevron.forward") { show(monthsAgo - 1) }
                .disabled(monthsAgo == 0)
                .frame(minWidth: 44, minHeight: 44)
        }
        .labelStyle(.iconOnly)
        .fontWeight(.semibold)
    }

    private func facts(_ count: Int) -> String {
        let workouts = count.inflected(.workout)
        guard monthsAgo == 0, let streak, streak.current > 0 else { return workouts }
        return String(localized: "\(workouts), \(streak.current.inflected(.week)) in a row")
    }

    private func canGoBack(from month: MonthGrid) -> Bool { days.keys.contains { $0 < month.start } }

    private func swipe(_ drag: DragGesture.Value) {
        guard abs(drag.translation.width) > abs(drag.translation.height) * 1.5 else { return }
        let isEarlier = drag.translation.width > 0
        let month = MonthGrid.months(1, endingMonthsAgo: monthsAgo, before: .now, calendar: calendar).first
        if isEarlier, let month, canGoBack(from: month) { show(monthsAgo + 1) }
        if !isEarlier, monthsAgo > 0 { show(monthsAgo - 1) }
    }

    private func show(_ new: Int) {
        isGoingBack = new > monthsAgo
        withAnimation(reduceMotion ? Motion.fade : Motion.row) { monthsAgo = new }
    }
}

private struct MonthDays: View {
    let month: MonthGrid
    let days: [Date: [WorkoutSummary]]
    let calendar: Calendar
    let shownDay: Date?
    let onChoose: (Date) -> Void

    var body: some View {
        EqualColumns(count: 7, spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                Text(calendar.veryShortStandaloneWeekdaySymbols[(index + calendar.firstWeekday - 1) % 7])
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
            ForEach(0..<month.leadingBlanks, id: \.self) { index in
                Color.clear.frame(height: 46).id("blank\(index)").accessibilityHidden(true)
            }
            ForEach(month.days, id: \.self) { day in
                MonthDay(
                    number: calendar.component(.day, from: day), day: day, isToday: calendar.isDateInToday(day),
                    isShown: day == shownDay, workouts: days[day] ?? []) { onChoose(day) }
            }
        }
        // Seven columns leave no room for the largest text, like the system's own calendars.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

private struct MonthDay: View {
    let number: Int
    let day: Date
    let isToday: Bool
    let isShown: Bool
    let workouts: [WorkoutSummary]
    let onChoose: () -> Void

    @Environment(\.workoutCovers) private var covers

    var body: some View {
        if let workout = workouts.last {
            let style = covers.cover(routineID: workout.routineID, exerciseIDs: []).style
            Button(action: onChoose) {
                VStack(spacing: 0) {
                    Text(number, format: .number).font(.callout.bold()).monospacedDigit()
                    Text(workouts.count > 1 ? "×\(workouts.count)" : workout.title.shortest)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(style.ink)
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(style.background, in: .rect(cornerRadius: 13))
                .overlay {
                    if isShown { RoundedRectangle(cornerRadius: 16).stroke(.tint, lineWidth: 2.5).padding(-2.5) }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(
                "\(day.formatted(.dateTime.weekday(.wide).day().month(.wide))), \(workouts.map(\.title).formatted(.list(type: .and)))"))
            .accessibilityAddTraits(isShown ? .isSelected : [])
        } else {
            Text(number, format: .number)
                .font(.callout)
                .monospacedDigit()
                .fontWeight(isToday ? .bold : nil)
                .foregroundStyle(isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(maxWidth: .infinity, minHeight: 46)
                .accessibilityHidden(true)
        }
    }
}

private struct MonthWorkoutCard: View {
    let workout: WorkoutSummary

    @Environment(\.workoutCovers) private var covers

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                CoverView(
                    cover: covers.cover(routineID: workout.routineID, exerciseIDs: workout.exercises.map(\.id)), size: 44)
                WorkoutSummaryHeading(workout: workout)
            }
            WorkoutSummaryLines(workout: workout)
        }
        .padding(16)
        .background(.fill.quaternary, in: .rect(cornerRadius: 24))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private extension String {
    /// A few letters that tell one workout from another in a day of the month: `B` for "Workout B", `Push`,
    /// `FB` for "Full Body Strength".
    var shortest: String {
        let words = split(whereSeparator: \.isWhitespace)
        if words.count > 1 {
            if let last = words.last, last.count <= 2 { return String(last) }
            return words.prefix(3).compactMap(\.first).map(String.init).joined().localizedUppercase
        }
        return count <= 5 ? self : String(prefix(4))
    }
}
