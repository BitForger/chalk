import Foundation

/// Works out which plates go on each side of a bar or machine, or on its one stack. All weights are in one unit, chosen by the caller.
public struct PlateCalculator: Equatable, Sendable {
    public var barWeight: Double
    /// Plate sizes that can be used, each as often as needed.
    public var plates: [Double]
    /// 2 when the plates are split between two sides, 1 for a single stack.
    public var stacks: Int

    public init(barWeight: Double, plates: [Double], stacks: Int = 2) {
        self.barWeight = barWeight
        self.plates = plates
        self.stacks = stacks
    }

    public struct Loading: Equatable, Sendable {
        /// Plates for one side, or for the whole of a single stack, heaviest first.
        public let perSide: [Double]
        /// Bar and plates together.
        public let total: Double
        /// What is left of the target after loading. Negative when the bar alone is heavier than the target.
        public let missing: Double

        public var isExact: Bool { abs(missing) < 0.01 }
    }

    /// The heaviest loading that does not go over `target`, using as few plates as possible.
    public func loading(for target: Double) -> Loading {
        // Hundredths keep the sums exact. Rounding also absorbs noise from pound conversions.
        let side = Int(((target - barWeight) / Double(stacks) * 100).rounded())
        let sizes = Set(plates.map { Int(($0 * 100).rounded()) }.filter { $0 > 0 }).sorted(by: >)
        guard target.isFinite, side > 0, let smallest = sizes.last else {
            return Loading(perSide: [], total: barWeight, missing: target - barWeight)
        }

        // Always taking the heaviest plate that fits can miss: 30 per side from 20s and 15s is 15 + 15.
        // So find the fewest plates for every reachable sum, in steps of the greatest common divisor.
        let step = sizes.reduce(smallest, Self.greatestCommonDivisor)
        var fewest = [Int?](repeating: nil, count: side / step + 1)
        var lastPlate = [Int](repeating: 0, count: fewest.count)
        fewest[0] = 0
        for sum in fewest.indices.dropFirst() {
            for size in sizes where size / step <= sum {
                guard let count = fewest[sum - size / step] else { continue }
                if count + 1 < fewest[sum] ?? .max {
                    fewest[sum] = count + 1
                    lastPlate[sum] = size
                }
            }
        }

        var sum = fewest.lastIndex { $0 != nil } ?? 0
        var perSide: [Int] = []
        while sum > 0 {
            perSide.append(lastPlate[sum])
            sum -= lastPlate[sum] / step
        }
        let total = barWeight + Double(perSide.reduce(0, +) * stacks) / 100
        return Loading(perSide: perSide.sorted(by: >).map { Double($0) / 100 }, total: total, missing: target - total)
    }

    private static func greatestCommonDivisor(_ a: Int, _ b: Int) -> Int {
        b == 0 ? a : greatestCommonDivisor(b, a % b)
    }
}

extension WeightUnit {
    /// Plate sizes found in most gyms, heaviest first.
    public var commonPlates: [Double] {
        self == .kilograms ? [25, 20, 15, 10, 5, 2.5, 1.25] : [45, 35, 25, 10, 5, 2.5]
    }

    /// What a plate-loaded machine, sled or belt may weigh before any plates go on, lightest first.
    public var commonStartWeights: [Double] {
        self == .kilograms ? [0, 10, 20, 35, 50] : [0, 25, 45, 75, 100]
    }

    /// Usual bars, heaviest first. Zero is for machines that take plates without a bar.
    public var commonBars: [Double] {
        self == .kilograms ? [20, 15, 10, 0] : [45, 35, 15, 0]
    }

    /// What the bar of a Smith machine may weigh, heaviest first. Makers publish anything from 6 lb, with a
    /// counterweight, to 45 lb. 13.6 and 11.3 kg are the 30 and 25 lb machines as labeled in kilograms.
    public var commonSmithBars: [Double] {
        self == .kilograms ? [20, 15, 13.6, 11.3, 10, 7, 5, 3, 0] : [45, 35, 30, 25, 20, 15, 10, 6, 0]
    }
}
