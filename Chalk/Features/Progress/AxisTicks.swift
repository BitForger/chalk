import Foundation

/// Evenly spaced round numbers for a chart axis.
enum AxisTicks {
    /// Ticks that enclose `values`, at most five or six of them. The first and last make a good axis range.
    static func enclosing(_ values: [Double], steps: [Double], includingZero: Bool = false) -> [Double] {
        guard var low = values.min(), var high = values.max(), let largest = steps.last else { return [] }
        if includingZero { low = min(low, 0) }
        if low == high { // keeps a flat line off the edge of the chart
            let margin = steps.first { $0 >= high * 0.02 } ?? largest
            low = max(0, low - margin)
            high += margin
        }
        let step = steps.first { (high - low) / $0 <= 4 } ?? largest
        low = (low / step).rounded(.down)
        high = (high / step).rounded(.up)
        return stride(from: low, through: high, by: 1).map { $0 * step }
    }

    /// 1, 2, 5, 10, 20, 50 and so on, starting at `smallest`.
    static func decimalSteps(from smallest: Double) -> [Double] {
        (-2...9).flatMap { power in [1, 2, 5].map { $0 * pow(10, Double(power)) } }
            .filter { $0 >= smallest * 0.999 }
    }

    /// Steps that read well on a clock, from 5 seconds to a day.
    static let timeSteps: [Double] = [5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 14_400, 43_200, 86_400]
}
