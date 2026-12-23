import ChalkCore
import SwiftUI

/// The first run. Sets `hasFinishedOnboarding` to close itself.
struct OnboardingView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(spacing: 24) {
            Text("Welcome to Chalk").font(.largeTitle.bold())
            Button("Get Started") { settings.hasFinishedOnboarding = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .padding()
        .interactiveDismissDisabled()
    }
}

#Preview(traits: .sampleData) {
    OnboardingView()
}
