import ChalkCore
import Foundation

extension SetKind {
    var name: String {
        switch self {
        case .working: String(localized: "Working")
        case .warmUp: String(localized: "Warm-up")
        case .drop: String(localized: "Drop Set")
        case .failure: String(localized: "To Failure")
        }
    }
}

extension WeightUnit {
    /// A workout total such as `4,520 kg`. Decimals only add noise to sums this large.
    func volume(fromKilograms kilograms: Double) -> String {
        "\(value(fromKilograms: kilograms).formatted(.number.precision(.fractionLength(0)))) \(symbol)"
    }
}
