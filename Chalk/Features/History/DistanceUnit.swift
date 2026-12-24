import Foundation

/// How distances are shown and typed. They are stored in metres.
nonisolated enum DistanceUnit: Sendable {
    case kilometers, miles

    static func preferred(for locale: Locale = .current) -> DistanceUnit {
        locale.measurementSystem == .metric ? .kilometers : .miles
    }

    var symbol: String { self == .kilometers ? "km" : "mi" }
    private var meters: Double { self == .kilometers ? 1000 : 1609.344 }

    func value(fromMeters value: Double) -> Double { value / meters }
    func meters(from value: Double) -> Double { value * meters }

    func string(fromMeters value: Double) -> String {
        "\(self.value(fromMeters: value).formatted(.number.precision(.fractionLength(0...3)))) \(symbol)"
    }
}
