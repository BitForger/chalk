import SwiftUI

/// A checkmark that draws itself once, when a workout has been saved.
struct CompletionMark: View {
    let isDrawn: Bool
    var fill = Color.accentColor
    var check = Color(.systemBackground)

    @ScaledMetric(relativeTo: .largeTitle) private var size = 64

    var body: some View {
        let diameter = min(size, 120)
        ZStack {
            Circle()
                .fill(fill)
                .scaleEffect(isDrawn ? 1 : 0.6)
                .opacity(isDrawn ? 1 : 0)
                .animation(.spring(duration: 0.45, bounce: 0.3), value: isDrawn)
            Checkmark()
                .trim(from: 0, to: isDrawn ? 1 : 0)
                .stroke(
                    check,
                    style: StrokeStyle(lineWidth: diameter / 12, lineCap: .round, lineJoin: .round))
                .animation(.easeOut(duration: 0.3).delay(0.2), value: isDrawn)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

nonisolated private struct Checkmark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.width * 0.29, y: rect.height * 0.52))
        path.addLine(to: CGPoint(x: rect.width * 0.44, y: rect.height * 0.67))
        path.addLine(to: CGPoint(x: rect.width * 0.72, y: rect.height * 0.36))
        return path
    }
}
