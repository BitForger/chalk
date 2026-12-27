import SwiftUI
import Testing
import UIKit
@testable import Chalk

@MainActor @Suite struct NumberSizeTests {
    /// The room on an iPhone SE, on an iPhone 17e and on an iPhone 18 Pro Max.
    @Test(arguments: [74.5, 82, 107], ["5", "100", "286.6", "121.25", "1102.31", "1:30:00"])
    func aNumberIsNeverCutOff(width: Double, text: String) {
        let style = NumberSize.largest(for: text, in: width, typeSize: .large)
        #expect(NumberSize.width(of: text, in: uiStyle(style), typeSize: .large) <= width)
    }

    @Test func shortNumbersAreLarge() {
        #expect(NumberSize.largest(for: "100", in: 74.5, typeSize: .large) == .title)
        #expect(NumberSize.largest(for: "286.6", in: 107, typeSize: .large) == .title)
        #expect(NumberSize.largest(for: "286.6", in: 74.5, typeSize: .large) == .title2)
        #expect(NumberSize.largest(for: "286.6", in: nil, typeSize: .large) == .title)
    }

    private func uiStyle(_ style: Font.TextStyle) -> UIFont.TextStyle {
        switch style {
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .callout: .callout
        case .footnote: .footnote
        default: .caption2
        }
    }
}
