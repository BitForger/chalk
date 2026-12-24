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

extension RecordKind {
    var name: String {
        switch self {
        case .heaviestWeight: String(localized: "Heaviest weight")
        case .estimatedOneRepMax: String(localized: "Best estimated 1RM")
        case .setVolume: String(localized: "Best set volume")
        case .mostReps: String(localized: "Most reps")
        case .longestDuration: String(localized: "Longest time")
        case .longestDistance: String(localized: "Longest distance")
        }
    }
}

extension WeightUnit {
    /// A workout total such as `4,520 kg`. Decimals only add noise to sums this large.
    func volume(fromKilograms kilograms: Double) -> String {
        "\(value(fromKilograms: kilograms).formatted(.number.precision(.fractionLength(0)))) \(symbol)"
    }
}
