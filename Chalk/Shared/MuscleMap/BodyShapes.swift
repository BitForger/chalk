import ChalkCore
import SwiftUI

/// `BodyArtwork` as paths, front and back next to each other. Parsed once.
nonisolated enum BodyShapes {
    /// Half the width of one body.
    private static let halfWidth = 78.0
    /// From the middle of the front body to the middle of the back one.
    private static let backOffset = 166.0
    static let size = CGSize(width: backOffset + 2 * halfWidth, height: 392)

    /// Gray behind the muscles, of both bodies.
    static let body: Path = {
        // United, or a seam shows down the middle.
        let right = path(BodyArtwork.silhouette).union(path(BodyArtwork.head))
        let front = right.union(right.applying(CGAffineTransform(scaleX: -1, y: 1)))
        var drawing = front.applying(CGAffineTransform(translationX: halfWidth, y: 0))
        drawing.addPath(front.applying(CGAffineTransform(translationX: halfWidth + backOffset, y: 0)))
        return drawing
    }()

    static let muscles: [Muscle: Path] = Dictionary(uniqueKeysWithValues: Muscle.allCases.map { muscle in
        var drawing = Path()
        for (side, offset) in [(BodyArtwork.front, 0), (BodyArtwork.back, backOffset)] {
            for data in side[muscle] ?? [] { drawing.addPath(mirrored(path(data), offset: offset)) }
        }
        return (muscle, drawing)
    })

    /// Nil unless all of `data` is M, L, C and Z commands with absolute coordinates.
    static func parse(_ data: String) -> Path? {
        var path = Path()
        var command: Character = " "
        var numbers: [Double] = []
        for token in data.split(whereSeparator: { $0 == " " || $0 == "," || $0.isNewline }) {
            var digits = token
            if let first = token.first, "MLCZ".contains(first) {
                guard numbers.isEmpty else { return nil }
                command = first
                digits = token.dropFirst()
                if command == "Z" {
                    guard digits.isEmpty else { return nil }
                    path.closeSubpath()
                }
                if digits.isEmpty { continue }
            }
            guard let number = Double(digits) else { return nil }
            numbers.append(number)
            let points = stride(from: 0, to: numbers.count - 1, by: 2).map { CGPoint(x: numbers[$0], y: numbers[$0 + 1]) }
            switch (command, numbers.count) {
            case ("M", 2): path.move(to: points[0])
            case ("L", 2): path.addLine(to: points[0])
            case ("C", 6): path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case ("M", ..<2), ("L", ..<2), ("C", ..<6): continue
            default: return nil
            }
            numbers = []
        }
        return numbers.isEmpty ? path : nil
    }

    /// The tests check that every string parses.
    private static func path(_ data: String) -> Path { parse(data) ?? Path() }

    /// Both halves of one body, `offset` to the right of the front one.
    private static func mirrored(_ half: Path, offset: Double) -> Path {
        var whole = half
        whole.addPath(half.applying(CGAffineTransform(scaleX: -1, y: 1)))
        return whole.applying(CGAffineTransform(translationX: halfWidth + offset, y: 0))
    }
}

/// One part of the drawing, scaled from `BodyShapes.size` to the view.
nonisolated struct BodyShape: Shape {
    let drawing: Path

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / BodyShapes.size.width, rect.height / BodyShapes.size.height)
        return drawing.applying(CGAffineTransform(
            a: scale, b: 0, c: 0, d: scale,
            tx: rect.midX - scale * BodyShapes.size.width / 2, ty: rect.midY - scale * BodyShapes.size.height / 2))
    }
}
