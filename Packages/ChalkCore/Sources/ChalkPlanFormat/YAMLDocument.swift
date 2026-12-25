import ChalkCore
import Foundation
import Yams

/// Turns untrusted text into nodes.
enum YAMLDocument {
    static func read(_ text: String) throws -> Node {
        var text = text.hasPrefix("\u{FEFF}") ? String(text.unicodeScalars.dropFirst()) : text
        if text.first(where: { !$0.isWhitespace }) == "{" { text = joiningSurrogates(text) }
        try YAMLScan.check(text)
        let root: Node?
        do {
            root = try Yams.Parser(yaml: text, encoding: .utf8).singleRoot()
        } catch let error as YamlError {
            throw line(of: error).map(TransferError.unreadablePlanLine) ?? TransferError.damaged
        }
        guard let root else { throw TransferError.empty }
        try check(root)
        return root
    }

    /// JSON writes an emoji as two `\u` escapes, which libyaml refuses one at a time.
    private static func joiningSurrogates(_ json: String) -> String {
        // An escaped backslash is matched too, so that what follows it is not taken for an escape.
        let escape = /\\\\|\\u([dD][89abAB][0-9a-fA-F]{2})\\u([dD][c-fC-F][0-9a-fA-F]{2})/
        return json.replacing(escape) { match in
            guard let high = match.1.flatMap({ UInt16($0, radix: 16) }),
                  let low = match.2.flatMap({ UInt16($0, radix: 16) })
            else { return String(match.0) }
            return String(decoding: [high, low], as: UTF16.self)
        }
    }

    private static func line(of error: YamlError) -> Int? {
        switch error {
        // The scanner notices a mistake late, often on the next line, so where it started is the better answer.
        case .scanner(let context, _, let mark, _): context?.mark.line ?? mark.line
        case .parser(_, _, let mark, _), .composer(_, _, let mark, _): mark.line
        case .duplicatedKeysInMapping(_, let context): context.mark.line
        default: nil
        }
    }

    /// A second line of defense, on what was actually built. Without recursion.
    private static func check(_ root: Node) throws {
        var waiting = [(node: root, depth: 1)]
        while let (node, depth) = waiting.popLast() {
            guard node.anchor == nil else { throw TransferError.damaged }
            switch node {
            case .scalar(let scalar):
                // Neither is a number a plan can hold.
                guard scalar.style != .plain || !unbounded.contains(scalar.string) else { throw refusal(node) }
            case .sequence(let sequence):
                guard depth <= YAMLScan.maximumDepth else { throw TransferError.damaged }
                waiting += sequence.map { ($0, depth + 1) }
            case .mapping(let mapping):
                guard depth <= YAMLScan.maximumDepth else { throw TransferError.damaged }
                for pair in mapping {
                    guard isText(pair.key) else { throw refusal(pair.key) }
                    waiting += [(pair.key, depth + 1), (pair.value, depth + 1)]
                }
            case .alias: throw TransferError.damaged
            }
        }
    }

    private static func refusal(_ node: Node) -> TransferError {
        node.mark.map { .unreadablePlanLine($0.line) } ?? .damaged
    }

    /// A set, not a pattern: this runs for every value in the file.
    private static let unbounded: Set = Set([".inf", ".Inf", ".INF"].flatMap { [$0, "+" + $0, "-" + $0] })
        .union([".nan", ".NaN", ".NAN"])

    /// Whether a key is text to YAML 1.2, not a number, a truth value or nothing.
    private static func isText(_ key: Node) -> Bool {
        guard case .scalar(let scalar) = key, let text = key.text else { return false }
        guard scalar.style == .plain else { return true }
        if ["true", "True", "TRUE", "false", "False", "FALSE"].contains(text) || unbounded.contains(text) { return false }
        // Nearly every key starts with a letter, and a pattern is slow.
        guard let first = text.first, first.isNumber || "+-.".contains(first) else { return true }
        return text.wholeMatch(of: /[+\-]?(\.\d+|\d+(\.\d*)?)([eE][+\-]?\d+)?|0x[0-9a-fA-F]+|0o[0-7]+/) == nil
    }
}

extension Node {
    /// The text of a single value. Nil for a list, a mapping, and for nothing.
    var text: String? {
        guard case .scalar(let scalar) = self else { return nil }
        if scalar.style == .plain, ["", "~", "null", "Null", "NULL"].contains(scalar.string) { return nil }
        return scalar.string
    }

    var isNothing: Bool {
        if case .scalar = self { return text == nil }
        return false
    }
}
