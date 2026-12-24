import ChalkCore
import Charts
import SwiftUI

/// A line of one metric over time. Drag across it to choose a point, which stays chosen.
struct ProgressChart: View {
    let name: String
    /// Oldest first, already converted with `quantity.plotted`.
    private let points: [ProgressPoint]
    private let quantity: Quantity
    /// The first day of the range, or `nil` to start at the first point.
    private let rangeStart: Date?
    private let now: Date
    @Binding private var selectedDate: Date?

    /// Past this many, dots would merge into a thick line.
    private static let dotLimit = 40

    /// `points` are oldest first, in stored units.
    init(
        name: String, points: [ProgressPoint], quantity: Quantity, rangeStart: Date?, now: Date,
        selectedDate: Binding<Date?>
    ) {
        var quantity = quantity
        quantity.longestDistance = points.map(\.value).max() ?? 0
        self.name = name
        self.points = points.map { ProgressPoint(id: $0.id, date: $0.date, value: quantity.plotted($0.value)) }
        self.quantity = quantity
        self.rangeStart = rangeStart
        self.now = now
        _selectedDate = selectedDate
    }

    private var selected: ProgressPoint? { points.nearest(to: selectedDate) }

    private var dateDomain: ClosedRange<Date> {
        guard let first = points.first?.date, let last = points.last?.date else { return now...now }
        if let rangeStart { return min(rangeStart, first)...max(now, last) }
        // Sessions close together, or just one, still get two weeks of room.
        let margin = max(0, 14 * 86_400 - last.timeIntervalSince(first)) / 2
        return first.addingTimeInterval(-margin)...last.addingTimeInterval(margin)
    }

    var body: some View {
        let ticks = quantity.ticks(for: points.map(\.value))
        Chart {
            // One mark for the whole line stays quick with thousands of points.
            LinePlot(points, x: .value("Date", \.date), y: .value(name, \.value))
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .foregroundStyle(.tint)
            if points.count <= Self.dotLimit {
                PointPlot(points, x: .value("Date", \.date), y: .value(name, \.value))
                    .symbolSize(36)
                    .foregroundStyle(.tint)
            }
            if let selected {
                RuleMark(x: .value("Date", selected.date))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
                PointMark(x: .value("Date", selected.date), y: .value(name, selected.value))
                    .symbolSize(110)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: dateDomain, range: .plotDimension(padding: 8))
        .chartYScale(domain: (ticks.first ?? 0)...(ticks.last ?? 1))
        .chartYAxis {
            AxisMarks(values: ticks) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(quantity.axisLabel(number, ticks: ticks))
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: dateTicks) {
                AxisValueLabel(format: dateFormat)
            }
        }
        .chartXSelection(value: Binding(
            get: { selectedDate },
            // The system clears the selection when the finger lifts, before most people have read it.
            set: { if let date = $0 { selectedDate = date } }
        ))
        .accessibilityLabel(name)
        // Larger axis labels would collide. The value above the chart grows with the text size.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var dayCount: Double { dateDomain.upperBound.timeIntervalSince(dateDomain.lowerBound) / 86_400 }

    private var dateTicks: AxisMarkValues {
        if dayCount >= 1100 { return .stride(by: .year, count: dayCount < 2200 ? 1 : Int(dayCount / 365 / 5) + 1) }
        return .automatic(desiredCount: dayCount < 700 ? 4 : 3)
    }

    private var dateFormat: Date.FormatStyle {
        switch dayCount {
        case ..<120: .dateTime.month(.abbreviated).day()
        case ..<700: .dateTime.month(.abbreviated)
        case ..<1100: .dateTime.month(.abbreviated).year()
        default: .dateTime.year()
        }
    }
}

extension [ProgressPoint] {
    func nearest(to date: Date?) -> ProgressPoint? {
        guard let date else { return nil }
        return self.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }
}
