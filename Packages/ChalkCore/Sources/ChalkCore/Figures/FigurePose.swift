import CoreGraphics
import Foundation

/// Where every joint is at one moment of the movement.
///
/// Limbs have fixed lengths. A pose places the hands and feet, and the elbows and knees follow.
/// Missing values fall back: `chest` to `torso`, `head` to `chest`, and the far hand, foot and toe to the near ones,
/// mirrored in front view.
public struct FigurePose: Sendable, Equatable {
    /// The fixed lengths, in the units of the drawing.
    public enum Length {
        /// Two halves, so that a back can curl.
        public static let torso = 28.0
        /// From the neck to the middle of the head.
        public static let neck = 11.5
        public static let headRadius = 6.0
        public static let upperArm = 16.0
        public static let forearm = 15.0
        public static let thigh = 24.0
        public static let shin = 23.5
        public static let foot = 8.0
        /// A foot seen from the front.
        public static let footFromFront = 5.0
        /// From the middle to a shoulder or hip, in front view.
        public static let shoulder = 9.0
        public static let hip = 5.0
    }

    public private(set) var hip, waist, neck, head: CGPoint
    public private(set) var shoulder, shoulderFar, hipNear, hipFar: CGPoint
    public private(set) var elbow, hand, elbowFar, handFar: CGPoint
    public private(set) var knee, foot, kneeFar, footFar, toe, toeFar: CGPoint
    /// How far the worst hand or foot is from where its pose puts it, because the limb is not that long or short.
    /// With turning or swept limbs, only the start and end poses are judged: between them nothing is aimed at.
    public private(set) var miss: Double

    /// `progress` runs from 0, the start pose, to 1, the end pose.
    public init(_ figure: ExerciseFigure, at progress: Double) {
        self.init(placing: figure, at: progress)
        guard !figure.turn.isEmpty || !figure.sweep.isEmpty else { return }
        let start = FigurePose(placing: figure, at: 0), end = FigurePose(placing: figure, at: 1)
        for limb in figure.sweep {
            move(limb) { $0.sweep($1, $2, $3, from: start, to: end, at: progress) }
        }
        for limb in figure.turn {
            move(limb) { $0.turn($1, $2, $3, from: start, to: end, at: progress) }
        }
        miss = max(start.miss, end.miss)
    }

    private typealias Joint = WritableKeyPath<FigurePose, CGPoint>

    /// Gives the joints of a limb, from the body outwards, to `movement`. A toe goes along with its foot.
    private mutating func move(_ limb: ExerciseFigure.Limb, by movement: (inout FigurePose, Joint, Joint, Joint) -> Void) {
        let (root, joint, tip, toe): (Joint, Joint, Joint, Joint?) = switch limb {
        case .hand: (\.shoulder, \.elbow, \.hand, nil)
        case .handFar: (\.shoulderFar, \.elbowFar, \.handFar, nil)
        case .foot: (\.hipNear, \.knee, \.foot, \.toe)
        case .footFar: (\.hipFar, \.kneeFar, \.footFar, \.toeFar)
        }
        let before = self[keyPath: tip]
        movement(&self, root, joint, tip)
        guard let toe else { return }
        self[keyPath: toe].x += self[keyPath: tip].x - before.x
        self[keyPath: toe].y += self[keyPath: tip].y - before.y
    }

    /// Swings both bones a quarter circle out of or into the drawing: what is seen of each is its start times the
    /// cosine plus its end times the sine, so a bend that both ends share stays.
    private mutating func sweep(
        _ root: Joint, _ joint: Joint, _ tip: Joint, from start: FigurePose, to end: FigurePose, at progress: Double
    ) {
        let first = cos(progress * .pi / 2), last = sin(progress * .pi / 2)
        for (a, b) in [(root, joint), (joint, tip)] {
            func part(_ axis: KeyPath<CGPoint, CGFloat>) -> Double {
                (start[keyPath: b][keyPath: axis] - start[keyPath: a][keyPath: axis]) * first
                    + (end[keyPath: b][keyPath: axis] - end[keyPath: a][keyPath: axis]) * last
            }
            self[keyPath: b] = CGPoint(x: self[keyPath: a].x + part(\.x), y: self[keyPath: a].y + part(\.y))
        }
    }

    /// Turns both bones of a limb from the angle they have at the start to the one at the end, the short way
    /// round, changing their length evenly too.
    private mutating func turn(
        _ root: Joint, _ joint: Joint, _ tip: Joint, from start: FigurePose, to end: FigurePose, at progress: Double
    ) {
        func bone(_ a: Joint, _ b: Joint) -> (angle: Double, length: Double) {
            func angle(_ pose: FigurePose) -> Double {
                atan2(pose[keyPath: b].x - pose[keyPath: a].x, pose[keyPath: b].y - pose[keyPath: a].y) * 180 / .pi
            }
            func length(_ pose: FigurePose) -> Double {
                hypot(pose[keyPath: b].x - pose[keyPath: a].x, pose[keyPath: b].y - pose[keyPath: a].y)
            }
            let first = angle(start)
            var turned = (angle(end) - first + 540).truncatingRemainder(dividingBy: 360)
            if turned < 0 { turned += 360 }
            return (first + (turned - 180) * progress, length(start) + (length(end) - length(start)) * progress)
        }
        let upper = bone(root, joint), lower = bone(joint, tip)
        self[keyPath: joint] = Self.step(self[keyPath: root], upper.angle, upper.length)
        self[keyPath: tip] = Self.step(self[keyPath: joint], lower.angle, lower.length)
    }

    /// Every joint as the poses place it, with hands and feet moving in straight lines.
    private init(placing figure: ExerciseFigure, at progress: Double) {
        let a = figure.start, b = figure.end
        let isFront = figure.view == .front
        func mix(_ from: Double, _ to: Double) -> Double { from + (to - from) * progress }
        func number(_ value: (ExerciseFigure.Pose) -> Double) -> Double { mix(value(a), value(b)) }
        func point(_ value: (ExerciseFigure.Pose) -> CGPoint) -> CGPoint {
            Self.mix(value(a), value(b), progress)
        }

        hip = point(\.hip)
        let torso = number { $0.torso ?? 0 }
        let chest = number { $0.chest ?? $0.torso ?? 0 }
        waist = Self.step(hip, torso, Length.torso / 2)
        neck = Self.step(waist, chest, Length.torso / 2)
        head = Self.step(neck, number { $0.head ?? $0.chest ?? $0.torso ?? 0 }, Length.neck)

        let across = Self.direction(chest)
        let side = CGVector(dx: across.dy, dy: -across.dx)
        func offset(_ from: CGPoint, _ length: Double) -> CGPoint {
            CGPoint(x: from.x + side.dx * length, y: from.y + side.dy * length)
        }
        shoulder = isFront ? offset(neck, Length.shoulder) : neck
        shoulderFar = isFront ? offset(neck, -Length.shoulder) : neck
        hipNear = isFront ? offset(hip, Length.hip) : hip
        hipFar = isFront ? offset(hip, -Length.hip) : hip

        // In front view the other side mirrors this one, unless one of the poses gives it.
        let middle = hip.x
        func mirrored(_ point: CGPoint) -> CGPoint { CGPoint(x: 2 * middle - point.x, y: point.y) }
        let handTarget = point(\.hand), footTarget = point(\.foot)
        let farHandTarget = isFront && a.handFar == nil && b.handFar == nil
            ? mirrored(handTarget) : point { $0.handFar ?? $0.hand }
        let farFootTarget = isFront && a.footFar == nil && b.footFar == nil
            ? mirrored(footTarget) : point { $0.footFar ?? $0.foot }

        let elbowSide = figure.elbow, kneeSide = figure.knee
        let upper = Length.upperArm * number { $0.upper ?? 1 }, fore = Length.forearm * number { $0.fore ?? 1 }
        let thigh = Length.thigh * number { $0.thigh ?? 1 }, shin = Length.shin * number { $0.shin ?? 1 }
        let arm = Self.bend(shoulder, handTarget, upper, fore, side: elbowSide)
        let farArm = Self.bend(
            shoulderFar, farHandTarget, upper, fore, side: figure.elbowFar ?? (isFront ? -elbowSide : elbowSide))
        let leg = Self.bend(hipNear, footTarget, thigh, shin, side: kneeSide)
        let farLeg = Self.bend(
            hipFar, farFootTarget, thigh, shin, side: figure.kneeFar ?? (isFront ? -kneeSide : kneeSide))
        (elbow, hand) = (arm.joint, arm.end)
        (elbowFar, handFar) = (farArm.joint, farArm.end)
        (knee, foot) = (leg.joint, leg.end)
        (kneeFar, footFar) = (farLeg.joint, farLeg.end)
        miss = max(arm.miss, farArm.miss, leg.miss, farLeg.miss)

        let toeAngle = number { $0.toe ?? 98 }
        // Feet seen from the front point outwards, unless the start pose says otherwise.
        let footLength = isFront ? Length.footFromFront : Length.foot
        toe = Self.step(foot, isFront && a.toe == nil ? 115 : toeAngle, footLength)
        let farToeAngle: Double = if isFront && a.toe == nil && a.toeFar == nil {
            -115
        } else if isFront && a.toeFar == nil && b.toeFar == nil {
            -toeAngle
        } else {
            number { $0.toeFar ?? $0.toe ?? 98 }
        }
        toeFar = Self.step(footFar, farToeAngle, footLength)
    }

    public subscript(part: FigurePart) -> CGPoint {
        switch part {
        case .hip: hip
        case .waist: waist
        case .neck: neck
        case .head: head
        case .shoulder: shoulder
        case .shoulderFar: shoulderFar
        case .elbow: elbow
        case .elbowFar: elbowFar
        case .hand: hand
        case .handFar: handFar
        case .knee: knee
        case .kneeFar: kneeFar
        case .foot: foot
        case .footFar: footFar
        case .toe: toe
        case .toeFar: toeFar
        }
    }

    /// Where a piece of equipment is at this moment.
    public func point(_ anchor: FigureAnchor, at progress: Double) -> CGPoint {
        switch anchor {
        case .fixed(let point): point
        case .part(let part, let dx, let dy): CGPoint(x: self[part].x + dx, y: self[part].y + dy)
        case .moving(let from, let to): Self.mix(point(from, at: progress), point(to, at: progress), progress)
        }
    }

    private static func direction(_ degrees: Double) -> CGVector {
        let radians = degrees * .pi / 180
        return CGVector(dx: sin(radians), dy: cos(radians))
    }

    private static func step(_ from: CGPoint, _ degrees: Double, _ length: Double) -> CGPoint {
        let direction = direction(degrees)
        return CGPoint(x: from.x + direction.dx * length, y: from.y + direction.dy * length)
    }

    private static func mix(_ from: CGPoint, _ to: CGPoint, _ progress: Double) -> CGPoint {
        CGPoint(x: from.x + (to.x - from.x) * progress, y: from.y + (to.y - from.y) * progress)
    }

    /// Two bones from `a` towards `c`. `side` says to which side the joint between them bends.
    private static func bend(
        _ a: CGPoint, _ c: CGPoint, _ first: Double, _ second: Double, side: Double
    ) -> (joint: CGPoint, end: CGPoint, miss: Double) {
        let dx = c.x - a.x, dy = c.y - a.y
        var distance = hypot(dx, dy)
        if distance == 0 { distance = 1e-6 }
        let reach = max(abs(first - second) + 0.01, min(distance, first + second - 0.01))
        let ex = dx / distance, ey = dy / distance
        let along = (first * first - second * second + reach * reach) / (2 * reach)
        let out = sqrt(max(0, first * first - along * along))
        return (
            CGPoint(x: a.x + ex * along - ey * out * side, y: a.y + ey * along + ex * out * side),
            CGPoint(x: a.x + ex * reach, y: a.y + ey * reach),
            abs(distance - reach))
    }
}
