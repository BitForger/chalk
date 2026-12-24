import Foundation

public enum WeightUnit: String, Codable, Sendable, CaseIterable, Identifiable {
    case kilograms, pounds
    public var id: Self { self }

    public static let kilogramsPerPound = 0.45359237

    public static func preferred(for locale: Locale = .current) -> WeightUnit {
        // The UK measurement system is mixed, but its gyms use kilograms.
        locale.measurementSystem == .us ? .pounds : .kilograms
    }

    public var symbol: String { self == .kilograms ? "kg" : "lb" }

    /// Smallest common jump on a barbell, both sides together.
    public var barbellStep: Double { self == .kilograms ? 2.5 : 5 }

    public func value(fromKilograms kilograms: Double) -> Double {
        self == .kilograms ? kilograms : kilograms / Self.kilogramsPerPound
    }

    public func kilograms(from value: Double) -> Double {
        self == .kilograms ? value : value * Self.kilogramsPerPound
    }

    /// The number alone, with at most two decimals: `102.5`.
    public func number(fromKilograms kilograms: Double) -> String {
        value(fromKilograms: kilograms).formatted(.number.precision(.fractionLength(0...2)))
    }

    /// Number and unit: `102.5 kg`.
    public func string(fromKilograms kilograms: Double) -> String {
        "\(number(fromKilograms: kilograms)) \(symbol)"
    }
}
