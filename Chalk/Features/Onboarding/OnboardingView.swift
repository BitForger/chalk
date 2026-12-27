import ChalkCore
import SwiftUI

/// The first run, on one page. Sets `hasFinishedOnboarding` to close itself.
struct OnboardingView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { screen in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Spacer(minLength: 0)
                    welcome
                    Spacer(minLength: 0)
                    unit
                    buttons
                }
                .foregroundStyle(Brand.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: 520, minHeight: screen.size.height, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { Brand.cobalt.ignoresSafeArea() }
        // Light text in the status bar.
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var welcome: some View {
        // The mark is drawn inside a wider box.
        ChalkMark(isAnimated: true)
            .frame(width: 150, height: 150)
            .padding(-22)
            .accessibilityHidden(true)
        Text("Welcome to Chalk")
            .font(.largeTitle.bold())
            .accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: 16) {
            Label("Log every set of your workout.", systemImage: "checkmark")
            Label("Free, with no account.", systemImage: "gift")
            Label("Your workouts are stored on this device.", systemImage: "iphone")
        }
        .font(.title3)
        .labelStyle(WelcomeLabelStyle())
    }

    private var unit: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Show Weights In").font(.headline)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
            layout {
                ForEach(WeightUnit.allCases.reversed()) { unit in
                    let isChosen = settings.weightUnit == unit
                    Button { settings.weightUnit = unit } label: {
                        Text(unit.title)
                            .font(.headline)
                            .foregroundStyle(isChosen ? Brand.cobalt : Brand.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(isChosen ? Brand.white : .clear, in: .rect(cornerRadius: 22))
                            .contentShape(.rect)
                    }
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .padding(4)
            .background(.white.opacity(0.18), in: .rect(cornerRadius: 26))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: settings.weightUnit)
    }

    private var buttons: some View {
        VStack(spacing: 4) {
            Button(action: finish) {
                Text("Get Started")
                    .font(.headline)
                    .foregroundStyle(Brand.cobalt)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(Brand.white, in: .capsule)
                    .contentShape(.capsule)
            }
            Button {
                finish()
                router.openImport()
            } label: {
                Text("I Have History in Another App")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(.rect)
            }
        }
        .buttonStyle(.plain)
    }

    private func finish() {
        // Saves the preselected unit too, so a later change of region does not change it.
        settings.weightUnit = settings.weightUnit
        settings.hasFinishedOnboarding = true
    }
}

private struct WelcomeLabelStyle: LabelStyle {
    @ScaledMetric(relativeTo: .title3) private var iconWidth = 28

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            configuration.icon
                .foregroundStyle(Brand.lilac)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            configuration.title
        }
    }
}

#Preview(traits: .sampleData) {
    OnboardingView()
}
