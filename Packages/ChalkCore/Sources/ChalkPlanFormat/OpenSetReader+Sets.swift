import ChalkCore
import Foundation

extension OpenSetReader {
    /// One set's targets. Weights, effort and rest are left where they are.
    func set(_ fields: OpenSetFields, dimensions: inout Set<String>) throws -> PlanFile.PlanSet {
        dimensions.formUnion(try fields.list("dimensions").compactMap(\.text))
        for name in ["reps", "duration", "distance", "load"] where fields[name] != nil { dimensions.insert(name) }

        var result = PlanFile.PlanSet()
        if let reps = try fields.fields("reps") {
            switch try reps.text("type") {
            case "amrap", "max":
                result.kind = SetKind.failure.rawValue
            default:
                if let target = try target(reps) {
                    result.repsLower = try count(target.lower)
                    result.repsUpper = try count(target.upper)
                }
            }
        }
        let time = ["s": 1.0, "min": 60, "h": 3600]
        result.durationSeconds = try amount(fields.fields("duration"), units: time, standard: "s")
        let length = ["m": 1.0, "km": 1000, "mi": 1609.344, "ft": 0.3048, "yd": 0.9144]
        result.distanceMeters = try amount(fields.fields("distance"), units: length, standard: "m")

        // A kind this version doesn't know is a working set, however it is written.
        if let value = try? fields.fields("x_set_type")?.text("value"),
           let kind = OpenSetPlan.setKinds.first(where: { $0.name == value }) {
            result.kind = kind.kind.rawValue
        }
        return result
    }

    /// The bounds of a value, or nil for none. Zero is none, and so is "at least 1".
    private func target(_ value: OpenSetFields) throws -> (lower: Double?, upper: Double?)? {
        var lower: Double?
        var upper: Double?
        switch try value.text("type") {
        case "fixed":
            lower = try value.number("value")
            upper = lower
        case "range":
            let bounds = try [value.number("min"), value.number("max")].compactMap { $0 }.filter { $0 != 0 }
            lower = bounds.min()
            upper = bounds.max()
        case "min":
            let minimum = try value.number("value")
            lower = minimum == 1 ? nil : minimum
            upper = lower
        default:
            return nil
        }
        if lower == 0 { lower = nil }
        if upper == 0 { upper = nil }
        return lower == nil && upper == nil ? nil : (lower ?? upper, upper ?? lower)
    }

    private func count(_ number: Double?) throws -> Int? {
        guard let number else { return nil }
        // Checked before converting, which would trap on a huge number.
        guard abs(number) <= Double(PlanFile.Limit.reps) else { throw TransferError.planTooLarge }
        guard number == number.rounded() else { throw TransferError.damaged }
        return Int(number)
    }

    /// Chalk has one number for time and distance, so a range keeps its lower end. Unknown units are ignored.
    private func amount(_ value: OpenSetFields?, units: [String: Double], standard: String) throws -> Double? {
        guard let value, let factor = units[try value.text("unit") ?? standard],
              let number = try target(value)?.lower
        else { return nil }
        return number * factor
    }
}
