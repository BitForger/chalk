import ChalkCore
import SwiftUI

/// One end of a loaded bar or peg, with the weight written on each plate. VoiceOver skips it, so say the same
/// in words next to it.
struct PlateStackDrawing: View {
    enum Base: Equatable {
        /// A bar: the shaft, then the sleeve the plates slide onto.
        case bar
        /// A machine's peg, which has no shaft.
        case peg
    }

    enum Size: Equatable {
        /// For the plate calculator.
        case regular
        /// For the bottom of the workout screens.
        case mini

        var height: Double { self == .regular ? 116 : 40 }
    }

    /// Opaque, so the bar does not darken where its parts overlap on a sheet.
    private static let steel = Color(uiColor: .systemGray)

    /// Plates for one end, heaviest first, in `unit`.
    let plates: [Double]
    let unit: WeightUnit
    var base = Base.bar
    var size = Size.regular

    @ScaledMetric(relativeTo: .body) private var textScale = 1.0
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let layout = PlateLayout(
            plates: plates, unit: unit, base: base, size: size, textScale: textScale, locale: locale)
        GeometryReader { geometry in
            let fit = layout.fit(geometry.size.width)
            drawing(layout, fit)
                .fixedSize()
                .scaleEffect(fit.scale)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .animation(reduceMotion ? nil : Motion.row, value: plates)
        }
        .frame(idealWidth: layout.width, maxWidth: layout.width)
        .frame(height: layout.height)
        // A bar is not mirrored in right-to-left languages.
        .environment(\.layoutDirection, .leftToRight)
        // Smart Invert would turn the plates into other weights' colors.
        .accessibilityIgnoresInvertColors()
        .accessibilityHidden(true)
    }

    private func drawing(_ layout: PlateLayout, _ fit: PlateLayout.Fit) -> some View {
        let unitLength = layout.unitLength
        let height = layout.height
        return HStack(spacing: fit.gap) {
            metal(width: layout.collarWidth, height: height * (base == .bar ? 0.28 : 0.62))
            ForEach(Array(layout.items.enumerated()), id: \.element.id) { index, item in
                plate(item, width: fit.widths[index], layout: layout)
                    // On and off from the end of the sleeve.
                    .transition(.opacity.combined(with: .offset(x: 24 * unitLength)))
            }
            metal(width: layout.clipWidth, height: height * 0.2)
        }
        .padding(.leading, fit.lead)
        .padding(.trailing, fit.tail)
        .frame(height: height)
        .background {
            Capsule().fill(Self.steel).frame(height: height * (base == .bar ? 0.085 : 0.12))
        }
    }

    private func metal(width: Double, height: Double) -> some View {
        RoundedRectangle(cornerRadius: width / 4).fill(Self.steel).frame(width: width, height: height)
    }

    private func plate(_ item: PlateLayout.Item, width: Double, layout: PlateLayout) -> some View {
        let shape = RoundedRectangle(cornerRadius: 5 * layout.unitLength)
        return shape
            .fill(PlateColor.color(item.color.fill))
            .overlay {
                // Without an outline a white plate is lost on a white screen.
                if item.color.isWhite { shape.strokeBorder(.gray, lineWidth: 1.5) }
            }
            .overlay {
                Text(item.label)
                    .font(.system(size: item.fontSize, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(PlateColor.color(item.color.text))
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(width: width, height: layout.height * 0.92 * item.color.height)
    }
}

/// The sizes in a `PlateStackDrawing`. In a narrow space the gaps, plates and bar ends shrink first, and only
/// then is the whole drawing scaled down.
struct PlateLayout {
    struct Item {
        /// The weight and which one of that weight, so a plate stays itself when others are added.
        let id: String
        let color: PlateColor
        let label: String
        let fontSize: Double
        let width: Double
        /// As narrow as the number allows.
        let minimumWidth: Double
    }

    struct Fit {
        let widths: [Double]
        let gap: Double
        let lead: Double
        let tail: Double
        let scale: Double
    }

    let items: [Item]
    let height: Double
    /// What one point of a regular drawing measures in this one.
    let unitLength: Double
    let collarWidth: Double
    let clipWidth: Double
    private let gap: (natural: Double, minimum: Double)
    private let lead: (natural: Double, minimum: Double)
    private let tail: (natural: Double, minimum: Double)

    init(
        plates: [Double], unit: WeightUnit, base: PlateStackDrawing.Base, size: PlateStackDrawing.Size,
        textScale: Double = 1, locale: Locale = .current
    ) {
        // The drawing grows a little with Dynamic Type. Beyond that the words next to it carry the information.
        let scale = min(max(textScale, 1), 1.3)
        height = size.height * scale
        let unitLength = height / PlateStackDrawing.Size.regular.height
        self.unitLength = unitLength

        var counts: [Double: Int] = [:]
        items = plates.map { plate in
            let color = PlateColor(plate, unit)
            let label = plate.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
            // Short plates get smaller numbers.
            let isSmall = color.height < 0.5
            let fontSize = scale * (size == .regular ? (isSmall ? 11.0 : 14) : (isSmall ? 8.0 : 9.5))
            let minimum = Self.textWidth(label, fontSize: fontSize) + max(4 * unitLength, 3)
            counts[plate, default: 0] += 1
            return Item(
                id: "\(plate)-\(counts[plate]!)", color: color, label: label, fontSize: fontSize,
                width: max(color.width * unitLength, minimum), minimumWidth: minimum)
        }

        collarWidth = (base == .bar ? 8 : 11) * unitLength
        clipWidth = 8 * unitLength
        gap = (3 * unitLength, 1)
        lead = base == .bar ? (44 * unitLength, 8 * unitLength) : (0, 0)
        // An empty or lightly loaded sleeve still looks like a sleeve.
        let loaded = items.reduce(0) { $0 + $1.width + 3 * unitLength }
        tail = (max(28 * unitLength, 90 * unitLength - loaded), 10 * unitLength)
    }

    /// How wide the drawing is when nothing has to shrink.
    var width: Double {
        items.reduce(0) { $0 + $1.width } + Double(items.count + 1) * gap.natural
            + collarWidth + clipWidth + lead.natural + tail.natural
    }

    private var minimumWidth: Double {
        items.reduce(0) { $0 + $1.minimumWidth } + Double(items.count + 1) * gap.minimum
            + collarWidth + clipWidth + lead.minimum + tail.minimum
    }

    func fit(_ available: Double) -> Fit {
        // 0 is the natural size, 1 is as tight as it gets.
        let squeeze = min(max((width - available) / max(width - minimumWidth, 1), 0), 1)
        func between(_ natural: Double, _ minimum: Double) -> Double { natural + (minimum - natural) * squeeze }
        return Fit(
            widths: items.map { between($0.width, $0.minimumWidth) },
            gap: between(gap.natural, gap.minimum),
            lead: between(lead.natural, lead.minimum),
            tail: between(tail.natural, tail.minimum),
            scale: min(max(available, 0) / minimumWidth, 1))
    }

    static func textWidth(_ text: String, fontSize: Double) -> Double {
        let font = UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)
        return (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }
}

#Preview("Kilograms") {
    PlateStackDrawing(plates: [25, 20, 15, 10, 5, 2.5, 1.25], unit: .kilograms).padding()
}

#Preview("Pounds") {
    PlateStackDrawing(plates: [45, 35, 25, 10, 5, 2.5], unit: .pounds).padding()
}

#Preview("Ten plates, compact") {
    PlateStackDrawing(
        plates: [25, 25, 25, 25, 20, 15, 10, 5, 2.5, 1.25], unit: .kilograms, size: .mini).padding()
}

#Preview("Empty") {
    VStack {
        PlateStackDrawing(plates: [], unit: .kilograms)
        PlateStackDrawing(plates: [], unit: .kilograms, base: .peg)
    }
}

#Preview("Peg") {
    PlateStackDrawing(plates: [20, 20, 5], unit: .kilograms, base: .peg).padding()
}

#Preview("Largest text") {
    PlateStackDrawing(plates: [25, 5, 1.25], unit: .kilograms)
        .padding()
        .dynamicTypeSize(.accessibility5)
}

#Preview("Dark") {
    PlateStackDrawing(plates: [25, 10, 5, 1.25], unit: .kilograms)
        .padding()
        .preferredColorScheme(.dark)
}
