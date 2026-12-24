import SwiftUI

/// One end of a loaded bar. Heavier plates are taller.
struct PlateStackDrawing: View {
    let plates: [Double]
    let heaviest: Double

    var body: some View {
        // Very heavy bars are drawn with thinner plates so they still fit.
        let width = min(18, 220 / CGFloat(plates.count))
        HStack(spacing: 2) {
            Rectangle().fill(.gray).frame(width: 32, height: 8)
            Rectangle().fill(.gray).frame(width: 6, height: 24)
            ForEach(Array(plates.enumerated()), id: \.offset) { _, plate in
                RoundedRectangle(cornerRadius: min(4, width / 3))
                    .fill(.tint)
                    .frame(width: width, height: 36 + 64 * (plate / heaviest).squareRoot())
            }
            Rectangle().fill(.gray).frame(width: 24, height: 12)
        }
        .frame(height: 104)
    }
}
