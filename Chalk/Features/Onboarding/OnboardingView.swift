import ChalkCore
import SwiftUI

/// The first run. Sets `hasFinishedOnboarding` to close itself.
struct OnboardingView: View {
    @Environment(AppSettings.self) private var settings
    @State private var path: [Step] = []

    private enum Step { case weightUnit, history }

    var body: some View {
        NavigationStack(path: $path) {
            OnboardingPage(title: "Welcome to Chalk", buttonTitle: "Continue") {
                path = [.weightUnit]
            } header: {
                TallyMark(isAnimated: true)
                    .frame(maxWidth: 200)
                    .accessibilityHidden(true)
            } content: {
                VStack(alignment: .leading, spacing: 20) {
                    Label("Log every set of your workout.", systemImage: "checkmark")
                    Label("Free, with no account.", systemImage: "gift")
                    Label("Your workouts are stored on this device.", systemImage: "internaldrive")
                }
                .labelStyle(OnboardingLabelStyle())
            }
            .toolbar { skipButton }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .weightUnit: weightUnitPage.toolbar { skipButton }
                case .history: historyPage
                }
            }
        }
        .tint(Chalkboard.yellow)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
    }

    private var weightUnitPage: some View {
        OnboardingPage(title: "Kilograms or Pounds?", buttonTitle: "Continue") {
            path = [.weightUnit, .history]
        } header: {
            OnboardingSymbol(systemImage: "scalemass")
        } content: {
            VStack(spacing: 12) {
                ForEach(WeightUnit.allCases) { unit in
                    WeightUnitButton(unit: unit, isSelected: settings.weightUnit == unit) {
                        settings.weightUnit = unit
                    }
                }
                Text("You can change this at any time in Settings.")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
            }
        }
    }

    private var historyPage: some View {
        OnboardingPage(title: "Coming from Another App?", buttonTitle: "Start Using Chalk", action: finish) {
            OnboardingSymbol(systemImage: "square.and.arrow.down")
        } content: {
            Text("To bring your workout history with you, open Settings and choose Import & Backup.")
                .multilineTextAlignment(.center)
        }
    }

    private var skipButton: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("Skip", action: finish)
        }
    }

    private func finish() {
        // Saves the preselected unit too, so a later change of region does not change it.
        settings.weightUnit = settings.weightUnit
        settings.hasFinishedOnboarding = true
    }
}

#Preview(traits: .sampleData) {
    OnboardingView()
}
