import SwiftUI

/// The logo: a six-sided C around a block of chalk, in the colors for cobalt. Draws itself if asked.
struct ChalkMark: View {
    var isAnimated = false
    var ring = Brand.white
    var block = Brand.lilac

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDrawn = false

    var body: some View {
        let showsAll = isDrawn || !isAnimated || reduceMotion
        ZStack {
            HexagonRing(progress: showsAll ? 1 : 0)
                .fill(ring)
                .animation(.easeInOut(duration: 0.9), value: isDrawn)
            Hexagon()
                .fill(block)
                .scaleEffect(showsAll ? 1 : 0)
                .animation(.spring(duration: 0.4, bounce: 0.3).delay(0.8), value: isDrawn)
        }
        .aspectRatio(1, contentMode: .fit)
        .task {
            // Not in onAppear: the first layout would be animated too, and the mark would slide in from a corner.
            try? await Task.sleep(for: .seconds(0.3))
            isDrawn = true
        }
    }
}

/// Measured in a box of 100 × 100, like the app icon. Brand/make-artwork.swift draws the same shapes.
nonisolated private enum MarkGeometry {
    static let ringRadius = 35.0
    static let ringWidth = 12.0
    /// Half the height of the opening on the right.
    static let slot = 8.5
    static let centerRadius = 16.5

    /// The corners of a hexagon that stands on a point, from the upper right one counterclockwise.
    static func corners(radius: Double) -> [CGPoint] {
        [30.0, 90, 150, 210, 270, 330].map {
            let angle = Angle(degrees: $0).radians
            return CGPoint(x: 50 + radius * cos(angle), y: 50 - radius * sin(angle))
        }
    }

    static func fit(_ rect: CGRect) -> CGAffineTransform {
        let scale = min(rect.width, rect.height) / 100
        return CGAffineTransform(translationX: rect.midX - 50 * scale, y: rect.midY - 50 * scale)
            .scaledBy(x: scale, y: scale)
    }
}

nonisolated private struct HexagonRing: Shape {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard progress > 0 else { return Path() }
        let corners = MarkGeometry.corners(radius: MarkGeometry.ringRadius)
        var line = Path()
        line.addLines(
            [CGPoint(x: corners[0].x, y: 50 - MarkGeometry.slot)] + corners
                + [CGPoint(x: corners[0].x, y: 50 + MarkGeometry.slot)])
        return line.trimmedPath(from: 0, to: min(progress, 1))
            .strokedPath(StrokeStyle(lineWidth: MarkGeometry.ringWidth, lineJoin: .miter))
            .applying(MarkGeometry.fit(rect))
    }
}

nonisolated private struct Hexagon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines(MarkGeometry.corners(radius: MarkGeometry.centerRadius))
        path.closeSubpath()
        return path.applying(MarkGeometry.fit(rect))
    }
}

#Preview {
    ChalkMark(isAnimated: true)
        .padding(60)
        .background(Brand.cobalt)
}
