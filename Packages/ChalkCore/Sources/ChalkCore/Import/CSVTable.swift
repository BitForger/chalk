import Foundation

/// Rows of a CSV file. Handles quoted fields, line breaks inside quotes, any line ending,
/// a byte-order mark, and commas, semicolons or tabs between fields.
struct CSVTable {
    struct Row {
        /// Line in the file where the row starts, counted from 1.
        let line: Int
        let fields: [String]
    }

    let header: [String]
    let rows: [Row]
    let delimiter: UInt8

    init(data: Data) throws {
        let bytes = try Self.utf8(data)
        delimiter = Self.delimiter(in: bytes)
        var rows = try Self.parse(bytes, delimiter: delimiter)
        guard !rows.isEmpty else { throw TransferError.empty }
        header = rows.removeFirst().fields.map(\.trimmed)
        self.rows = rows
    }

    private static func utf8(_ data: Data) throws -> [UInt8] {
        var text: String?
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            text = String(data: data, encoding: .utf16)
        } else {
            // Spreadsheet programs on Windows may save in the older encoding.
            text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
        }
        guard var text, !text.contains("\0") else { throw TransferError.unknownFile }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        return Array(text.utf8)
    }

    /// Whichever separator appears most in the first line, outside quotes.
    private static func delimiter(in bytes: [UInt8]) -> UInt8 {
        var counts: [UInt8: Int] = [:]
        var isQuoted = false
        for byte in bytes {
            if byte == quote { isQuoted.toggle() }
            if isQuoted { continue }
            if byte == lineFeed || byte == carriageReturn { break }
            counts[byte, default: 0] += 1
        }
        return [comma, semicolon, tab].max { counts[$0, default: 0] < counts[$1, default: 0] } ?? comma
    }

    private static func parse(_ bytes: [UInt8], delimiter: UInt8) throws -> [Row] {
        var rows: [Row] = []
        var fields: [String] = []
        var field: [UInt8] = []
        var line = 1
        var rowLine = 1
        var quoteLine: Int?
        var index = 0

        func endRow() {
            fields.append(String(decoding: field, as: UTF8.self))
            field.removeAll(keepingCapacity: true)
            if fields.contains(where: { !$0.isEmpty }) { rows.append(Row(line: rowLine, fields: fields)) }
            fields.removeAll(keepingCapacity: true)
        }

        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            let endsLine = byte == lineFeed || (byte == carriageReturn && !(index < bytes.count && bytes[index] == lineFeed))
            if endsLine { line += 1 }

            if quoteLine != nil {
                if byte != quote {
                    field.append(byte)
                } else if index < bytes.count, bytes[index] == quote {
                    field.append(quote)
                    index += 1
                } else {
                    quoteLine = nil
                }
            } else if byte == quote, field.isEmpty {
                quoteLine = line
            } else if byte == delimiter {
                fields.append(String(decoding: field, as: UTF8.self))
                field.removeAll(keepingCapacity: true)
            } else if endsLine {
                endRow()
                rowLine = line
            } else if byte != carriageReturn {
                field.append(byte)
            }
        }
        // Without its end the rest of the file has been swallowed, so no part of it can be trusted.
        if let quoteLine { throw TransferError.unclosedQuote(line: quoteLine) }
        endRow()
        return rows
    }

    private static let quote = UInt8(ascii: "\"")
    private static let comma = UInt8(ascii: ",")
    private static let semicolon = UInt8(ascii: ";")
    private static let tab = UInt8(ascii: "\t")
    private static let lineFeed = UInt8(ascii: "\n")
    private static let carriageReturn = UInt8(ascii: "\r")

    /// Reads `72.5`, `72,5` and `1,234.5`. Returns `nil` when the text is not a number,
    /// or when `1,234` could mean two things.
    static func number(_ text: String, commaIsDecimal: Bool) -> Double? {
        var text = text.filter { !$0.isWhitespace }
        switch (text.lastIndex(of: "."), text.lastIndex(of: ",")) {
        case (let dot?, let comma?):
            text = dot > comma
                ? text.replacingOccurrences(of: ",", with: "")
                : text.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        case (nil, let comma?):
            if !commaIsDecimal, text.distance(from: comma, to: text.endIndex) == 4 { return nil }
            text = text.replacingOccurrences(of: ",", with: ".")
        default: break
        }
        // `Double` also accepts words such as "nan" and hexadecimal.
        guard text.allSatisfy({ "0123456789.-+eE".contains($0) }), let value = Double(text), value.isFinite else { return nil }
        return value
    }
}
