import CoreGraphics
import Foundation

/// A point of the body that equipment can be attached to.
public enum FigurePart: String, Codable, Sendable, CaseIterable {
    case hip, waist, neck, head, shoulder, shoulderFar, elbow, elbowFar, hand, handFar
    case knee, kneeFar, foot, footFar, toe, toeFar
}

/// Where a piece of equipment is: a fixed point, on the body, or moving between two of those.
/// Written as `[x, y]`, `"hand"`, `["foot", dx, dy]` or `{"from": …, "to": …}`.
public indirect enum FigureAnchor: Codable, Sendable, Equatable {
    case fixed(CGPoint)
    case part(FigurePart, dx: Double, dy: Double)
    case moving(from: FigureAnchor, to: FigureAnchor)

    private enum CodingKeys: String, CodingKey { case from, to }

    public init(from decoder: any Decoder) throws {
        if let part = try? decoder.singleValueContainer().decode(FigurePart.self) {
            self = .part(part, dx: 0, dy: 0)
        } else if var values = try? decoder.unkeyedContainer() {
            if let x = try? values.decode(Double.self) {
                self = .fixed(CGPoint(x: x, y: try values.decode(Double.self)))
            } else {
                let part = try values.decode(FigurePart.self)
                self = .part(part, dx: try values.decode(Double.self), dy: try values.decode(Double.self))
            }
        } else {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            self = .moving(
                from: try values.decode(FigureAnchor.self, forKey: .from),
                to: try values.decode(FigureAnchor.self, forKey: .to))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case .fixed(let point):
            try point.encode(to: encoder)
        case .part(let part, 0, 0):
            try part.encode(to: encoder)
        case .part(let part, let dx, let dy):
            var values = encoder.unkeyedContainer()
            try values.encode(part)
            try values.encode(dx)
            try values.encode(dy)
        case .moving(let from, let to):
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(from, forKey: .from)
            try values.encode(to, forKey: .to)
        }
    }
}

/// A bench, a machine or what the person holds.
public struct FigureProp: Codable, Sendable, Equatable {
    public enum Shape: Sendable, Equatable {
        case line([FigureAnchor], width: Double, paint: Paint)
        case circle(FigureAnchor, radius: Double, width: Double, paint: Paint)
        /// A bar with plates, seen from its end.
        case plate(FigureAnchor, radius: Double)
        /// A bar seen from the front. `halfWidth` is half its length.
        case barbell(FigureAnchor, halfWidth: Double, radius: Double)
        case dumbbell(FigureAnchor, angle: Double)
        /// A dumbbell pointing at the viewer.
        case dumbbellEnd(FigureAnchor)
        /// Hangs from its point.
        case kettlebell(FigureAnchor)
        case cable([FigureAnchor])
        case band([FigureAnchor])
    }

    public enum Paint: String, Codable, Sendable {
        /// What stays still.
        case furniture
        /// What the person moves.
        case gear
        case body
    }

    /// Back to front: behind the body, between the far limbs and the body, over the body but under the near arm,
    /// over everything.
    public enum Layer: String, Codable, Sendable {
        case back, middle, front, top
    }

    public var shape: Shape
    public var layer: Layer

    private enum CodingKeys: String, CodingKey {
        case line, circle, plate, barbell, dumbbell, dumbbellEnd, kettlebell, cable, band
        case width, color, radius, angle, layer
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func anchor(_ key: CodingKeys) throws -> FigureAnchor { try values.decode(FigureAnchor.self, forKey: key) }
        func anchors(_ key: CodingKeys) throws -> [FigureAnchor] { try values.decode([FigureAnchor].self, forKey: key) }
        func number(_ key: CodingKeys, _ fallback: Double) throws -> Double {
            try values.decodeIfPresent(Double.self, forKey: key) ?? fallback
        }
        // An unknown color throws, so that a typo does not quietly draw as furniture.
        let paint = try values.decodeIfPresent(Paint.self, forKey: .color) ?? .furniture
        layer = try values.decodeIfPresent(Layer.self, forKey: .layer) ?? .back

        if values.contains(.line) {
            shape = .line(try anchors(.line), width: try number(.width, 3), paint: paint)
        } else if values.contains(.circle) {
            shape = .circle(
                try anchor(.circle), radius: try number(.radius, 3), width: try number(.width, 3), paint: paint)
        } else if values.contains(.plate) {
            shape = .plate(try anchor(.plate), radius: try number(.radius, 11.5))
        } else if values.contains(.barbell) {
            shape = .barbell(try anchor(.barbell), halfWidth: try number(.width, 34), radius: try number(.radius, 9))
        } else if values.contains(.dumbbell) {
            shape = .dumbbell(try anchor(.dumbbell), angle: try number(.angle, 90))
        } else if values.contains(.dumbbellEnd) {
            shape = .dumbbellEnd(try anchor(.dumbbellEnd))
        } else if values.contains(.kettlebell) {
            shape = .kettlebell(try anchor(.kettlebell))
        } else if values.contains(.cable) {
            shape = .cable(try anchors(.cable))
        } else if values.contains(.band) {
            shape = .band(try anchors(.band))
        } else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unknown kind of equipment"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(layer, forKey: .layer)
        switch shape {
        case .line(let points, let width, let paint):
            try values.encode(points, forKey: .line)
            try values.encode(width, forKey: .width)
            try values.encode(paint, forKey: .color)
        case .circle(let center, let radius, let width, let paint):
            try values.encode(center, forKey: .circle)
            try values.encode(radius, forKey: .radius)
            try values.encode(width, forKey: .width)
            try values.encode(paint, forKey: .color)
        case .plate(let center, let radius):
            try values.encode(center, forKey: .plate)
            try values.encode(radius, forKey: .radius)
        case .barbell(let center, let halfWidth, let radius):
            try values.encode(center, forKey: .barbell)
            try values.encode(halfWidth, forKey: .width)
            try values.encode(radius, forKey: .radius)
        case .dumbbell(let center, let angle):
            try values.encode(center, forKey: .dumbbell)
            try values.encode(angle, forKey: .angle)
        case .dumbbellEnd(let center):
            try values.encode(center, forKey: .dumbbellEnd)
        case .kettlebell(let handle):
            try values.encode(handle, forKey: .kettlebell)
        case .cable(let points):
            try values.encode(points, forKey: .cable)
        case .band(let points):
            try values.encode(points, forKey: .band)
        }
    }
}
