import SwiftUI

/// The colors of the app icon.
enum Chalkboard {
    static let green = Color(red: 0.18, green: 0.43, blue: 0.345)
    static let darkGreen = Color(red: 0.07, green: 0.22, blue: 0.18)
    static let white = Color(red: 0.965, green: 0.96, blue: 0.93)
    static let yellow = Color(red: 1, green: 0.8, blue: 0.32)

    static let gradient = LinearGradient(
        colors: [green, darkGreen], startPoint: .topLeading, endPoint: .bottomTrailing
    )
}
