import ChalkCore
import SwiftUI

/// The colors of the map and its legend: grays for the body, four steps of the accent color for trained muscles.
struct MuscleShading {
    let colorScheme: ColorScheme
    let contrast: ColorSchemeContrast

    private var isDark: Bool { colorScheme == .dark }
    private var isHighContrast: Bool { contrast == .increased }

    var body: Color {
        if isDark { Color(hex: isHighContrast ? 0x3A3F4B : 0x30343E) }
        else { Color(hex: isHighContrast ? 0xD5D8E0 : 0xE2E4EA) }
    }

    func color(_ level: MuscleLoad.Level) -> Color {
        guard level != .none else {
            if isDark { return Color(hex: isHighContrast ? 0x5B6170 : 0x454A57) }
            return Color(hex: isHighContrast ? 0xB7BBC6 : 0xC9CDD7)
        }
        let base = Color(hex: isDark ? 0x2C3252 : 0xDFE3F5)
        // With Increase Contrast the steps spread further: the top one goes past the accent color.
        if isHighContrast, level == .veryHigh {
            return Color.accentColor.mix(with: isDark ? .white : .black, by: 0.5, in: .device)
        }
        let share: Double = switch level {
        case .none, .light: isHighContrast ? 0.36 : 0.28
        case .moderate: isHighContrast ? 0.64 : 0.52
        case .high: isHighContrast ? 1 : 0.76
        case .veryHigh: 1
        }
        return base.mix(with: .accentColor, by: share, in: .device)
    }
}

private extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
