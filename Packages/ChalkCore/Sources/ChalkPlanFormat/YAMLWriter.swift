import Foundation

/// Writes block style only, so that no brackets or braces appear. Written by hand because libyaml does not
/// indent lists under their key, and this file is meant to be read.
struct YAMLWriter {
    private var lines: [String] = []

    static func text(_ root: [(String, YAMLTree)], comment: String) -> String {
        var writer = YAMLWriter()
        writer.lines = ["# \(comment)"]
        writer.write(root, indent: 0, firstPrefix: nil)
        return writer.lines.joined(separator: "\n") + "\n"
    }

    /// `firstPrefix` replaces the indentation of the first line, for a mapping that starts after "- ".
    private mutating func write(_ pairs: [(String, YAMLTree)], indent: Int, firstPrefix: String?) {
        for (index, (key, value)) in pairs.enumerated() {
            let prefix = (index == 0 ? firstPrefix : nil) ?? String(repeating: " ", count: indent)
            write(value, after: "\(prefix)\(Self.scalar(key)):", indent: indent)
        }
    }

    private mutating func write(_ value: YAMLTree, after head: String, indent: Int) {
        switch value {
        case .literal(let text):
            lines.append("\(head) \(text)")
        case .string(let text):
            if Self.fitsBlock(text) {
                lines.append("\(head) |-")
                let padding = String(repeating: " ", count: indent + 2)
                lines += text.split(separator: "\n", omittingEmptySubsequences: false)
                    .map { $0.isEmpty ? "" : padding + $0 }
            } else {
                lines.append("\(head) \(Self.scalar(text))")
            }
        case .mapping(let pairs):
            lines.append(head)
            write(pairs, indent: indent + 2, firstPrefix: nil)
        case .sequence(let items):
            lines.append(head)
            let padding = String(repeating: " ", count: indent + 2)
            for item in items {
                if case .mapping(let pairs) = item {
                    write(pairs, indent: indent + 4, firstPrefix: "\(padding)- ")
                } else {
                    write(item, after: "\(padding)-", indent: indent + 2)
                }
            }
        }
    }

    /// Whether text of several lines can be shown as it is, and read back the same.
    private static func fitsBlock(_ text: String) -> Bool {
        guard text.contains("\n"), !text.hasSuffix("\n"), let first = text.unicodeScalars.first,
              first != " ", first != "\t", first != "\n"
        else { return false }
        return text.unicodeScalars.allSatisfy { $0 == "\n" || $0 == "\t" || !needsEscape($0) }
            // Spaces alone on a line would be lost.
            && text.split(separator: "\n").allSatisfy { !$0.allSatisfy(\.isWhitespace) }
    }

    private static func needsEscape(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0..<0x20, 0x7F...0x9F, 0x2028, 0x2029, 0xFEFF, 0xFFFE, 0xFFFF: true
        default: false
        }
    }

    private static let reserved: Set = ["true", "false", "yes", "no", "on", "off", "null", "y", "n"]

    /// Plain only when no reader could take it for anything but this text.
    private static func scalar(_ text: String) -> String {
        let isPlain = text.first?.isLetter == true && text.last != " " && !reserved.contains(text.lowercased())
            && text.allSatisfy { $0.isLetter || $0.isNumber || " -_.,'()/+".contains($0) }
        if isPlain || UUID(uuidString: text) != nil { return text }
        var quoted = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": quoted += "\\\""
            case "\\": quoted += "\\\\"
            case "\n": quoted += "\\n"
            case "\t": quoted += "\\t"
            case "\r": quoted += "\\r"
            default:
                if needsEscape(scalar) {
                    let hex = String(scalar.value, radix: 16, uppercase: true)
                    quoted += "\\u" + String(repeating: "0", count: max(0, 4 - hex.count)) + hex
                } else {
                    quoted.unicodeScalars.append(scalar)
                }
            }
        }
        return quoted + "\""
    }
}
