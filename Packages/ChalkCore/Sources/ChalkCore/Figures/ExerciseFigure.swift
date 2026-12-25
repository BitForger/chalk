import CoreGraphics
import Foundation

/// A line drawing of a person in a start and an end position, with the equipment around them.
///
/// A standing person is about 100 tall. The floor is y = 0, y goes up, x goes right. Angles are in degrees:
/// 0 is up, 90 right, -90 left, 180 down.
public struct ExerciseFigure: Codable, Sendable, Equatable {
    public enum Viewpoint: String, Codable, Sendable {
        /// The person faces right.
        case side
        case front
    }

    /// A limb, named by its end.
    public enum Limb: String, Codable, Sendable {
        case hand, handFar, foot, footFar
    }

    /// The part of the drawing that is visible, the same for both poses.
    public struct Frame: Codable, Sendable, Equatable {
        public var x, y, width, height: Double

        public init(from decoder: any Decoder) throws {
            var values = try decoder.unkeyedContainer()
            x = try values.decode(Double.self)
            y = try values.decode(Double.self)
            width = try values.decode(Double.self)
            height = try values.decode(Double.self)
        }

        public func encode(to encoder: any Encoder) throws {
            var values = encoder.unkeyedContainer()
            for value in [x, y, width, height] { try values.encode(value) }
        }
    }

    /// One position of the body. A missing value falls back as `FigurePose` describes.
    public struct Pose: Codable, Sendable, Equatable {
        public var hip, hand, foot: CGPoint
        public var torso, chest, head, toe: Double?
        public var handFar, footFar: CGPoint?
        public var toeFar: Double?
        /// 0…1, shortens a limb that points towards or away from the viewer.
        public var upper, fore, thigh, shin: Double?
    }

    public var view: Viewpoint
    public var frame: Frame
    /// 1 or -1: to which side of the line from hand to shoulder, or foot to hip, the joint bends.
    /// 0 keeps the limb straight.
    public var elbow, knee: Double
    public var elbowFar, kneeFar: Double?
    /// Limbs whose joints turn evenly from the start pose to the end pose, as in a curl or a raise. The hands
    /// and feet of the others move in a straight line.
    public var turn: [Limb]
    /// Limbs that swing a quarter circle towards or away from the viewer, as in a fly.
    public var sweep: [Limb]
    public var hasFloor: Bool
    public var start, end: Pose
    public var props: [FigureProp]

    private enum CodingKeys: String, CodingKey {
        case view, frame, elbow, knee, elbowFar, kneeFar, turn, sweep, floor, poses, props
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        view = try values.decodeIfPresent(Viewpoint.self, forKey: .view) ?? .side
        frame = try values.decode(Frame.self, forKey: .frame)
        elbow = try values.decodeIfPresent(Double.self, forKey: .elbow) ?? 1
        knee = try values.decodeIfPresent(Double.self, forKey: .knee) ?? 1
        elbowFar = try values.decodeIfPresent(Double.self, forKey: .elbowFar)
        kneeFar = try values.decodeIfPresent(Double.self, forKey: .kneeFar)
        turn = try values.decodeIfPresent([Limb].self, forKey: .turn) ?? []
        sweep = try values.decodeIfPresent([Limb].self, forKey: .sweep) ?? []
        hasFloor = try values.decodeIfPresent(Bool.self, forKey: .floor) ?? true
        props = try values.decodeIfPresent([FigureProp].self, forKey: .props) ?? []
        let poses = try values.decode([Pose].self, forKey: .poses)
        guard poses.count == 2 else {
            throw DecodingError.dataCorruptedError(
                forKey: .poses, in: values, debugDescription: "A figure has two poses, not \(poses.count)")
        }
        (start, end) = (poses[0], poses[1])
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(view, forKey: .view)
        try values.encode(frame, forKey: .frame)
        try values.encode(elbow, forKey: .elbow)
        try values.encode(knee, forKey: .knee)
        try values.encodeIfPresent(elbowFar, forKey: .elbowFar)
        try values.encodeIfPresent(kneeFar, forKey: .kneeFar)
        try values.encode(turn, forKey: .turn)
        try values.encode(sweep, forKey: .sweep)
        try values.encode(hasFloor, forKey: .floor)
        try values.encode([start, end], forKey: .poses)
        try values.encode(props, forKey: .props)
    }
}
