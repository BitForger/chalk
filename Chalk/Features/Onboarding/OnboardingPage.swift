import SwiftUI

/// The layout of one screen: scrolling content on the green board, and one large button below it.
struct OnboardingPage<Header: View, Content: View>: View {
    let title: LocalizedStringKey
    let buttonTitle: LocalizedStringKey
    let action: () -> Void
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                header
                Text(title)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                content
                    .font(.title3)
            }
            .foregroundStyle(Chalkboard.white)
            .frame(maxWidth: 480)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            Button(action: action) {
                Text(buttonTitle)
                    .bold()
                    .foregroundStyle(Chalkboard.darkGreen)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: 480)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background {
                // Text scrolling behind the button fades out.
                LinearGradient(
                    stops: [.init(color: Chalkboard.darkGreen.opacity(0), location: 0),
                            .init(color: Chalkboard.darkGreen, location: 0.3)],
                    startPoint: .top, endPoint: .bottom
                )
                .ignoresSafeArea()
            }
        }
        .background { Chalkboard.gradient.ignoresSafeArea() }
        .toolbarBackground(.hidden, for: .navigationBar)
    }
}

/// The large symbol at the top of a screen.
struct OnboardingSymbol: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .resizable()
            .scaledToFit()
            .frame(width: 80, height: 80)
            .foregroundStyle(Chalkboard.yellow)
            .accessibilityHidden(true)
    }
}

struct OnboardingLabelStyle: LabelStyle {
    @ScaledMetric(relativeTo: .title3) private var iconWidth = 32

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            configuration.icon
                .foregroundStyle(Chalkboard.yellow)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            configuration.title
        }
    }
}
