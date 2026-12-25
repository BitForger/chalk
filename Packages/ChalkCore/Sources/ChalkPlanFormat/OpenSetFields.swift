import ChalkCore
import Foundation
import Yams

/// The fields of one mapping, looked up by name. A field of the wrong shape is a damaged file, while a
/// missing one, or one with nothing in it, is simply absent.
struct OpenSetFields {
    private let values: [String: Node]

    init(_ node: Node) throws {
        guard case .mapping(let mapping) = node else { throw TransferError.damaged }
        values = Dictionary(
            mapping.compactMap { pair in pair.key.text.map { ($0, pair.value) } }, uniquingKeysWith: { first, _ in first })
    }

    subscript(key: String) -> Node? {
        values[key].flatMap { $0.isNothing ? nil : $0 }
    }

    func text(_ key: String) throws -> String? {
        guard let node = self[key] else { return nil }
        guard let text = node.text else { throw TransferError.damaged }
        return text
    }

    func list(_ key: String) throws -> [Node] {
        guard let node = self[key] else { return [] }
        guard case .sequence(let sequence) = node else { throw TransferError.damaged }
        return Array(sequence)
    }

    func fields(_ key: String) throws -> OpenSetFields? {
        try self[key].map(OpenSetFields.init)
    }

    func number(_ key: String) throws -> Double? {
        guard let text = try text(key) else { return nil }
        guard let number = Double(text), number.isFinite else { throw TransferError.damaged }
        return number
    }

    /// Text that may be given in several languages.
    func localized(_ key: String, languages: [String]) throws -> String? {
        guard case .mapping(let mapping) = self[key] else { return try text(key) }
        let all = mapping.compactMap { pair in
            pair.key.text.flatMap { locale in pair.value.text.map { (locale.lowercased(), $0) } }
        }
        let wanted = languages.map { $0.lowercased() } + ["en"]
        for language in wanted {
            // "zh-hans-cn", then "zh-hans", then "zh".
            var parts = language.split { $0 == "-" || $0 == "_" }
            while !parts.isEmpty {
                let locale = parts.joined(separator: "-")
                if let found = all.first(where: { $0.0 == locale }) { return found.1 }
                parts.removeLast()
            }
        }
        return all.first?.1
    }
}
