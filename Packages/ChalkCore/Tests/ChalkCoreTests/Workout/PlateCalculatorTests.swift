import Testing
@testable import ChalkCore

@Suite struct PlateCalculatorTests {
    private func calculator(_ unit: WeightUnit) -> PlateCalculator {
        PlateCalculator(barWeight: unit.commonBars[0], plates: unit.commonPlates)
    }

    @Test(arguments: [
        (WeightUnit.kilograms, 100.0, [25.0, 15.0]), (.kilograms, 142.5, [25, 25, 10, 1.25]), (.kilograms, 20, []),
        (.pounds, 135, [45]), (.pounds, 225, [45, 45]), (.pounds, 190, [45, 25, 2.5]),
    ])
    func loadsExactly(unit: WeightUnit, target: Double, expected: [Double]) {
        let loading = calculator(unit).loading(for: target)
        #expect(loading.perSide == expected)
        #expect(loading.total == target)
        #expect(loading.isExact)
    }

    @Test func reportsWhatCannotBeReached() {
        let loading = calculator(.kilograms).loading(for: 101)
        #expect(loading.perSide == [25, 15])
        #expect(loading.total == 100)
        #expect(loading.missing == 1)
        #expect(!loading.isExact)
    }

    @Test func barHeavierThanTarget() {
        let loading = calculator(.pounds).loading(for: 30)
        #expect(loading.perSide.isEmpty)
        #expect(loading.missing == -15)
    }

    @Test func findsCombinationsGreedyLoadingMisses() {
        let loading = PlateCalculator(barWeight: 20, plates: [20, 15]).loading(for: 80)
        #expect(loading.perSide == [15, 15])
        #expect(loading.isExact)
    }

    @Test func ignoresConversionNoise() {
        let target = WeightUnit.pounds.value(fromKilograms: WeightUnit.pounds.kilograms(from: 137.5 + 2.5))
        #expect(calculator(.pounds).loading(for: target).isExact)
    }

    @Test func worksWithoutPlatesOrBar() {
        #expect(PlateCalculator(barWeight: 20, plates: []).loading(for: 60).missing == 40)
        #expect(PlateCalculator(barWeight: 0, plates: [20]).loading(for: 80).perSide == [20, 20])
    }
}
