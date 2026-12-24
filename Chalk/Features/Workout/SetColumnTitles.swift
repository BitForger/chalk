import ChalkCore
import SwiftUI

/// Titles above the set columns. Left out at accessibility sizes, where each field carries its own.
struct SetColumnTitles: View {
    let style: TrackingStyle
    let format: SetEntryFormat

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric private var fieldWidth = SetRowMetrics.field

    var body: some View {
        if !typeSize.isAccessibilitySize {
            HStack(spacing: SetRowMetrics.spacing) {
                Text("Set").frame(width: SetRowMetrics.badge)
                Text("Previous").frame(maxWidth: .infinity)
                ForEach(SetEntryValue.shown(for: style), id: \.self) { value in
                    Text(format.title(for: value, style: style)).frame(width: fieldWidth)
                }
                Color.clear.frame(width: SetRowMetrics.check, height: 1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityHidden(true)
        }
    }
}
