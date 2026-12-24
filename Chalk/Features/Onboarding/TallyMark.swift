import SwiftUI

/// Four white chalk strokes with a yellow slash across them. Draws itself stroke by stroke if asked.
struct TallyMark: View {
    var isAnimated = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDrawn = false

    var body: some View {
        let showsAll = isDrawn || !isAnimated || reduceMotion
        ZStack {
            ForEach(ChalkStroke.tally.indices, id: \.self) { index in
                let isSlash = index == ChalkStroke.tally.count - 1
                ChalkStroke.tally[index]
                    .drawn(showsAll ? 1 : 0)
                    .fill(isSlash ? Chalkboard.yellow : Chalkboard.white)
                    .animation(.easeOut(duration: 0.3).delay(0.4 + Double(index) * 0.22), value: isDrawn)
            }
        }
        .mask { ChalkDust() }
        .aspectRatio(690 / 500, contentMode: .fit)
        .onAppear { isDrawn = true }
    }
}

/// One stroke. Positions are fractions of the drawing area, measured from the app icon.
nonisolated private struct ChalkStroke: Shape {
    let start: UnitPoint
    let end: UnitPoint
    var progress = 1.0

    static let tally = [
        ChalkStroke(start: UnitPoint(x: 0.18, y: 0), end: UnitPoint(x: 0.165, y: 1)),
        ChalkStroke(start: UnitPoint(x: 0.385, y: 0), end: UnitPoint(x: 0.4, y: 1)),
        ChalkStroke(start: UnitPoint(x: 0.625, y: 0), end: UnitPoint(x: 0.595, y: 1)),
        ChalkStroke(start: UnitPoint(x: 0.82, y: 0), end: UnitPoint(x: 0.835, y: 1)),
        ChalkStroke(start: UnitPoint(x: 0.015, y: 0.77), end: UnitPoint(x: 0.985, y: 0.22)),
    ]

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func drawn(_ progress: Double) -> ChalkStroke {
        ChalkStroke(start: start, end: end, progress: progress)
    }

    func path(in rect: CGRect) -> Path {
        guard progress > 0 else { return Path() }
        let from = CGPoint(x: rect.minX + start.x * rect.width, y: rect.minY + start.y * rect.height)
        let dx = (end.x - start.x) * rect.width
        let dy = (end.y - start.y) * rect.height
        let thickness = rect.width * 0.11
        let bar = CGRect(x: 0, y: -thickness / 2, width: hypot(dx, dy) * progress, height: thickness)
        let corner = min(thickness * 0.2, bar.width / 2)
        return Path(roundedRect: bar, cornerRadius: corner)
            .applying(CGAffineTransform(translationX: from.x, y: from.y).rotated(by: atan2(dy, dx)))
    }
}

/// An opaque mask with small holes, which makes the strokes look like chalk on a rough board.
private struct ChalkDust: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            context.blendMode = .destinationOut
            // A fixed sequence, so the texture is the same every time it is drawn.
            var state: UInt64 = 5
            func random() -> Double {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Double(state >> 40) / Double(1 << 24)
            }
            var holes = Path()
            for _ in 0..<1400 {
                let length = size.width * (0.003 + random() * 0.007)
                holes.addEllipse(in: CGRect(
                    x: random() * size.width, y: random() * size.height, width: length * 0.6, height: length
                ))
            }
            context.fill(holes, with: .color(.black.opacity(0.75)))
        }
    }
}

#Preview {
    TallyMark(isAnimated: true)
        .padding(60)
        .background(Chalkboard.gradient)
}
