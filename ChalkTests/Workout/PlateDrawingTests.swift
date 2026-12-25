import ChalkCore
import Foundation
import Testing
@testable import Chalk

@MainActor @Suite struct PlateDrawingTests {
    @Test(arguments: [WeightUnit.kilograms, .pounds])
    func everyCommonPlateHasAHeightAndReadableText(unit: WeightUnit) {
        for plate in unit.commonPlates {
            let color = PlateColor(plate, unit)
            #expect(color.height > 0 && color.height <= 1, "\(plate)")
            #expect(PlateColor.contrast(color.fill, color.text) >= 4.5, "\(plate)")
        }
        #expect(PlateColor(unit.commonPlates[0], unit).height == 1)
    }

    @Test func aSizeWithoutAColorIsGray() {
        #expect(PlateColor(0.5, .kilograms).fill == PlateColor(1.25, .kilograms).fill)
        #expect(PlateColor(7.5, .kilograms).fill == PlateColor(1.25, .kilograms).fill)
        #expect(PlateColor(7.5, .kilograms).height == PlateColor(5, .kilograms).height)
    }

    @Test(arguments: [PlateStackDrawing.Size.regular, .compact], [1.0, 3.0])
    func tenPlatesNeverGetWiderThanTheSpace(size: PlateStackDrawing.Size, textScale: Double) {
        for unit in [WeightUnit.kilograms, .pounds] {
            for plate in unit.commonPlates {
                let layout = PlateLayout(
                    plates: Array(repeating: plate, count: 10), unit: unit, base: .bar, size: size,
                    textScale: textScale)
                for available in [120.0, 280, 700] {
                    let fit = layout.fit(available)
                    let width = fit.widths.reduce(0, +) + 11 * fit.gap + fit.lead + fit.tail
                        + layout.collarWidth + layout.clipWidth
                    #expect(width * fit.scale <= available + 0.01, "\(plate) in \(available)")
                    for (item, plateWidth) in zip(layout.items, fit.widths) {
                        #expect(plateWidth >= PlateLayout.textWidth(item.label, fontSize: item.fontSize))
                    }
                }
            }
        }
    }

    @Test func numbersFollowTheLocale() {
        let layout = PlateLayout(
            plates: [1.25], unit: .kilograms, base: .peg, size: .regular, locale: Locale(identifier: "de_DE"))
        #expect(layout.items[0].label == "1,25")
    }

    @Test func platesOfTheSameWeightStayApart() {
        let layout = PlateLayout(plates: [25, 25, 5], unit: .kilograms, base: .bar, size: .regular)
        #expect(Set(layout.items.map(\.id)).count == 3)
    }
}
