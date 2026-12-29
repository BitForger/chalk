import ChalkCore
import SwiftUI

/// One number of the set, highlighted while the crown changes it.
struct ValueTile: View {
    let field: SetField
    let values: WatchSetValues
    let units: DisplayUnits
    let isFocused: Bool
    let isCompact: Bool

    var body: some View {
        VStack(spacing: 0) {
            Text(values.text(for: field, units: units) ?? "–")
                .font((isCompact ? Font.title3 : .title2).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(field.unitName(units)).font(isCompact ? .footnote : .caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, isCompact ? 2 : 3)
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity)
        .background(.fill.tertiary, in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(.tint, lineWidth: 2).opacity(isFocused ? 1 : 0)
        }
        .accessibilityElement()
        .accessibilityLabel(field.name)
        .accessibilityValue(values.text(for: field, units: units).map { "\($0) \(field.unitName(units))" } ?? String(localized: "Not set"))
    }
}
