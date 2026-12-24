import Foundation

/// How distances are shown and typed. They are stored in metres.
public enum DistanceUnit: Sendable, CaseIterable, Identifiable {
    case kilometers, miles, meters
    public var id: Self { self }

    /// Miles where road signs use them, kilometres elsewhere.
    public static func preferred(for locale: Locale = .current) -> DistanceUnit {
        locale.measurementSystem == .metric ? .kilometers : .miles
    }

    public var symbol: String {
        switch self {
        case .kilometers: "km"
        case .miles: "mi"
        case .meters: "m"
        }
    }

    public func value(fromMeters value: Double) -> Double { value / meters }
    public func meters(from value: Double) -> Double { value * meters }

    public func string(fromMeters value: Double) -> String {
        "\(self.value(fromMeters: value).formatted(.number.precision(.fractionLength(0...3)))) \(symbol)"
    }

    var meters: Double {
        switch self {
        case .kilometers: 1000
        case .miles: 1609.344
        case .meters: 1
        }
    }

    init?(label: String) {
        switch label.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". ")) {
        case "km", "kilometers": self = .kilometers
        case "mi", "miles": self = .miles
        case "m", "meters": self = .meters
        default: return nil
        }
    }
}
