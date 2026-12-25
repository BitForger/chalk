import SwiftUI

/// Asked inside the exercise once every set reached the top of its range. Never in the way: it can be ignored.
struct SteadyQuestion: View {
    let answer: Bool?
    let onAnswer: (Bool) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                question.fixedSize()
                Spacer()
                HStack { buttons }.fixedSize()
            }
            VStack(alignment: .leading) {
                question
                ViewThatFits(in: .horizontal) {
                    HStack { buttons }.fixedSize()
                    VStack(alignment: .leading) { buttons }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
    }

    private var question: some View {
        Text("Did that feel steady?").font(.subheadline.bold())
    }

    @ViewBuilder private var buttons: some View {
        choice("Yes", true)
        choice("Not Quite", false)
    }

    private func choice(_ title: LocalizedStringKey, _ value: Bool) -> some View {
        Button {
            onAnswer(value)
        } label: {
            HStack(spacing: 4) {
                if answer == value { Image(systemName: "checkmark").accessibilityHidden(true) }
                Text(title)
            }
            .frame(minWidth: 44, minHeight: 30)
        }
        .buttonStyle(.bordered)
        .tint(answer == value ? Color.accentColor : Color.secondary)
        .accessibilityAddTraits(answer == value ? .isSelected : [])
    }
}
