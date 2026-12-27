import ChalkCore
import SwiftUI

/// One moment of a figure, fitted into the space it is given.
///
/// Where something hides what is behind it (the head, the near arm crossing the body), the drawing is cut away
/// rather than painted over, so that it is right on any background.
struct FigureCanvas: View {
    let figure: ExerciseFigure
    let progress: Double
    var colors = FigureColors()

    var body: some View {
        Canvas { context, size in
            FigureDrawing(figure: figure, progress: progress, colors: colors).draw(in: context, size: size)
        }
    }
}

struct FigureColors: Equatable {
    var body = Color.primary
    var gear = Color.accentColor
    /// Benches, racks and the floor. Still visible in dark mode, and darker or lighter with Increase Contrast.
    var furniture = Color(.systemGray3)
}

/// Draws in the figure's own units, with y going up. Looks like the reference renderer the figures were made with.
private struct FigureDrawing {
    let figure: ExerciseFigure
    let progress: Double
    private let pose: FigurePose

    private let body: GraphicsContext.Shading
    private let farBody: GraphicsContext.Shading
    private let gear: GraphicsContext.Shading
    private let furniture: GraphicsContext.Shading

    private static let limbWidth = 3.0
    /// The limb and the gap on both sides of it.
    private static let gapWidth = limbWidth + 2.6

    init(figure: ExerciseFigure, progress: Double, colors: FigureColors) {
        self.figure = figure
        self.progress = progress
        body = .color(colors.body)
        farBody = .color(colors.body.opacity(0.4))
        gear = .color(colors.gear)
        furniture = .color(colors.furniture)
        pose = FigurePose(figure, at: progress)
    }

    func draw(in context: GraphicsContext, size: CGSize) {
        let frame = figure.frame
        guard frame.width > 0, frame.height > 0 else { return }
        let scale = min(size.width / frame.width, size.height / frame.height)
        var context = context
        context.translateBy(
            x: (size.width - frame.width * scale) / 2 - frame.x * scale,
            y: (size.height - frame.height * scale) / 2 + (frame.y + frame.height) * scale)
        context.scaleBy(x: scale, y: -scale)

        if figure.hasFloor {
            stroke([at(frame.x + 3, 0.4), at(frame.x + frame.width - 3, 0.4)], 1.1, furniture, in: context)
        }
        draw(.back, in: context)

        let farArm = [pose.shoulderFar, pose.elbowFar, pose.handFar]
        let farLeg = [pose.hipFar, pose.kneeFar, pose.footFar, pose.toeFar]
        // One path, so that the pale arm and leg don't darken where they cross.
        var far = path(farArm)
        far.addPath(path(farLeg))
        let isFront = figure.view == .front
        if !isFront { cut(far, width: Self.limbWidth, in: context) }
        context.stroke(far, with: isFront ? body : farBody, style: style(Self.limbWidth))
        draw(.middle, in: context)

        if isFront {
            limb([pose.shoulderFar, pose.shoulder], in: context)
            limb([pose.hipFar, pose.hipNear], in: context)
        }
        limb([pose.hip, pose.waist, pose.neck], in: context)
        // The neck ends where the head begins.
        let dx = pose.head.x - pose.neck.x, dy = pose.head.y - pose.neck.y
        let length = hypot(dx, dy)
        let part = (length - FigurePose.Length.headRadius) / length
        limb([pose.neck, CGPoint(x: pose.neck.x + dx * part, y: pose.neck.y + dy * part)], in: context)
        let head = circle(pose.head, FigurePose.Length.headRadius)
        cut(filled: head, in: context)
        context.stroke(head, with: body, lineWidth: Self.limbWidth)

        limb([pose.hipNear, pose.knee, pose.foot, pose.toe], in: context)
        draw(.front, in: context)
        if !isFront {
            let start = CGPoint(
                x: pose.shoulder.x + (pose.elbow.x - pose.shoulder.x) * 0.25,
                y: pose.shoulder.y + (pose.elbow.y - pose.shoulder.y) * 0.25)
            cut(path([start, pose.elbow, pose.hand]), width: Self.gapWidth, in: context)
        }
        limb([pose.shoulder, pose.elbow, pose.hand], in: context)
        draw(.top, in: context)
    }

    private func draw(_ layer: FigureProp.Layer, in context: GraphicsContext) {
        for prop in figure.props where prop.layer == layer { draw(prop.shape, in: context) }
    }

    private func draw(_ shape: FigureProp.Shape, in context: GraphicsContext) {
        func point(_ anchor: FigureAnchor) -> CGPoint { pose.point(anchor, at: progress) }
        switch shape {
        case .line(let points, let width, let paint):
            stroke(points.map(point), width, shading(paint), in: context)
        case .circle(let center, let radius, let width, let paint):
            context.stroke(circle(point(center), radius), with: shading(paint), lineWidth: width)
        case .plate(let center, let radius):
            let center = point(center)
            context.stroke(circle(center, radius), with: gear, lineWidth: Self.limbWidth)
            context.fill(circle(center, 1.65), with: gear)
        case .barbell(let center, let halfWidth, let radius):
            let center = point(center)
            stroke(
                [at(center.x - halfWidth, center.y), at(center.x + halfWidth, center.y)], 2, gear, in: context)
            for x in [center.x - (halfWidth - 6), center.x + (halfWidth - 6)] {
                stroke([at(x, center.y - radius), at(x, center.y + radius)], 4, gear, in: context)
            }
        case .dumbbell(let center, let angle):
            let center = point(center)
            let radians = angle * .pi / 180
            let dx = sin(radians), dy = cos(radians)
            func along(_ distance: Double, _ across: Double) -> CGPoint {
                at(center.x + dx * distance - dy * across, center.y + dy * distance + dx * across)
            }
            stroke([along(-5.5, 0), along(5.5, 0)], 2, gear, in: context)
            for end in [-5.5, 5.5] { stroke([along(end, -3), along(end, 3)], 3.4, gear, in: context) }
        case .dumbbellEnd(let center):
            let ring = circle(point(center), 3.6)
            cut(filled: ring, in: context)
            context.stroke(ring, with: gear, lineWidth: 2.6)
        case .kettlebell(let handle):
            let handle = point(handle)
            context.stroke(circle(at(handle.x, handle.y - 3), 3), with: gear, lineWidth: 2)
            context.fill(circle(at(handle.x, handle.y - 9), 5.1), with: gear)
        case .cable(let points):
            stroke(points.map(point), 1.3, gear, in: context)
        case .band(let points):
            stroke(points.map(point), 2.2, gear, in: context)
        }
    }

    private func shading(_ paint: FigureProp.Paint) -> GraphicsContext.Shading {
        switch paint {
        case .furniture: furniture
        case .gear: gear
        case .body: body
        }
    }

    private func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    private func path(_ points: [CGPoint]) -> Path {
        Path { $0.addLines(points) }
    }

    private func circle(_ center: CGPoint, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    }

    private func style(_ width: Double) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    private func stroke(
        _ points: [CGPoint], _ width: Double, _ shading: GraphicsContext.Shading, in context: GraphicsContext
    ) {
        context.stroke(path(points), with: shading, style: style(width))
    }

    private func limb(_ points: [CGPoint], in context: GraphicsContext) {
        stroke(points, Self.limbWidth, body, in: context)
    }

    private func cut(_ path: Path, width: Double, in context: GraphicsContext) {
        var eraser = context
        eraser.blendMode = .destinationOut
        eraser.stroke(path, with: .color(.black), style: style(width))
    }

    private func cut(filled path: Path, in context: GraphicsContext) {
        var eraser = context
        eraser.blendMode = .destinationOut
        eraser.fill(path, with: .color(.black))
    }
}
