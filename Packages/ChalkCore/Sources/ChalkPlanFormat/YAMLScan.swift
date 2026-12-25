import ChalkCore

/// Looks through YAML before Yams builds it, and refuses what could make that slow or huge: anchors and
/// aliases (a few lines can stand for billions of values), tags, more than one document and deep nesting.
///
/// It follows libyaml's scanner, so that a `&` or a bracket inside quotes, a comment or a block of text is
/// left alone. Where libyaml would stop at a mistake, what comes after no longer matters, and Yams reports it.
struct YAMLScan {
    static let maximumDepth = 32

    private let text: [Unicode.Scalar]
    private var index = 0
    private var line = 1
    private var column = 0
    private var flowLevel = 0
    /// Columns of the open block collections.
    private var indents: [Int] = []
    /// Where a key would start, if a colon follows on this line.
    private var keyColumn: Int?

    static func check(_ text: String) throws {
        var scan = YAMLScan(text: Array(text.unicodeScalars))
        try scan.run()
    }

    private init(text: [Unicode.Scalar]) {
        self.text = text
    }

    private func peek(_ offset: Int = 0) -> Unicode.Scalar? {
        index + offset < text.count ? text[index + offset] : nil
    }

    private static func isBreak(_ scalar: Unicode.Scalar?) -> Bool {
        switch scalar {
        case "\n", "\r", "\u{85}", "\u{2028}", "\u{2029}": true
        default: false
        }
    }

    private static func isBlank(_ scalar: Unicode.Scalar?) -> Bool { scalar == " " || scalar == "\t" }

    /// A space, a line break or the end.
    private func isEnd(_ offset: Int) -> Bool {
        let scalar = peek(offset)
        return scalar == nil || Self.isBlank(scalar) || Self.isBreak(scalar)
    }

    private var isDocumentMarker: Bool {
        column == 0 && (peek() == "-" || peek() == ".") && peek(1) == peek() && peek(2) == peek() && isEnd(3)
    }

    private mutating func advance() {
        index += 1
        column += 1
    }

    private mutating func advanceLine() {
        index += peek() == "\r" && peek(1) == "\n" ? 2 : 1
        line += 1
        column = 0
        keyColumn = nil
    }

    private mutating func advanceAny() {
        if Self.isBreak(peek()) { advanceLine() } else { advance() }
    }

    private mutating func skipLine() {
        while peek() != nil, !Self.isBreak(peek()) { advance() }
    }

    private mutating func open(_ column: Int) throws {
        if column > indents.last ?? -1 { indents.append(column) }
        try checkDepth()
    }

    private func checkDepth() throws {
        guard indents.count + flowLevel <= Self.maximumDepth else { throw TransferError.damaged }
    }

    private mutating func run() throws {
        var hasContent = false
        var hasEnded = false
        var documentStarted = false
        while let scalar = peek() {
            if Self.isBlank(scalar) { advance(); continue }
            if Self.isBreak(scalar) { advanceLine(); continue }
            if scalar == "#" { skipLine(); continue }
            // Only the first one is read as a mark at the start; a later one hides nothing from libyaml.
            guard scalar != "\u{FEFF}" else { throw TransferError.unreadablePlanLine(line) }
            if flowLevel == 0 {
                while let last = indents.last, last > column { indents.removeLast() }
            }
            guard !hasEnded else { throw TransferError.damaged }
            if column == 0, scalar == "%" { throw TransferError.unreadablePlanLine(line) }
            if isDocumentMarker {
                if scalar == "." {
                    hasEnded = true
                } else {
                    guard !documentStarted, !hasContent else { throw TransferError.damaged }
                    documentStarted = true
                }
                indents = []
                keyColumn = nil
                for _ in 0..<3 { advance() }
                continue
            }
            hasContent = true
            switch scalar {
            case "[", "{":
                if flowLevel == 0 { keyColumn = column }
                flowLevel += 1
                try checkDepth()
                advance()
            case "]", "}":
                flowLevel = max(0, flowLevel - 1)
                advance()
            case ",":
                advance()
            case "-" where isEnd(1):
                if flowLevel == 0 { try open(column) }
                keyColumn = nil
                advance()
            case "?" where flowLevel > 0 || isEnd(1), ":" where flowLevel > 0 || isEnd(1):
                if flowLevel == 0 { try open(scalar == ":" ? keyColumn ?? column : column) }
                keyColumn = nil
                advance()
            case "&", "*", "!":
                throw TransferError.unreadablePlanLine(line)
            case "|" where flowLevel == 0, ">" where flowLevel == 0:
                skipBlockText()
            case "\"", "'":
                if flowLevel == 0 { keyColumn = column }
                skipQuoted(scalar)
            default:
                if flowLevel == 0 { keyColumn = column }
                skipPlain()
            }
        }
    }

    private mutating func skipQuoted(_ quote: Unicode.Scalar) {
        advance()
        while let scalar = peek() {
            if quote == "\"", scalar == "\\" {
                advance()
                if peek() != nil { advanceAny() }
            } else if scalar == quote {
                advance()
                // Two single quotes stand for one.
                guard quote == "'", peek() == "'" else { return }
                advance()
            } else {
                advanceAny()
            }
        }
    }

    private mutating func skipPlain() {
        let parent = indents.last ?? -1
        // The first character is always part of it, whatever it is.
        advance()
        while true {
            while !isEnd(0) {
                if peek() == ":", isEnd(1) { return }
                if flowLevel > 0, let next = peek(), ",[]{}".unicodeScalars.contains(next) { return }
                advance()
            }
            guard peek() != nil else { return }
            var brokeLine = false
            while Self.isBlank(peek()) || Self.isBreak(peek()) {
                brokeLine = brokeLine || Self.isBreak(peek())
                advanceAny()
            }
            if flowLevel == 0, brokeLine, column < parent + 1 { return }
            if peek() == "#" || isDocumentMarker { return }
        }
    }

    /// The text after `|` or `>`: every following line indented at least as far as the first.
    private mutating func skipBlockText() {
        let parent = indents.last ?? -1
        advance()
        var increment = 0
        while let scalar = peek(), "+-123456789".unicodeScalars.contains(scalar) {
            if let digit = Int(String(scalar)) { increment = digit }
            advance()
        }
        skipLine()
        if peek() != nil { advanceLine() }

        var indent = increment == 0 ? 0 : max(parent, 0) + increment
        var deepest = 0
        func skipEmptyLines() {
            while true {
                while indent == 0 || column < indent, peek() == " " { advance() }
                deepest = max(deepest, column)
                guard Self.isBreak(peek()) else { return }
                advanceLine()
            }
        }
        skipEmptyLines()
        if indent == 0 { indent = max(deepest, parent + 1, 1) }
        while column == indent, peek() != nil {
            skipLine()
            if peek() != nil { advanceLine() }
            skipEmptyLines()
        }
    }
}
