import ChalkCore
import Foundation

/// The weight a plate calculator sheet is opened for.
struct PlateCalculatorTarget: Identifiable {
    let id = UUID()
    let kilograms: Double
    let style: PlateLoading
    /// The bar, or what a machine weighs empty, is kept per exercise.
    let exerciseID: String
}
