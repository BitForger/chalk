import ChalkCore
import SwiftUI

extension WeightUnit {
    var title: LocalizedStringKey {
        switch self {
        case .kilograms: "Kilograms"
        case .pounds: "Pounds"
        }
    }
}

extension RestSound {
    var title: LocalizedStringKey {
        switch self {
        case .chime: "Chime"
        case .knock: "Knock"
        }
    }
}

extension Appearance {
    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}
