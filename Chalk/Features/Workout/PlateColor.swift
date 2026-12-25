import ChalkCore
import SwiftUI

/// How one plate looks. Lifters know plates by these colors, so they are fixed, not the accent color.
struct PlateColor: Equatable {
    /// `0xRRGGBB`.
    let fill: UInt32
    /// Against the biggest plate of the unit.
    let height: Double
    /// Points in a drawing of regular size. A plate is made wider when its number needs it.
    let width: Double

    var isWhite: Bool { fill == Self.white }

    /// White where that reads clearly, otherwise near-black.
    var text: UInt32 {
        Self.contrast(fill, Self.white) >= 4.5 ? Self.white : Self.ink
    }

    init(_ plate: Double, _ unit: WeightUnit) {
        let (red, blue, yellow, green, gray) = (UInt32(0xD11F2D), UInt32(0x1557C0), UInt32(0xF5B800),
                                                 UInt32(0x1E8E4A), UInt32(0x9AA0AD))
        let known: [Double: (UInt32, Double, Double)] = switch unit {
        case .kilograms: [
            25: (red, 1, 36), 20: (blue, 1, 31), 15: (yellow, 0.89, 29), 10: (green, 0.75, 26),
            5: (Self.white, 0.56, 23), 2.5: (red, 0.42, 19), 1.25: (gray, 0.33, 17),
        ]
        case .pounds: [
            45: (blue, 1, 36), 35: (yellow, 0.85, 31), 25: (green, 0.72, 27), 10: (Self.white, 0.56, 23),
            5: (gray, 0.45, 19), 2.5: (gray, 0.36, 17),
        ]
        }
        // A size with no color of its own is gray, as tall as the next one down.
        let next = known.keys.filter { $0 <= plate }.max() ?? known.keys.min()!
        let (fill, height, width) = known[next]!
        self.fill = known[plate] == nil ? gray : fill
        self.height = height
        self.width = width
    }

    static func color(_ value: UInt32) -> Color {
        let channel = { (shift: Int) in Double((value >> shift) & 0xFF) / 255 }
        return Color(red: channel(16), green: channel(8), blue: channel(0))
    }

    static let white: UInt32 = 0xFFFFFF
    /// Dark enough to reach 4.5:1 on the green plate, where white does not.
    static let ink: UInt32 = 0x0B0D12

    /// WCAG contrast ratio, from 1 to 21.
    static func contrast(_ first: UInt32, _ second: UInt32) -> Double {
        let (a, b) = (luminance(first), luminance(second))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private static func luminance(_ color: UInt32) -> Double {
        let channels = [16, 8, 0].map { shift in
            let value = Double((color >> shift) & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
    }
}
