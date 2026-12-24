import SwiftUI

/// The app icons to choose from. Brand/make-artwork.swift draws them in the same colors.
enum AppIcon: String, CaseIterable, Identifiable {
    case cobalt, pink, purple, white, night

    var id: Self { self }

    /// The name in the asset catalog. `nil` is the main icon.
    var assetName: String? {
        switch self {
        case .cobalt: nil
        case .pink: "AppIcon-Pink"
        case .purple: "AppIcon-Purple"
        case .white: "AppIcon-White"
        case .night: "AppIcon-Night"
        }
    }

    init(assetName: String?) {
        self = Self.allCases.first { $0.assetName == assetName } ?? .cobalt
    }

    var title: LocalizedStringKey {
        switch self {
        case .cobalt: "Cobalt"
        case .pink: "Pink"
        case .purple: "Purple"
        case .white: "White"
        case .night: "Night"
        }
    }

    var background: Color {
        switch self {
        case .cobalt: Brand.cobalt
        case .pink: Color(red: 224 / 255, green: 64 / 255, blue: 138 / 255)
        case .purple: Color(red: 91 / 255, green: 47 / 255, blue: 208 / 255)
        case .white: Brand.white
        case .night: Color(red: 23 / 255, green: 15 / 255, blue: 66 / 255)
        }
    }

    var ring: Color {
        switch self {
        case .cobalt, .pink, .purple: Brand.white
        case .white: Brand.cobalt
        case .night: Color(red: 111 / 255, green: 134 / 255, blue: 1)
        }
    }

    var block: Color {
        switch self {
        case .cobalt, .purple, .night: Brand.lilac
        case .pink: Color(red: 1, green: 220 / 255, blue: 234 / 255)
        case .white: Color(red: 139 / 255, green: 92 / 255, blue: 246 / 255)
        }
    }
}
