import SwiftUI
import UIKit

/// The fixed colors of the brand. Workout covers, the rest screen and the logo use them. Controls use the accent
/// color instead. See BRAND.md.
enum Brand {
    static let cobalt = Color(hex: 0x1B3BD1)
    static let lilac = Color(hex: 0xC9B5FF)
    static let night = Color(hex: 0x170F42)
    /// Cobalt light enough to show on night.
    static let periwinkle = Color(hex: 0x6F86FF)
    /// Small text on cobalt and night, where lilac itself is too strong.
    static let paleLilac = Color(hex: 0xDDD4FF)
    static let white = Color.white
    /// Behind pictures that are not a workout's cover.
    static let wash = Color(light: 0xE8EBFA, dark: 0x1B2350)
}

extension Color {
    /// `0xRRGGBB`
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255,
            alpha: 1)
    }
}
