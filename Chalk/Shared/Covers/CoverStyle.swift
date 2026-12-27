import SwiftUI

/// The colors of a workout's cover or an exercise's picture.
enum CoverStyle: Hashable {
    /// The covers of the user's own workouts, handed out in this order. They look the same in light and dark mode.
    case cobalt, lilac, night, periwinkle
    /// Everything that has no color of its own.
    case plain
    /// The large picture of the set being done. Dark in dark mode, where lilac would glare.
    case stage

    static let covers: [CoverStyle] = [.cobalt, .lilac, .night, .periwinkle]

    var background: Color {
        switch self {
        case .cobalt: Brand.cobalt
        case .lilac: Brand.lilac
        case .night: Brand.night
        case .periwinkle: Brand.periwinkle
        case .plain: Brand.wash
        case .stage: Color(light: 0xC9B5FF, dark: 0x170F42)
        }
    }

    /// The person, and text on the cover.
    var ink: Color {
        switch self {
        case .cobalt: .white
        case .lilac, .periwinkle: Brand.night
        case .night: Brand.lilac
        case .plain: Color(light: 0x170F42, dark: 0xFFFFFF)
        case .stage: Color(light: 0x170F42, dark: 0xC9B5FF)
        }
    }

    /// Small text on the cover.
    var secondaryInk: Color {
        switch self {
        case .cobalt, .night: Brand.paleLilac
        case .lilac, .periwinkle: Brand.night.opacity(0.85)
        case .plain, .stage: ink.opacity(0.75)
        }
    }

    /// The equipment, or the muscle in a close-up.
    var highlight: Color {
        switch self {
        case .cobalt: Brand.lilac
        case .lilac: Brand.cobalt
        case .night: Brand.periwinkle
        case .periwinkle: .white
        case .plain: Color(light: 0x1B3BD1, dark: 0xC9B5FF)
        case .stage: Color(light: 0x1B3BD1, dark: 0x6F86FF)
        }
    }

    var figure: FigureColors { FigureColors(body: ink, gear: highlight, furniture: ink.opacity(0.3)) }
}
