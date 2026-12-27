import SwiftUI

/// A question with all of its answers in view.
struct PlanQuestion<Answers: View>: View {
    let title: LocalizedStringKey
    /// Explains the chosen answer, where a word is not enough.
    var explanation: LocalizedStringKey?
    @ViewBuilder let answers: Answers

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            ChipLayout { answers }
            if let explanation {
                Text(explanation).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

struct PlanAnswer: View {
    let title: Text
    let isChosen: Bool
    let action: () -> Void

    @Environment(\.isScrollingAnswers) private var isScrolling

    var body: some View {
        Button { if !isScrolling { action() } } label: {
            title
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isChosen ? AnyShapeStyle(Color(.systemBackground)) : AnyShapeStyle(Color(.label)))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minWidth: 48, minHeight: 44)
                .background(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

extension View {
    /// For the scroll view with the answers. In a sheet on iOS 18, a finger that rests on a button and then scrolls
    /// presses it as well, which would change an answer unnoticed.
    func answersIgnoreScrolling() -> some View { modifier(AnswersIgnoreScrolling()) }
}

private struct AnswersIgnoreScrolling: ViewModifier {
    @State private var isScrolling = false

    func body(content: Content) -> some View {
        content
            .environment(\.isScrollingAnswers, isScrolling)
            .onScrollPhaseChange { _, phase in isScrolling = phase != .idle }
    }
}

private extension EnvironmentValues {
    @Entry var isScrollingAnswers = false
}
