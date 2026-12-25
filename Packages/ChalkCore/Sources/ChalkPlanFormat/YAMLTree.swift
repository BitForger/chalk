import Foundation

/// The little of YAML that a plan needs, for reading and writing. Mappings keep their order.
indirect enum YAMLTree {
    /// Text, written quoted where it could be read as anything else.
    case string(String)
    /// Written as it is: numbers.
    case literal(String)
    case sequence([YAMLTree])
    case mapping([(String, YAMLTree)])

    static func number(_ value: Int) -> YAMLTree { .literal(String(value)) }

    /// Plan numbers are never negative and at most 10 million.
    static func number(_ value: Double) -> YAMLTree {
        if value == value.rounded(), abs(value) < 1e15 { return .literal(String(Int(value))) }
        let text = String(value)
        // Some readers take "1e-07" for text.
        guard text.contains("e") else { return .literal(text) }
        return .literal(String(format: "%.12f", locale: Locale(identifier: "en_US_POSIX"), value))
    }
}
